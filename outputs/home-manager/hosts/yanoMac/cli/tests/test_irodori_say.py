"""Tests for irodori-say.py against a loopback fake server."""

import importlib.util
import json
import os
import shlex
import shutil
import socket
import subprocess
import sys
import tempfile
import unittest
import wave
from pathlib import Path

HERE = Path(__file__).resolve().parent
CLI_DIR = HERE.parent
SCRIPT = CLI_DIR / "irodori-say.py"
sys.path.insert(0, str(HERE))

from fake_server import (
    FakeServer,
    json_response,
    make_wav,
    redirect_response,
    text_response,
    wav_response,
)

SERVICE_LABEL = "org.nix-community.home.irodori-tts-server"
SILENCE_BYTES = round(0.2 * 48000) * 2


def make_config(**overrides):
    config = {
        "voice": "none",
        "voice_caption": "calm narrator",
        "seed": 4242,
        "chunking_enabled": True,
        "chunk_min_chars": 200,
        "default_style": "plain",
        "styles": {
            "plain": {"inline_tag": None, "scoped": None},
            "bright": {"inline_tag": "[bright]", "scoped": None},
            "soft": {"inline_tag": None, "scoped": ["<soft>", "</soft>"]},
            "both": {"inline_tag": "[both]", "scoped": ["<both>", "</both>"]},
        },
    }
    config.update(overrides)
    return config


def read_wav(path):
    with wave.open(str(path), "rb") as handle:
        return {
            "rate": handle.getframerate(),
            "channels": handle.getnchannels(),
            "sampwidth": handle.getsampwidth(),
            "frames": handle.getnframes(),
            "pcm": handle.readframes(handle.getnframes()),
        }


class BaseTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.dir = Path(self.tmp.name)
        self.out_dir = self.dir / "out"
        self.out_dir.mkdir()
        self.config_path = self.dir / "voice.json"
        self.write_config()
        self.launchctl_log = self.dir / "launchctl.log"
        self.launchctl = self.dir / "launchctl-stub"
        self.launchctl.write_text(
            "#!/bin/sh\n"
            f"printf '%s\\n' \"$*\" >> {shlex.quote(str(self.launchctl_log))}\n"
        )
        self.launchctl.chmod(0o755)
        self.ffmpeg_log = self.dir / "ffmpeg.log"
        self.ffmpeg = self.dir / "ffmpeg-stub"
        self.ffmpeg.write_text(
            f"#!{sys.executable}\n"
            "import json, os, sys\n"
            "payload = sys.stdin.buffer.read()\n"
            f"with open({str(self.ffmpeg_log)!r}, 'a', encoding='utf-8') as handle:\n"
            "    handle.write("
            "json.dumps({'argv': sys.argv[1:], 'bytes': len(payload)}) + '\\n')\n"
            "mode = os.environ.get('FAKE_FFMPEG_MODE', 'pass')\n"
            "if mode == 'fail':\n"
            "    sys.stderr.write('fake ffmpeg error\\n')\n"
            "    sys.exit(3)\n"
            "if mode == 'truncate':\n"
            "    payload = payload[: len(payload) // 2]\n"
            "sys.stdout.buffer.write(payload)\n"
        )
        self.ffmpeg.chmod(0o755)
        self.server = FakeServer().start()
        self.addCleanup(self.server.stop)

    def write_config(self, config=None):
        if config is None:
            config = make_config()
        self.config_path.write_text(
            json.dumps(config, ensure_ascii=False), encoding="utf-8"
        )

    def base_env(self):
        env = os.environ.copy()
        env.update(
            {
                "IRODORI_SAY_CONFIG": str(self.config_path),
                "IRODORI_URL": self.server.url,
                "IRODORI_TIMEOUT": "5",
                "IRODORI_RETRY_DELAY": "0",
                "IRODORI_TRANSIENT_ATTEMPTS": "3",
                "IRODORI_HEALTH_TIMEOUT": "2",
                "IRODORI_LAUNCHCTL": str(self.launchctl),
                "IRODORI_FFMPEG": str(self.ffmpeg),
            }
        )
        return env

    def run_proc(self, args, env=None, timeout=30):
        return subprocess.run(
            [sys.executable, "-B", str(SCRIPT)] + args,
            capture_output=True,
            check=False,
            text=True,
            env=env if env is not None else self.base_env(),
            timeout=timeout,
        )

    def run_say(self, text, out=None, env=None, timeout=30):
        if out is None:
            out = self.out_dir / "out.wav"
        proc = self.run_proc([text, str(out)], env=env, timeout=timeout)
        return proc, out

    def launchctl_calls(self):
        if not self.launchctl_log.exists():
            return []
        return [line for line in self.launchctl_log.read_text().splitlines() if line]

    def tmp_leftovers(self):
        return [
            p.name for p in self.out_dir.iterdir() if p.name.startswith(".irodori-say-")
        ]

    def ffmpeg_calls(self):
        if not self.ffmpeg_log.exists():
            return []
        return [
            json.loads(line)
            for line in self.ffmpeg_log.read_text().splitlines()
            if line.strip()
        ]


class RequestContractTest(BaseTest):
    def test_default_request_contract(self):
        proc, out = self.run_say("hello")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(proc.stdout, "")
        self.assertTrue(out.exists())
        self.assertEqual(len(self.server.speech_requests), 1)
        request = self.server.speech_requests[0]
        self.assertEqual(request["model"], "irodori-tts")
        self.assertEqual(request["input"], "hello")
        self.assertEqual(request["voice"], "none")
        self.assertEqual(request["response_format"], "wav")
        irodori = request["irodori"]
        self.assertEqual(irodori["voice_caption"], "calm narrator")
        self.assertEqual(irodori["seed"], 4242)
        self.assertIs(irodori["chunking_enabled"], True)
        self.assertEqual(irodori["chunk_min_chars"], 200)
        self.assertNotIn("style_caption", request)
        self.assertNotIn("style_caption", irodori)
        self.assertNotIn("cfg_scale", request)
        self.assertNotIn("cfg_scale", irodori)
        self.assertEqual(self.server.duration_requests, [])

    def test_named_voice_omits_voice_caption(self):
        self.write_config(
            make_config(voice="speaker-a", voice_caption="ignored caption")
        )
        proc, _ = self.run_say("hello")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        request = self.server.speech_requests[0]
        self.assertEqual(request["voice"], "speaker-a")
        self.assertNotIn("voice_caption", request["irodori"])
        self.assertEqual(request["irodori"]["seed"], 4242)
        self.assertEqual(request["irodori"]["chunk_min_chars"], 200)


class MarkerTest(BaseTest):
    def test_inline_tag(self):
        proc, _ = self.run_say("【bright】hello")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(self.server.speech_requests[0]["input"], "[bright]hello")

    def test_scoped_tags(self):
        proc, _ = self.run_say("【soft】quiet【plain】tail")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(
            self.server.speech_requests[0]["input"],
            "<soft>quiet</soft>tail",
        )

    def test_consecutive_same_style_merges(self):
        proc, _ = self.run_say("【bright】a【bright】b")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(self.server.speech_requests[0]["input"], "[bright]ab")

    def test_multiple_switches_and_trailing(self):
        proc, _ = self.run_say("start【both】mid【soft】end")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(
            self.server.speech_requests[0]["input"],
            "start[both]<both>mid</both><soft>end</soft>",
        )

    def test_default_style_untouched_without_marker(self):
        config = make_config(default_style="both")
        self.write_config(config)
        proc, _ = self.run_say("plain text")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(self.server.speech_requests[0]["input"], "plain text")

    def test_default_style_tags_applied_when_marker_present(self):
        self.write_config(make_config(default_style="both"))
        proc, _ = self.run_say("intro【soft】tail")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(
            self.server.speech_requests[0]["input"],
            "[both]<both>intro</both><soft>tail</soft>",
        )

    def test_unknown_marker_literal_and_warning(self):
        proc, _ = self.run_say("【mystery】hello")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(proc.stdout, "")
        self.assertEqual(self.server.speech_requests[0]["input"], "【mystery】hello")
        self.assertIn("unknown style marker", proc.stderr)
        self.assertIn("mystery", proc.stderr)

    def test_unknown_marker_between_known_markers(self):
        proc, _ = self.run_say("【bright】x【nope】y")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(self.server.speech_requests[0]["input"], "[bright]x【nope】y")
        self.assertIn("unknown style marker", proc.stderr)

    def test_brackets_pass_through(self):
        proc, _ = self.run_say("say [bright] and <soft> ok")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(
            self.server.speech_requests[0]["input"],
            "say [bright] and <soft> ok",
        )

    def test_brackets_pass_through_with_markers(self):
        proc, _ = self.run_say("【bright】a [tag] <x>")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(self.server.speech_requests[0]["input"], "[bright]a [tag] <x>")


class DurationTest(BaseTest):
    def test_short_text_skips_duration(self):
        proc, _ = self.run_say("あ" * 199 + "。")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(self.server.duration_requests, [])
        self.assertEqual(len(self.server.speech_requests), 1)

    def test_duration_called_at_exactly_over_200(self):
        self.server.set_duration_responder(
            lambda idx, body: json_response({"seconds": 1})
        )
        proc, _ = self.run_say("あ" * 200 + "。")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(len(self.server.duration_requests), 1)
        self.assertEqual(len(self.server.speech_requests), 1)

    def test_multi_style_single_request(self):
        proc, _ = self.run_say("【bright】a【soft】b")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(self.server.duration_requests, [])
        self.assertEqual(len(self.server.speech_requests), 1)
        self.assertEqual(
            self.server.speech_requests[0]["input"],
            "[bright]a<soft>b</soft>",
        )

    def test_duration_called_over_200(self):
        self.server.set_duration_responder(
            lambda idx, body: json_response({"seconds": 30})
        )
        text = "あ" * 250 + "。"
        proc, _ = self.run_say(text)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(len(self.server.duration_requests), 1)
        self.assertEqual(len(self.server.speech_requests), 1)
        self.assertEqual(self.server.speech_requests[0]["input"], text)
        self.assertEqual(
            self.server.duration_requests[0], self.server.speech_requests[0]
        )

    def test_duration_over_60_splits_with_silence(self):
        self.server.set_duration_responder(
            lambda idx, body: json_response({"seconds": 100})
        )
        self.server.set_speech_responder(lambda idx, body: wav_response(frames=2400))
        text = ("あ" * 50 + "。") * 6
        proc, out = self.run_say(text)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(len(self.server.duration_requests), 1)
        self.assertEqual(len(self.server.speech_requests), 2)
        inputs = [req["input"] for req in self.server.speech_requests]
        self.assertEqual("".join(inputs), text)
        for item in inputs:
            self.assertLessEqual(len(item), 4096)
        info = read_wav(out)
        self.assertEqual(info["rate"], 48000)
        self.assertEqual(info["channels"], 1)
        self.assertEqual(info["sampwidth"], 2)
        self.assertEqual(info["frames"], 2400 * 2 + 9600)
        silence = info["pcm"][2400 * 2 : (2400 + 9600) * 2]
        self.assertEqual(silence, b"\x00" * (9600 * 2))
        self.assertNotEqual(info["pcm"][: 2400 * 2], b"\x00" * (2400 * 2))
        self.assertNotEqual(info["pcm"][(2400 + 9600) * 2 :], b"\x00" * (2400 * 2))

    def test_duration_split_closes_scoped_tags_per_piece(self):
        self.server.set_duration_responder(
            lambda idx, body: json_response({"seconds": 100})
        )
        text = "【soft】" + ("い" * 50 + "。") * 6
        proc, _ = self.run_say(text)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertGreaterEqual(len(self.server.speech_requests), 2)
        for request in self.server.speech_requests:
            rendered = request["input"]
            self.assertTrue(rendered.startswith("<soft>"))
            self.assertTrue(rendered.endswith("</soft>"))
            self.assertEqual(rendered.count("<soft>"), rendered.count("</soft>"))
            self.assertGreater(rendered.count("<soft>"), 0)
            stripped = rendered.replace("<soft>", "").replace("</soft>", "")
            self.assertNotIn("【", stripped)
            self.assertNotIn("】", stripped)

    def test_duration_failure_falls_back_to_single_request(self):
        cases = [
            (404, text_response("missing", status=404)),
            (200, text_response("{bad json")),
        ]
        for index, (status, spec) in enumerate(cases):
            with self.subTest(status=status):
                self.server.speech_requests.clear()
                self.server.duration_requests.clear()
                self.server.set_duration_responder(lambda idx, body, spec=spec: spec)
                text = "あ" * 250 + "。"
                out = self.out_dir / f"fallback-{index}.wav"
                proc, _ = self.run_say(text, out=out)
                self.assertEqual(proc.returncode, 0, proc.stderr)
                self.assertEqual(len(self.server.duration_requests), 1)
                self.assertEqual(len(self.server.speech_requests), 1)
                self.assertEqual(self.server.speech_requests[0]["input"], text)
                self.assertTrue(out.exists())


class LongTextTest(BaseTest):
    def test_4096_split_preserves_all_characters(self):
        text = ("う" * 100 + "。") * 50
        self.assertGreater(len(text), 4096)
        proc, out = self.run_say(text)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertGreaterEqual(len(self.server.speech_requests), 2)
        inputs = [req["input"] for req in self.server.speech_requests]
        self.assertEqual("".join(inputs), text)
        for item in inputs:
            self.assertLessEqual(len(item), 4096)
        self.assertEqual(self.server.duration_requests, [])
        self.assertTrue(out.exists())
        self.assertEqual(read_wav(out)["rate"], 48000)

    def test_4096_split_does_not_cut_tags(self):
        text = ("え" * 100 + "[TAG]" + "<TAG2>") * 50 + "。"
        self.assertGreater(len(text), 4096)
        proc, _ = self.run_say(text)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        inputs = [req["input"] for req in self.server.speech_requests]
        self.assertGreaterEqual(len(inputs), 2)
        self.assertEqual("".join(inputs), text)
        for item in inputs:
            self.assertLessEqual(len(item), 4096)
            self.assertEqual(item.count("["), item.count("]"))
            self.assertEqual(item.count("<"), item.count(">"))

    def test_4096_split_with_scoped_style(self):
        text = "【soft】" + ("お" * 100 + "。") * 50
        proc, _ = self.run_say(text)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        inputs = [req["input"] for req in self.server.speech_requests]
        self.assertGreaterEqual(len(inputs), 2)
        stripped = "".join(
            item.replace("<soft>", "").replace("</soft>", "") for item in inputs
        )
        original = "".join(part for part in text.split("【soft】"))
        self.assertEqual(stripped, original)
        for item in inputs:
            self.assertEqual(item.count("<soft>"), item.count("</soft>"))
            self.assertTrue(item.startswith("<soft>"))
            self.assertTrue(item.endswith("</soft>"))


class WavValidationTest(BaseTest):
    def test_invalid_wavs_fail(self):
        valid = make_wav(frames=200)
        cases = {
            "44k": wav_response(frames=200, sample_rate=44100),
            "stereo": wav_response(frames=200, channels=2),
            "empty": wav_response(frames=0),
            "not-wav": text_response("not a wav file"),
            "truncated": (200, {"Content-Type": "audio/wav"}, valid[:-20]),
        }
        for name, spec in cases.items():
            with self.subTest(name=name):
                self.server.set_speech_responder(lambda idx, body, spec=spec: spec)
                out = self.out_dir / f"bad-{name}.wav"
                proc, _ = self.run_say("hello", out=out)
                self.assertEqual(proc.returncode, 1)
                self.assertEqual(proc.stdout, "")
                self.assertTrue(proc.stderr.strip())
                self.assertFalse(out.exists())
                self.assertEqual(self.tmp_leftovers(), [])


class AtomicTest(BaseTest):
    def test_failure_keeps_existing_output_and_cleans_tmp(self):
        out = self.out_dir / "existing.wav"
        out.write_bytes(b"OLD DATA")
        self.server.set_speech_responder(
            lambda idx, body: text_response("bad", status=400)
        )
        proc, _ = self.run_say("hello", out=out)
        self.assertEqual(proc.returncode, 1)
        self.assertEqual(out.read_bytes(), b"OLD DATA")
        self.assertEqual(self.tmp_leftovers(), [])

    def test_mid_group_failure_writes_nothing(self):
        self.server.set_duration_responder(
            lambda idx, body: json_response({"seconds": 100})
        )
        self.server.set_speech_responder(
            lambda idx, body: (
                text_response("bad", status=400)
                if idx == 2
                else wav_response(frames=2400)
            )
        )
        out = self.out_dir / "partial.wav"
        text = ("か" * 50 + "。") * 6
        proc, _ = self.run_say(text, out=out)
        self.assertEqual(proc.returncode, 1)
        self.assertFalse(out.exists())
        self.assertEqual(self.tmp_leftovers(), [])
        self.assertEqual(len(self.server.speech_requests), 2)

    def test_success_replaces_existing_output(self):
        out = self.out_dir / "existing.wav"
        out.write_bytes(b"OLD DATA")
        proc, _ = self.run_say("hello", out=out)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertTrue(out.read_bytes().startswith(b"RIFF"))
        self.assertEqual(self.tmp_leftovers(), [])


class RestartTest(BaseTest):
    def test_500_restarts_once_then_resends(self):
        self.server.set_speech_responder(
            lambda idx, body: (
                text_response("boom", status=500) if idx == 1 else wav_response()
            )
        )
        proc, out = self.run_say("hello")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(proc.stdout, "")
        self.assertEqual(len(self.server.speech_requests), 2)
        self.assertGreaterEqual(len(self.server.health_requests), 1)
        self.assertEqual(
            self.launchctl_calls(),
            [f"kickstart -k gui/{os.getuid()}/{SERVICE_LABEL}"],
        )
        self.assertTrue(out.exists())

    def test_repeated_500_restarts_only_once(self):
        self.server.set_speech_responder(
            lambda idx, body: text_response("boom", status=500)
        )
        proc, out = self.run_say("hello")
        self.assertEqual(proc.returncode, 1)
        self.assertEqual(proc.stdout, "")
        self.assertEqual(len(self.server.speech_requests), 2)
        self.assertEqual(len(self.launchctl_calls()), 1)
        self.assertFalse(out.exists())

    def test_connection_refused_health_timeout(self):
        sock = socket.socket()
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
        sock.close()
        env = self.base_env()
        env.update(
            {
                "IRODORI_URL": f"http://127.0.0.1:{port}",
                "IRODORI_HEALTH_TIMEOUT": "1",
                "IRODORI_TIMEOUT": "1",
            }
        )
        proc, _ = self.run_say("hello", env=env)
        self.assertEqual(proc.returncode, 1)
        self.assertEqual(proc.stdout, "")
        self.assertTrue(proc.stderr.strip())
        self.assertEqual(len(self.launchctl_calls()), 1)
        self.assertEqual(
            self.launchctl_calls()[0],
            f"kickstart -k gui/{os.getuid()}/{SERVICE_LABEL}",
        )

    def test_503_retries_without_restart(self):
        self.server.set_speech_responder(
            lambda idx, body: (
                text_response("busy", status=503) if idx == 1 else wav_response()
            )
        )
        proc, out = self.run_say("hello")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(len(self.server.speech_requests), 2)
        self.assertEqual(self.launchctl_calls(), [])
        self.assertTrue(out.exists())

    def test_303_retries_without_following_or_restart(self):
        self.server.set_speech_responder(
            lambda idx, body: (
                redirect_response("/redirect-target") if idx == 1 else wav_response()
            )
        )
        proc, out = self.run_say("hello")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(len(self.server.speech_requests), 2)
        self.assertEqual(self.launchctl_calls(), [])
        self.assertTrue(out.exists())

    def test_503_exhausts_attempts(self):
        self.server.set_speech_responder(
            lambda idx, body: text_response("busy", status=503)
        )
        proc, _ = self.run_say("hello")
        self.assertEqual(proc.returncode, 1)
        self.assertEqual(len(self.server.speech_requests), 3)
        self.assertEqual(self.launchctl_calls(), [])

    def test_4xx_fails_immediately_without_restart(self):
        self.server.set_speech_responder(
            lambda idx, body: text_response("bad", status=400)
        )
        proc, _ = self.run_say("hello")
        self.assertEqual(proc.returncode, 1)
        self.assertEqual(len(self.server.speech_requests), 1)
        self.assertEqual(self.launchctl_calls(), [])


class ExitCodeTest(BaseTest):
    def assert_exit2(self, proc):
        self.assertEqual(proc.returncode, 2)
        self.assertEqual(proc.stdout, "")
        self.assertTrue(proc.stderr.strip())
        self.assertEqual(self.server.speech_requests, [])
        self.assertEqual(self.server.duration_requests, [])

    def test_argument_errors(self):
        self.assert_exit2(self.run_proc(["only-text"]))
        self.assert_exit2(self.run_proc(["a", "b", "c"]))
        self.assert_exit2(self.run_proc(["", str(self.out_dir / "empty.wav")]))
        self.assert_exit2(self.run_proc(["   ", str(self.out_dir / "blank.wav")]))
        self.assert_exit2(self.run_proc(["hello", ""]))
        self.assertEqual(list(self.out_dir.iterdir()), [])

    def test_config_errors(self):
        missing = self.dir / "missing.json"
        env = self.base_env()
        env["IRODORI_SAY_CONFIG"] = str(missing)
        self.assert_exit2(
            self.run_proc(["hello", str(self.out_dir / "a.wav")], env=env)
        )

        self.config_path.write_text("{not json", encoding="utf-8")
        self.assert_exit2(self.run_proc(["hello", str(self.out_dir / "b.wav")]))

        invalid_configs = []
        missing_voice = make_config()
        del missing_voice["voice"]
        invalid_configs.append(missing_voice)
        invalid_configs.append(make_config(default_style="absent"))
        invalid_configs.append(
            make_config(
                styles={
                    "plain": {"inline_tag": None, "scoped": None},
                    "bad": {"inline_tag": None, "scoped": ["<x>", "<x>"]},
                }
            )
        )
        invalid_configs.append(
            make_config(
                styles={
                    "plain": {"inline_tag": None, "scoped": None},
                    "bad": {"inline_tag": None, "scoped": ["<x>"]},
                }
            )
        )
        invalid_configs.append(
            make_config(
                styles={
                    "plain": {"inline_tag": None, "scoped": None},
                    "one": {"inline_tag": "[dup]", "scoped": None},
                    "two": {"inline_tag": None, "scoped": ["[dup]", "</two>"]},
                }
            )
        )
        invalid_configs.append(make_config(seed="42"))
        invalid_configs.append(
            make_config(
                styles={
                    "plain": {"inline_tag": None, "scoped": None},
                    "bad": {"inline_tag": 5, "scoped": None},
                }
            )
        )
        for index, config in enumerate(invalid_configs):
            with self.subTest(index=index):
                self.config_path.write_text(json.dumps(config), encoding="utf-8")
                out = self.out_dir / f"cfg-{index}.wav"
                self.assert_exit2(self.run_proc(["hello", str(out)]))
                self.assertFalse(out.exists())

    def test_env_errors(self):
        for name, value in [
            ("IRODORI_TIMEOUT", "abc"),
            ("IRODORI_TRANSIENT_ATTEMPTS", "0"),
            ("IRODORI_RETRY_DELAY", "-1"),
            ("IRODORI_URL", "ftp://example.invalid"),
            ("IRODORI_FFMPEG", ""),
        ]:
            with self.subTest(name=name):
                env = self.base_env()
                env[name] = value
                out = self.out_dir / f"env-{name}.wav"
                self.assert_exit2(self.run_proc(["hello", str(out)], env=env))
                self.assertFalse(out.exists())


POSTPROCESS_FILTER = (
    "highpass=f=100,highpass=f=100,"
    "afftdn=nr=40:nf=-40,"
    "agate=threshold=0.015:ratio=4:range=0.0005:attack=3:release=120"
)


class PostprocessTest(BaseTest):
    def test_postprocess_argv_contract(self):
        proc, _ = self.run_say("hello")
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(proc.stdout, "")
        calls = self.ffmpeg_calls()
        self.assertEqual(len(calls), 1)
        self.assertEqual(
            calls[0]["argv"],
            [
                "-hide_banner",
                "-nostdin",
                "-loglevel",
                "error",
                "-f",
                "s16le",
                "-ar",
                "48000",
                "-ac",
                "1",
                "-i",
                "pipe:0",
                "-af",
                POSTPROCESS_FILTER,
                "-f",
                "s16le",
                "-ar",
                "48000",
                "-ac",
                "1",
                "pipe:1",
            ],
        )
        self.assertEqual(calls[0]["bytes"], 4800 * 2)

    def test_postprocess_runs_once_on_joined_pcm(self):
        self.server.set_duration_responder(
            lambda idx, body: json_response({"seconds": 100})
        )
        self.server.set_speech_responder(lambda idx, body: wav_response(frames=2400))
        text = ("あ" * 50 + "。") * 6
        proc, out = self.run_say(text)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(len(self.server.speech_requests), 2)
        calls = self.ffmpeg_calls()
        self.assertEqual(len(calls), 1)
        self.assertEqual(calls[0]["bytes"], 2400 * 2 * 2 + 9600 * 2)
        info = read_wav(out)
        self.assertEqual(info["frames"], 2400 * 2 + 9600)

    def test_missing_ffmpeg_fails_and_keeps_existing_output(self):
        out = self.out_dir / "out.wav"
        out.write_bytes(b"OLD DATA")
        env = self.base_env()
        env["IRODORI_FFMPEG"] = str(self.dir / "missing-ffmpeg")
        proc, _ = self.run_say("hello", out=out, env=env)
        self.assertEqual(proc.returncode, 1)
        self.assertEqual(out.read_bytes(), b"OLD DATA")
        self.assertEqual(self.tmp_leftovers(), [])

    def test_ffmpeg_nonzero_exit_fails(self):
        env = self.base_env()
        env["FAKE_FFMPEG_MODE"] = "fail"
        proc, out = self.run_say("hello", env=env)
        self.assertEqual(proc.returncode, 1)
        self.assertIn("ffmpeg failed (3)", proc.stderr)
        self.assertIn("fake ffmpeg error", proc.stderr)
        self.assertFalse(out.exists())
        self.assertEqual(self.tmp_leftovers(), [])

    def test_ffmpeg_length_mismatch_fails(self):
        env = self.base_env()
        env["FAKE_FFMPEG_MODE"] = "truncate"
        proc, out = self.run_say("hello", env=env)
        self.assertEqual(proc.returncode, 1)
        self.assertIn("PCM length", proc.stderr)
        self.assertFalse(out.exists())
        self.assertEqual(self.tmp_leftovers(), [])


class PostprocessFunctionTest(unittest.TestCase):
    def test_timeout_raises_runtime_failure(self):
        spec = importlib.util.spec_from_file_location("irodori_say", SCRIPT)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        with tempfile.TemporaryDirectory() as tmp:
            stub = Path(tmp) / "slow-ffmpeg"
            stub.write_text("#!/bin/sh\nsleep 5\n")
            stub.chmod(0o755)
            with self.assertRaises(module.RuntimeFailure) as ctx:
                module.postprocess_pcm(b"\x00\x00" * 10, str(stub), timeout=0.2)
            self.assertIn("timed out", str(ctx.exception))


@unittest.skipUnless(shutil.which("ffmpeg"), "ffmpeg not installed")
class RealFfmpegTest(BaseTest):
    def test_real_ffmpeg_keeps_wav_shape(self):
        env = self.base_env()
        env["IRODORI_FFMPEG"] = shutil.which("ffmpeg")
        proc, out = self.run_say("hello", env=env)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        info = read_wav(out)
        self.assertEqual(info["rate"], 48000)
        self.assertEqual(info["channels"], 1)
        self.assertEqual(info["sampwidth"], 2)
        self.assertEqual(info["frames"], 4800)
        self.assertEqual(self.tmp_leftovers(), [])


if __name__ == "__main__":
    unittest.main()
