# RunPod load-balancer health check: 204 while the model loads, 200 once the Strata server answers.
import os
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(os.environ.get("PORT", "8080"))
HEALTH_PORT = int(os.environ.get("PORT_HEALTH", "8081"))


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        try:
            ready = urllib.request.urlopen(f"http://127.0.0.1:{PORT}/health", timeout=3).status == 200
        except Exception:
            ready = False
        self.send_response(200 if ready else 204)
        self.end_headers()

    def log_message(self, *args):
        pass


ThreadingHTTPServer(("0.0.0.0", HEALTH_PORT), Handler).serve_forever()
