"""Tiny loopback HTTP server standing in for the Irodori TTS server in tests."""

import json
import struct
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SAMPLE_RATE = 48000


def make_wav(
    frames=4800, *, sample_rate=48000, channels=1, bits=16, value=1234, data=None
):
    """Return a PCM WAV file with constant samples (unless data is given)."""
    if data is None:
        if bits == 16:
            if channels == 1:
                data = struct.pack("<h", value) * frames
            else:
                frame = struct.pack("<" + "h" * channels, *([value] * channels))
                data = frame * frames
        elif bits == 8:
            data = bytes([value & 0xFF]) * frames * channels
        else:
            data = b"\x00" * (frames * channels * (bits // 8))
    block_align = channels * (bits // 8)
    byte_rate = sample_rate * block_align
    fmt = struct.pack("<HHIIHH", 1, channels, sample_rate, byte_rate, block_align, bits)
    chunks = b"fmt " + struct.pack("<I", len(fmt)) + fmt
    chunks += b"data" + struct.pack("<I", len(data)) + data
    if len(data) % 2:
        chunks += b"\x00"
    return b"RIFF" + struct.pack("<I", 4 + len(chunks)) + b"WAVE" + chunks


def json_response(obj, status=200):
    body = json.dumps(obj).encode("utf-8")
    return status, {"Content-Type": "application/json"}, body


def text_response(body, status=200):
    if isinstance(body, str):
        body = body.encode("utf-8")
    return status, {"Content-Type": "text/plain"}, body


def redirect_response(location="/elsewhere", status=303):
    return status, {"Location": location, "Content-Type": "text/plain"}, b""


def wav_response(frames=4800, **kwargs):
    return 200, {"Content-Type": "audio/wav"}, make_wav(frames=frames, **kwargs)


class FakeServer:
    """Threaded loopback server with replaceable responders.

    Responders take (request_index, parsed_body) and return a response tuple
    (status, headers_dict, body_bytes) or None for the default response.
    """

    def __init__(self):
        self.speech_requests = []
        self.duration_requests = []
        self.health_requests = []
        self._speech_responder = None
        self._duration_responder = None
        self._health_responder = None
        self._lock = threading.Lock()
        outer = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *args):
                return

            def _read_body(self):
                length = int(self.headers.get("Content-Length", "0") or 0)
                return self.rfile.read(length) if length > 0 else b""

            def _send(self, spec):
                if spec is None:
                    spec = wav_response()
                if isinstance(spec, int):
                    spec = text_response("", status=spec)
                status, headers, body = spec
                self.send_response(status)
                for key, value in headers.items():
                    self.send_header(key, value)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                if self.command != "HEAD":
                    self.wfile.write(body)

            def do_GET(self):
                if self.path == "/health":
                    with outer._lock:
                        outer.health_requests.append(self.path)
                        index = len(outer.health_requests)
                        responder = outer._health_responder
                    spec = responder(index, None) if responder else None
                    if spec is None:
                        spec = json_response({"status": "ok"})
                    self._send(spec)
                else:
                    self._send(text_response("not found", status=404))

            def do_POST(self):
                raw = self._read_body()
                try:
                    body = json.loads(raw.decode("utf-8")) if raw else None
                except (ValueError, UnicodeDecodeError):
                    body = raw
                if self.path == "/v1/audio/speech":
                    with outer._lock:
                        outer.speech_requests.append(body)
                        index = len(outer.speech_requests)
                        responder = outer._speech_responder
                    spec = responder(index, body) if responder else None
                    self._send(spec)
                elif self.path == "/v1/audio/speech/duration":
                    with outer._lock:
                        outer.duration_requests.append(body)
                        index = len(outer.duration_requests)
                        responder = outer._duration_responder
                    spec = responder(index, body) if responder else None
                    if spec is None:
                        spec = json_response({"seconds": 1.0})
                    self._send(spec)
                else:
                    self._send(text_response("not found", status=404))

        self._httpd = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self._httpd.daemon_threads = True
        self.port = self._httpd.server_address[1]
        self.url = f"http://127.0.0.1:{self.port}"
        self._thread = None

    def start(self):
        self._thread = threading.Thread(target=self._httpd.serve_forever, daemon=True)
        self._thread.start()
        return self

    def stop(self):
        self._httpd.shutdown()
        self._httpd.server_close()
        if self._thread is not None:
            self._thread.join(timeout=5)

    def set_speech_responder(self, responder):
        with self._lock:
            self._speech_responder = responder

    def set_duration_responder(self, responder):
        with self._lock:
            self._duration_responder = responder

    def set_health_responder(self, responder):
        with self._lock:
            self._health_responder = responder
