"""Local-only interactive dashboard. No writes or shell expansion."""
import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import mimetypes
import subprocess
from threading import BoundedSemaphore
from urllib.parse import urlsplit

from run_sim import HERE, patch, simulate

slots = BoundedSemaphore(2)


class Handler(BaseHTTPRequestHandler):
    def respond(self, body, mime="application/json", status=200):
        if not isinstance(body, bytes):
            body = json.dumps(body, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", mime+"; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        name = urlsplit(self.path).path[1:] or "index.html"
        if name == "api/live":
            return self.respond({"live": True})
        if name not in ("index.html", "app.js", "style.css", "report.md", "sim_data.json"):
            return self.send_error(404)
        path = HERE / ("dist" if name in ("report.md", "sim_data.json") else "web") / name
        if not path.is_file():
            return self.send_error(404)
        self.respond(path.read_bytes(), mimetypes.guess_type(name)[0])

    def do_POST(self):
        if self.path not in ("/api/simulate", "/api/patch"):
            return self.send_error(404)
        if self.headers.get_content_type() != "application/json":
            return self.send_error(415)
        if not slots.acquire(False):
            return self.respond({"error": "busy"}, status=429)
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if not 0 < length <= 65536:
                return self.send_error(413)
            cfg = json.loads(self.rfile.read(length))
            if not isinstance(cfg, dict):
                raise ValueError("object expected")
            if self.path == "/api/patch":
                simulate({"engine": "catalog", "overrides": cfg})
                return self.respond({"diff": patch(cfg)})
            self.respond(simulate(cfg))
        except (ValueError, KeyError, TypeError, AttributeError, subprocess.TimeoutExpired) as exc:
            self.respond({"error": str(exc)}, status=400)
        finally:
            slots.release()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=8765)
    server = ThreadingHTTPServer(("127.0.0.1", parser.parse_args().port), Handler)
    print(f"http://127.0.0.1:{server.server_port}", flush=True)
    server.serve_forever()
