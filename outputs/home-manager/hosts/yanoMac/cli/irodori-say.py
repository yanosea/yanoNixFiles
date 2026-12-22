#!/usr/bin/env python3
"""Speak text with a local Irodori TTS server.

The voice configuration (voice, caption, style markers and tags) is read from a
JSON file at runtime so it does not live in the repository.  Only the standard
library is used.  The joined PCM is passed through ffmpeg once before writing
the WAV.
"""

import json
import math
import os
import struct
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

DEFAULT_CONFIG_REL = ".local/share/openclaw/irodori-tts/config/voice.json"
DEFAULT_URL = "http://127.0.0.1:10101"
DEFAULT_TIMEOUT = 300.0
DEFAULT_RETRY_DELAY = 2.0
DEFAULT_TRANSIENT_ATTEMPTS = 5
DEFAULT_HEALTH_TIMEOUT = 120.0
DEFAULT_LAUNCHCTL = "/bin/launchctl"
SERVICE_LABEL = "org.nix-community.home.irodori-tts-server"

MAX_INPUT_CHARS = 4096
DURATION_CHECK_CHARS = 200
DURATION_LIMIT_SECONDS = 60.0
DURATION_TARGET_SECONDS = 55.0
SILENCE_SECONDS = 0.2
SAMPLE_RATE = 48000
DEFAULT_FFMPEG = "ffmpeg"
POSTPROCESS_FILTER = (
    "highpass=f=100,highpass=f=100,"
    "afftdn=nr=40:nf=-40,"
    "agate=threshold=0.015:ratio=4:range=0.0005:attack=3:release=120"
)
POSTPROCESS_TIMEOUT = 120.0

OPEN_TO_CLOSE = {"[": "]", "<": ">"}


class ConfigError(Exception):
    pass


class RuntimeFailure(Exception):
    pass


class WavError(Exception):
    pass


class ConnectionFailure(Exception):
    pass


def _parse_float_env(name, default, *, min_value=None, exclusive_min=False):
    raw = os.environ.get(name)
    if raw is None or raw == "":
        return default
    try:
        value = float(raw)
    except ValueError:
        raise ConfigError(f"{name} must be a number") from None
    if not math.isfinite(value):
        raise ConfigError(f"{name} must be finite")
    if min_value is not None:
        if exclusive_min and value <= min_value:
            raise ConfigError(f"{name} must be greater than {min_value:g}")
        if not exclusive_min and value < min_value:
            raise ConfigError(f"{name} must be at least {min_value:g}")
    return value


def _parse_int_env(name, default, *, min_value=1):
    raw = os.environ.get(name)
    if raw is None or raw == "":
        return default
    try:
        value = int(raw)
    except ValueError:
        raise ConfigError(f"{name} must be an integer") from None
    if value < min_value:
        raise ConfigError(f"{name} must be at least {min_value}")
    return value


def load_env():
    endpoint = os.environ.get("IRODORI_URL", DEFAULT_URL).strip()
    if not endpoint:
        raise ConfigError("IRODORI_URL is empty")
    parsed = urllib.parse.urlparse(endpoint)
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        raise ConfigError("IRODORI_URL must be an http(s) URL")
    endpoint = endpoint.rstrip("/")

    timeout = _parse_float_env(
        "IRODORI_TIMEOUT", DEFAULT_TIMEOUT, min_value=0, exclusive_min=True
    )
    retry_delay = _parse_float_env(
        "IRODORI_RETRY_DELAY", DEFAULT_RETRY_DELAY, min_value=0
    )
    attempts = _parse_int_env(
        "IRODORI_TRANSIENT_ATTEMPTS", DEFAULT_TRANSIENT_ATTEMPTS, min_value=1
    )
    health_timeout = _parse_float_env(
        "IRODORI_HEALTH_TIMEOUT", DEFAULT_HEALTH_TIMEOUT, min_value=0
    )
    launchctl = os.environ.get("IRODORI_LAUNCHCTL", DEFAULT_LAUNCHCTL).strip()
    if not launchctl:
        raise ConfigError("IRODORI_LAUNCHCTL is empty")
    ffmpeg = os.environ.get("IRODORI_FFMPEG", DEFAULT_FFMPEG).strip()
    if not ffmpeg:
        raise ConfigError("IRODORI_FFMPEG is empty")
    return {
        "endpoint": endpoint,
        "timeout": timeout,
        "retry_delay": retry_delay,
        "attempts": attempts,
        "health_timeout": health_timeout,
        "launchctl": launchctl,
        "ffmpeg": ffmpeg,
    }


def load_config():
    path_env = os.environ.get("IRODORI_SAY_CONFIG")
    if path_env:
        path = Path(path_env).expanduser()
    else:
        path = Path.home() / DEFAULT_CONFIG_REL
    try:
        raw = path.read_text(encoding="utf-8")
    except OSError as exc:
        raise ConfigError(f"cannot read config {path}: {exc}") from None
    try:
        data = json.loads(raw)
    except json.JSONDecodeError as exc:
        raise ConfigError(f"invalid JSON in config {path}: {exc}") from None
    if not isinstance(data, dict):
        raise ConfigError("config must be a JSON object")

    required = (
        "voice",
        "voice_caption",
        "seed",
        "chunking_enabled",
        "chunk_min_chars",
        "default_style",
        "styles",
    )
    missing = [key for key in required if key not in data]
    if missing:
        raise ConfigError("config is missing required keys: " + ", ".join(missing))

    if not isinstance(data["voice"], str):
        raise ConfigError("config.voice must be a string")
    if not isinstance(data["voice_caption"], str):
        raise ConfigError("config.voice_caption must be a string")
    if isinstance(data["seed"], bool) or not isinstance(data["seed"], int):
        raise ConfigError("config.seed must be an integer")
    if not isinstance(data["chunking_enabled"], bool):
        raise ConfigError("config.chunking_enabled must be a boolean")
    if isinstance(data["chunk_min_chars"], bool) or not isinstance(
        data["chunk_min_chars"], int
    ):
        raise ConfigError("config.chunk_min_chars must be an integer")
    if data["chunk_min_chars"] < 1:
        raise ConfigError("config.chunk_min_chars must be at least 1")
    if not isinstance(data["default_style"], str):
        raise ConfigError("config.default_style must be a string")

    styles = data["styles"]
    if not isinstance(styles, dict) or not styles:
        raise ConfigError("config.styles must be a non-empty object")

    seen_tags = {}

    def register_tag(tag, style_name, role):
        if not isinstance(tag, str) or tag == "":
            raise ConfigError(
                f"style {style_name!r} has an empty or non-string {role} tag"
            )
        previous = seen_tags.get(tag)
        if previous is not None:
            raise ConfigError(
                f"style tag {tag!r} is used inconsistently by "
                f"{previous[0]!r} ({previous[1]}) and {style_name!r} ({role})"
            )
        seen_tags[tag] = (style_name, role)

    for style_name, style in styles.items():
        if not isinstance(style_name, str) or style_name == "":
            raise ConfigError("style names must be non-empty strings")
        if not isinstance(style, dict):
            raise ConfigError(f"style {style_name!r} must be an object")
        if "inline_tag" not in style or "scoped" not in style:
            raise ConfigError(f"style {style_name!r} must define inline_tag and scoped")
        inline_tag = style["inline_tag"]
        if inline_tag is not None:
            register_tag(inline_tag, style_name, "inline_tag")
        scoped = style["scoped"]
        if scoped is not None:
            if not isinstance(scoped, list) or len(scoped) != 2:
                raise ConfigError(
                    f"style {style_name!r} scoped must be null or a two-item array"
                )
            open_tag, close_tag = scoped
            if not isinstance(open_tag, str) or not isinstance(close_tag, str):
                raise ConfigError(f"style {style_name!r} scoped tags must be strings")
            if open_tag == close_tag:
                raise ConfigError(
                    f"style {style_name!r} scoped open and close tags must differ"
                )
            register_tag(open_tag, style_name, "scoped open")
            register_tag(close_tag, style_name, "scoped close")

    if data["default_style"] not in styles:
        raise ConfigError(
            f"default_style {data['default_style']!r} is not defined in styles"
        )

    return data


def render_piece(styles, style_name, text):
    """Render one piece of text with the tags of its style."""
    if style_name is None:
        return text
    style = styles[style_name]
    inline_tag = style.get("inline_tag") or ""
    scoped = style.get("scoped")
    if scoped:
        open_tag, close_tag = scoped
    else:
        open_tag = close_tag = ""
    return inline_tag + open_tag + text + close_tag


def parse_text(text, styles, default_style):
    """Split text at known `【style】` markers.

    Returns a list of (style, text) segments, or None when no known marker was
    found (the caller then leaves the text untouched).  Unknown markers stay in
    the text as literals and print a warning.
    """
    segments = []
    current_style = default_style
    buffer = []
    found_marker = False

    def flush():
        if not buffer:
            return
        chunk = "".join(buffer)
        buffer.clear()
        if not chunk:
            return
        if segments and segments[-1][0] == current_style:
            segments[-1] = (current_style, segments[-1][1] + chunk)
        else:
            segments.append((current_style, chunk))

    i = 0
    length = len(text)
    while i < length:
        char = text[i]
        if char == "【":
            end = text.find("】", i + 1)
            if end == -1:
                buffer.append(text[i:])
                break
            name = text[i + 1 : end]
            if name in styles:
                found_marker = True
                flush()
                current_style = name
                i = end + 1
                continue
            print(
                f"irodori-say: unknown style marker 【{name}】; keeping it as text",
                file=sys.stderr,
            )
            buffer.append(text[i : end + 1])
            i = end + 1
            continue
        buffer.append(char)
        i += 1
    flush()
    if not found_marker:
        return None
    return segments


def tag_spans(text):
    spans = []
    i = 0
    length = len(text)
    while i < length:
        char = text[i]
        if char in OPEN_TO_CLOSE:
            close = OPEN_TO_CLOSE[char]
            end = text.find(close, i + 1)
            if end != -1:
                spans.append((i, end + 1))
                i = end + 1
                continue
        i += 1
    return spans


def protected_mask(text):
    mask = [False] * len(text)
    for start, end in tag_spans(text):
        for index in range(start, end):
            mask[index] = True
    return mask


def _strictly_inside(spans, pos):
    for start, end in spans:
        if pos <= start:
            return False
        if pos < end:
            return True
    return False


def split_sentences(text):
    mask = protected_mask(text)
    pieces = []
    start = 0
    i = 0
    length = len(text)
    closers = set("」』）)\"'】")
    while i < length:
        if mask[i]:
            i += 1
            continue
        char = text[i]
        if char in "。！？!?":
            end = i + 1
            while end < length and not mask[end] and text[end] in closers:
                end += 1
            pieces.append(text[start:end])
            start = end
            i = end
            continue
        if char == "\n":
            end = i + 1
            pieces.append(text[start:end])
            start = end
            i = end
            continue
        i += 1
    if start < length:
        pieces.append(text[start:])
    return [piece for piece in pieces if piece]


def hard_split_safe(text, max_len):
    """Split text into chunks of at most max_len characters, never inside tags."""
    max_len = max(max_len, 1)
    length = len(text)
    if length <= max_len:
        return [text]
    spans = tag_spans(text)
    chunks = []
    start = 0
    while start < length:
        if length - start <= max_len:
            chunks.append(text[start:])
            break
        limit = start + max_len
        cut = limit
        while cut > start and _strictly_inside(spans, cut):
            cut -= 1
        if cut <= start:
            # A single tag is longer than the budget; keep it in one piece.
            cut = start + 1
            while cut < length and _strictly_inside(spans, cut):
                cut += 1
        lower = max(start + 1, start + (max_len * 3) // 4)
        for pos in range(cut, lower - 1, -1):
            if (
                pos < length
                and not _strictly_inside(spans, pos)
                and text[pos - 1] in " \t、,;；"
            ):
                cut = pos
                break
        chunks.append(text[start:cut])
        start = cut
    return chunks


def build_pieces(segments, plain_text, styles):
    if segments is None:
        return [(None, piece) for piece in split_sentences(plain_text)]
    pieces = []
    for style_name, text in segments:
        for sentence in split_sentences(text):
            pieces.append((style_name, sentence))
    return pieces


def fit_pieces(styles, pieces, budget):
    result = []
    for style_name, raw in pieces:
        overhead = len(render_piece(styles, style_name, ""))
        max_raw = budget - overhead
        if max_raw < 1:
            raise RuntimeFailure("style tags are longer than the request limit")
        if len(raw) <= max_raw:
            result.append((style_name, raw))
            continue
        for chunk in hard_split_safe(raw, max_raw):
            if len(render_piece(styles, style_name, chunk)) > budget:
                raise RuntimeFailure("cannot fit text within the request limit")
            result.append((style_name, chunk))
    return result


def group_by_budget(styles, pieces, budget):
    groups = []
    current = []
    current_len = 0
    for piece in pieces:
        piece_len = len(render_piece(styles, *piece))
        if piece_len > budget:
            raise RuntimeFailure("a text piece exceeds the request limit")
        if current and current_len + piece_len > budget:
            groups.append(current)
            current = []
            current_len = 0
        current.append(piece)
        current_len += piece_len
    if current:
        groups.append(current)
    return groups


def split_by_duration(styles, pieces, seconds):
    groups_needed = max(1, math.ceil(seconds / DURATION_TARGET_SECONDS))
    if groups_needed <= 1 or len(pieces) <= 1:
        return [pieces]
    total = sum(len(render_piece(styles, *piece)) for piece in pieces)
    if total <= 0:
        return [pieces]
    target = total / groups_needed
    groups = [[] for _ in range(groups_needed)]
    cumulative = 0.0
    for piece in pieces:
        index = min(groups_needed - 1, int(cumulative / target)) if target > 0 else 0
        groups[index].append(piece)
        cumulative += len(render_piece(styles, *piece))
    return [group for group in groups if group]


def render_group(styles, pieces):
    return "".join(
        render_piece(styles, style_name, text) for style_name, text in pieces
    )


def build_body(config, rendered_text):
    irodori = {
        "seed": config["seed"],
        "chunking_enabled": config["chunking_enabled"],
        "chunk_min_chars": config["chunk_min_chars"],
    }
    if config["voice"] == "none":
        irodori["voice_caption"] = config["voice_caption"]
    return {
        "model": "irodori-tts",
        "input": rendered_text,
        "voice": config["voice"],
        "response_format": "wav",
        "irodori": irodori,
    }


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


class IrodoriClient:
    def __init__(self, env):
        self.endpoint = env["endpoint"]
        self.timeout = env["timeout"]
        self.retry_delay = env["retry_delay"]
        self.attempts = env["attempts"]
        self.health_timeout = env["health_timeout"]
        self.launchctl = env["launchctl"]
        self.restarted = False
        self.opener = urllib.request.build_opener(_NoRedirect())

    def http_request(self, method, path, payload=None, timeout=None):
        url = self.endpoint + path
        data = None
        headers = {}
        if payload is not None:
            data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            headers["Content-Type"] = "application/json"
        request = urllib.request.Request(url, data=data, headers=headers, method=method)
        try:
            with self.opener.open(
                request, timeout=timeout if timeout is not None else self.timeout
            ) as response:
                return response.status, response.read()
        except urllib.error.HTTPError as exc:
            try:
                body = exc.read()
            except (OSError, ValueError):
                body = b""
            return exc.code, body
        except (urllib.error.URLError, OSError, TimeoutError) as exc:
            raise ConnectionFailure(str(exc)) from None

    def fetch_duration(self, payload):
        try:
            status, data = self.http_request(
                "POST", "/v1/audio/speech/duration", payload
            )
        except ConnectionFailure as exc:
            print(f"irodori-say: duration check failed: {exc}", file=sys.stderr)
            return None
        if status != 200:
            print(
                f"irodori-say: duration check returned HTTP {status}", file=sys.stderr
            )
            return None
        try:
            parsed = json.loads(data)
        except (json.JSONDecodeError, UnicodeDecodeError) as exc:
            print(f"irodori-say: invalid duration response: {exc}", file=sys.stderr)
            return None
        if not isinstance(parsed, dict):
            print("irodori-say: invalid duration response", file=sys.stderr)
            return None
        seconds = parsed.get("seconds")
        if isinstance(seconds, bool) or not isinstance(seconds, (int, float)):
            print(
                "irodori-say: duration response has no numeric seconds", file=sys.stderr
            )
            return None
        if not math.isfinite(seconds) or seconds < 0:
            print(
                "irodori-say: duration response has an invalid seconds value",
                file=sys.stderr,
            )
            return None
        return float(seconds)

    def restart_server(self):
        uid = os.getuid()
        label = f"gui/{uid}/{SERVICE_LABEL}"
        command = [self.launchctl, "kickstart", "-k", label]
        try:
            result = subprocess.run(
                command, capture_output=True, text=True, check=False
            )
            if result.returncode != 0:
                detail = result.stderr.strip() or result.stdout.strip()
                print(
                    f"irodori-say: launchctl kickstart failed ({result.returncode}): {detail}",
                    file=sys.stderr,
                )
        except OSError as exc:
            print(f"irodori-say: cannot run launchctl: {exc}", file=sys.stderr)
        self.wait_health()

    def wait_health(self):
        deadline = time.monotonic() + self.health_timeout
        time.sleep(1)
        while True:
            try:
                status, data = self.http_request("GET", "/health")
                if status == 200:
                    try:
                        parsed = json.loads(data)
                    except (json.JSONDecodeError, UnicodeDecodeError):
                        parsed = None
                    if isinstance(parsed, dict) and parsed.get("status") == "ok":
                        return
            except ConnectionFailure:
                pass
            if time.monotonic() >= deadline:
                raise RuntimeFailure(
                    f"irodori-tts-server did not become healthy within {self.health_timeout:g}s"
                )
            time.sleep(1)

    def synthesize(self, payload):
        transient_failures = 0
        while True:
            failure = None
            status = None
            data = b""
            try:
                status, data = self.http_request("POST", "/v1/audio/speech", payload)
            except ConnectionFailure as exc:
                failure = f"connection failed: {exc}"
            if failure is None and status == 200:
                return data
            if failure is None and status in (303, 503):
                transient_failures += 1
                if transient_failures >= self.attempts:
                    raise RuntimeFailure(
                        f"irodori-tts-server returned HTTP {status} after {transient_failures} attempts"
                    )
                print(
                    f"irodori-say: irodori-tts-server returned HTTP {status}; "
                    f"retrying in {self.retry_delay:g}s",
                    file=sys.stderr,
                )
                time.sleep(self.retry_delay)
                continue
            if failure is not None or (status is not None and 500 <= status < 600):
                detail = failure if failure is not None else f"HTTP {status}"
                if not self.restarted:
                    self.restarted = True
                    print(
                        f"irodori-say: irodori-tts-server failed ({detail}); restarting it",
                        file=sys.stderr,
                    )
                    self.restart_server()
                    continue
                raise RuntimeFailure(f"irodori-tts-server failed: {detail}")
            excerpt = data[:200].decode("utf-8", "replace").strip()
            raise RuntimeFailure(
                f"irodori-tts-server returned HTTP {status}"
                + (f": {excerpt}" if excerpt else "")
            )


def validate_wav(data):
    if len(data) < 12:
        raise WavError("response is too short to be a WAV file")
    if data[:4] != b"RIFF" or data[8:12] != b"WAVE":
        raise WavError("response is not a RIFF/WAVE file")
    pos = 12
    fmt = None
    pcm = None
    while pos + 8 <= len(data):
        chunk_id = data[pos : pos + 4]
        size = struct.unpack("<I", data[pos + 4 : pos + 8])[0]
        body_start = pos + 8
        body_end = body_start + size
        if body_end > len(data):
            raise WavError("WAV chunk is truncated")
        body = data[body_start:body_end]
        if chunk_id == b"fmt ":
            if len(body) < 16:
                raise WavError("WAV fmt chunk is too short")
            audio_format, channels, sample_rate, _byte_rate, _block_align, bits = (
                struct.unpack("<HHIIHH", body[:16])
            )
            fmt = (audio_format, channels, sample_rate, bits)
        elif chunk_id == b"data" and pcm is None:
            pcm = body
        pos = body_end + (size & 1)
    if fmt is None:
        raise WavError("WAV fmt chunk is missing")
    if pcm is None:
        raise WavError("WAV data chunk is missing")
    audio_format, channels, sample_rate, bits = fmt
    if audio_format != 1:
        raise WavError("WAV is not PCM")
    if channels != 1:
        raise WavError(f"WAV has {channels} channels, expected mono")
    if sample_rate != SAMPLE_RATE:
        raise WavError(f"WAV sample rate is {sample_rate}, expected {SAMPLE_RATE}")
    if bits != 16:
        raise WavError(f"WAV sample width is {bits} bits, expected 16")
    if len(pcm) == 0:
        raise WavError("WAV contains no audio frames")
    if len(pcm) % 2 != 0:
        raise WavError("WAV data is truncated mid-frame")
    return pcm


def encode_wav(pcm):
    data_size = len(pcm)
    header = struct.pack(
        "<4sI4s4sIHHIIHH4sI",
        b"RIFF",
        36 + data_size,
        b"WAVE",
        b"fmt ",
        16,
        1,
        1,
        SAMPLE_RATE,
        SAMPLE_RATE * 2,
        2,
        16,
        b"data",
        data_size,
    )
    return header + pcm


def _ffmpeg_command(ffmpeg):
    return [
        ffmpeg,
        "-hide_banner",
        "-nostdin",
        "-loglevel",
        "error",
        "-f",
        "s16le",
        "-ar",
        str(SAMPLE_RATE),
        "-ac",
        "1",
        "-i",
        "pipe:0",
        "-af",
        POSTPROCESS_FILTER,
        "-f",
        "s16le",
        "-ar",
        str(SAMPLE_RATE),
        "-ac",
        "1",
        "pipe:1",
    ]


def postprocess_pcm(pcm, ffmpeg, timeout=POSTPROCESS_TIMEOUT):
    command = _ffmpeg_command(ffmpeg)
    try:
        result = subprocess.run(
            command,
            input=pcm,
            capture_output=True,
            check=False,
            timeout=timeout,
        )
    except FileNotFoundError:
        raise RuntimeFailure(f"ffmpeg not found: {ffmpeg}") from None
    except subprocess.TimeoutExpired:
        raise RuntimeFailure(f"ffmpeg timed out after {timeout:g}s") from None
    except OSError as exc:
        raise RuntimeFailure(f"cannot run ffmpeg: {exc}") from None
    if result.returncode != 0:
        detail = result.stderr.decode("utf-8", "replace").strip()
        suffix = f": {detail}" if detail else ""
        raise RuntimeFailure(f"ffmpeg failed ({result.returncode}){suffix}")
    if len(result.stdout) != len(pcm):
        raise RuntimeFailure(
            f"ffmpeg changed the PCM length: {len(pcm)} -> {len(result.stdout)} bytes"
        )
    return result.stdout


def atomic_write(path, data):
    directory = os.path.dirname(os.path.abspath(path)) or "."
    tmp_path = None
    try:
        fd, tmp_path = tempfile.mkstemp(
            prefix=".irodori-say-", suffix=".tmp", dir=directory
        )
        with os.fdopen(fd, "wb") as handle:
            handle.write(data)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(tmp_path, path)
        tmp_path = None
    finally:
        if tmp_path is not None:
            try:
                os.unlink(tmp_path)
            except OSError:
                pass


def synthesize_to_file(text, output_path, config, env):
    styles = config["styles"]
    segments = parse_text(text, styles, config["default_style"])
    if segments is None:
        full_rendered = text
    else:
        full_rendered = "".join(
            render_piece(styles, style_name, chunk) for style_name, chunk in segments
        )
    if not full_rendered:
        raise RuntimeFailure("nothing to speak")

    client = IrodoriClient(env)
    if len(full_rendered) > MAX_INPUT_CHARS:
        pieces = fit_pieces(
            styles, build_pieces(segments, text, styles), MAX_INPUT_CHARS
        )
        groups = group_by_budget(styles, pieces, MAX_INPUT_CHARS)
        inputs = [render_group(styles, group) for group in groups]
    else:
        if len(full_rendered) > DURATION_CHECK_CHARS:
            seconds = client.fetch_duration(build_body(config, full_rendered))
            if seconds is not None and seconds > DURATION_LIMIT_SECONDS:
                pieces = build_pieces(segments, text, styles)
                groups = split_by_duration(styles, pieces, seconds)
                if len(groups) > 1:
                    inputs = [render_group(styles, group) for group in groups]
                else:
                    inputs = [full_rendered]
            else:
                inputs = [full_rendered]
        else:
            inputs = [full_rendered]

    frames_list = []
    for rendered in inputs:
        response = client.synthesize(build_body(config, rendered))
        frames_list.append(validate_wav(response))

    silence = b"\x00" * round(SILENCE_SECONDS * SAMPLE_RATE) * 2
    pcm = silence.join(frames_list)
    pcm = postprocess_pcm(pcm, env["ffmpeg"])
    atomic_write(output_path, encode_wav(pcm))


def main(argv):
    if len(argv) != 3:
        print("usage: irodori-say <text> <output.wav>", file=sys.stderr)
        return 2
    text = argv[1]
    output_path = argv[2]
    if not text.strip():
        print("irodori-say: text is empty", file=sys.stderr)
        return 2
    if not output_path:
        print("irodori-say: output path is empty", file=sys.stderr)
        return 2
    try:
        config = load_config()
        env = load_env()
    except ConfigError as exc:
        print(f"irodori-say: {exc}", file=sys.stderr)
        return 2
    try:
        synthesize_to_file(text, output_path, config, env)
    except (RuntimeFailure, WavError, OSError) as exc:
        print(f"irodori-say: {exc}", file=sys.stderr)
        return 1
    except Exception as exc:  # noqa: BLE001 - keep stdout empty even on unexpected failures
        print(f"irodori-say: unexpected error: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
