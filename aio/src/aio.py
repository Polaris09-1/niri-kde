"""Local-only read-only monitor for the Monitor AIO node."""
import argparse
import json
import shutil
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


def metrics():
    fields = {}
    for line in Path("/proc/meminfo").read_text().splitlines():
        name, value = line.split(":", 1)
        fields[name] = int(value.split()[0])
    total = fields["MemTotal"]
    available = fields.get("MemAvailable", fields.get("MemFree", 0))
    disk = shutil.disk_usage("/")
    uptime = float(Path("/proc/uptime").read_text().split()[0])
    load = Path("/proc/loadavg").read_text().split()[:3]
    return {
        "memory_used_percent": round(100 * (total - available) / total, 1),
        "role": "cpu-services-and-desktop",
        "state": "ready",
        "memory_total_mib": round(total / 1024),
        "memory_available_mib": round(available / 1024),
        "disk_free_gib": round(disk.free / 2**30, 1),
        "load_average": [float(i) for i in load],
        "uptime_seconds": round(uptime),
        "timestamp": round(time.time()),
        "gpu_tasks_allowed": False,
        "camera_streaming": False,
        "microphone_streaming": False,
    }


HTML = """<!doctype html>
<html lang="es"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Monitor AIO · Recursos</title>
<style>
:root{color-scheme:dark;font:16px system-ui;background:#16141a;color:#efebf0}
body{max-width:880px;margin:40px auto;padding:24px} h1{font-size:2.3rem;margin-bottom:0;color:#fba8cb}
p{color:#bcb4c0} #cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(210px,1fr));gap:14px;margin:24px 0}
article{background:#211e27;padding:18px;border:1px solid #44384b;border-radius:10px} b{display:block;font-size:1.5rem;margin-top:8px;color:#fef8fc} small{color:#bcb4c0}
#state{color:#bbf7d0} footer{border-top:1px solid #44384b;padding-top:18px}
</style>
<h1>Monitor AIO</h1><p id="state">Consultando estado…</p>
<div id="cards"></div><footer>Uso del sistema completo, calculado con MemAvailable. Actualización cada 5 segundos.</footer>
<script>
const cards=document.getElementById("cards"), indicator=document.getElementById("state");
async function update(){
  try {
    const r = await fetch("/api/status",{cache:"no-store"});
    if(!r.ok) throw Error("status");
    const m = await r.json();
    indicator.textContent="Servicio activo";
    const rows=[["RAM en uso",m.memory_used_percent+" %"],["RAM disponible",m.memory_available_mib+" MiB"],["RAM total",m.memory_total_mib+" MiB"],["Disco libre",m.disk_free_gib+" GiB"],["Carga 1/5/15 min",m.load_average.join(" / ")],["Tiempo activo",Math.floor(m.uptime_seconds / 60)+" min"]];
    cards.replaceChildren(...rows.map(([k,v])=>{const c=document.createElement("article"), l=document.createElement("small"), b=document.createElement("b");l.textContent=k;b.textContent=v;c.append(l,b);return c;}));
  } catch {indicator.textContent="Sin comunicación con el servicio";cards.replaceChildren();}
}
update();setInterval(update,5000);
</script></html>"""


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        # No registrar peticiones locales ni parámetros de URLs.
        pass

    def send_payload(self, status, body, content_type):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Content-Security-Policy", "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        port = self.server.server_address[1]
        if self.headers.get("Host") not in {f"127.0.0.1:{port}", f"localhost:{port}"}:
            self.send_payload(403, b'{}', "application/json")
            return
        try:
            if self.path == "/":
                self.send_payload(200, HTML.encode(), "text/html; charset=utf-8")
            elif self.path == "/health":
                self.send_payload(200, b'{"status":"ok"}', "application/json")
            elif self.path == "/api/status":
                self.send_payload(200, json.dumps(metrics()).encode(), "application/json")
            else:
                self.send_payload(404, b'{"error":"not_found"}', "application/json")
        except OSError:
            self.send_payload(503, b'{"error":"unavailable"}', "application/json")


def create_server(port=8765):
    return ThreadingHTTPServer(("127.0.0.1", port), Handler)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=8765)
    args = parser.parse_args()
    if not 1 <= args.port <= 65535:
        parser.error("invalid port")
    with create_server(args.port) as server:
        print(f"Monitor AIO: http://127.0.0.1:{args.port}", flush=True)
        server.serve_forever()


if __name__ == "__main__":
    main()
