import json
import os
import shutil
import subprocess
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REQUESTS = []


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        REQUESTS.append((self.path, self.headers.get("Authorization")))
        if self.path == "/v1/models":
            payload = {
                "object": "list",
                "data": [
                    {
                        "id": "nw-large",
                        "max_model_len": 1000000,
                        "architecture": {
                            "input_modalities": ["text"],
                            "output_modalities": ["text"],
                        },
                        "metadata": {
                            "capabilities": {"reasoning": True},
                            "reasoning": {
                                "supported_efforts": ["high", "none"],
                                "default_enabled": True,
                            },
                            "limits": {"max_context_length": 1000000},
                        },
                    }
                ],
            }
        elif self.path.startswith("/v1/usage/sessions/session-1"):
            payload = {
                "session_id": "session-1",
                "totals": {},
                "turns": [
                    {
                        "request_id": "request-1",
                        "requested_model": "nw-large",
                        "energy_joules": 4.99,
                        "energy_kwh": 0.000001386,
                        "duration_seconds": 0.361,
                        "cost_usd": 0.00001,
                        "total_tokens": 68,
                    }
                ],
            }
        else:
            self.send_error(404)
            return
        body = json.dumps(payload).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass


def main():
    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    temp = Path(tempfile.mkdtemp())
    try:
        package = temp / "data/maki/site/pack/dev/start/maki-neuralwatt"
        package.parent.mkdir(parents=True)
        shutil.copytree(ROOT, package, ignore=shutil.ignore_patterns(".git", "target", "__pycache__"))
        manifest = package / "plugin.toml"
        manifest.write_text(manifest.read_text().replace(
            'net_hosts = ["api.neuralwatt.com"]',
            'net_hosts = ["api.neuralwatt.com", "127.0.0.1"]',
        ))
        shutil.copy(package / "tests/spec.lua", package / "plugin/zz_neuralwatt_spec.lua")
        config = temp / "config/maki"
        config.mkdir(parents=True)
        (config / "init.lua").write_text(
            'maki.setup({ net = { allowed_private_hosts = { "127.0.0.1" } } })\n'
        )
        (temp / "state/maki").mkdir(parents=True)
        env = os.environ.copy()
        env.update(
            {
                "XDG_CONFIG_HOME": str(temp / "config"),
                "XDG_DATA_HOME": str(temp / "data"),
                "XDG_STATE_HOME": str(temp / "state"),
                "NEURALWATT_BASE_URL": f"http://127.0.0.1:{server.server_port}/v1",
                "NEURALWATT_API_KEY": "integration-test-key",
                "NEURALWATT_TEST_INTEGRATION": "1",
                "MAKI_LOG": "error",
            }
        )
        result = subprocess.run(
            ["maki", "models"],
            cwd=ROOT,
            env=env,
            text=True,
            capture_output=True,
            timeout=45,
            check=False,
        )
        if result.returncode != 0:
            raise RuntimeError(f"maki models failed ({result.returncode}):\n{result.stdout}\n{result.stderr}")
        paths = [path for path, _ in REQUESTS]
        logs = "\n".join(
            f"{path}:\n{path.read_text(errors='replace')}"
            for path in (temp / "state").rglob("*.log")
        )
        diagnostics = f"requests: {paths}\nstdout:\n{result.stdout}\nstderr:\n{result.stderr}\nlogs:\n{logs}"
        if "/v1/models" not in paths:
            raise AssertionError(f"model discovery did not run\n{diagnostics}")
        if not any(path.startswith("/v1/usage/sessions/session-1") for path in paths):
            raise AssertionError(f"usage request did not run\n{diagnostics}")
        for path, authorization in REQUESTS:
            if authorization != "Bearer integration-test-key":
                raise AssertionError(f"incorrect credentials on {path}")
        print("unit specs and local Maki integration passed")
    finally:
        server.shutdown()
        server.server_close()
        thread.join()
        shutil.rmtree(temp)


if __name__ == "__main__":
    main()
