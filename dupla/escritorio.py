"""Punto de entrada de Dupla desde el menú de aplicaciones."""
import argparse
import shlex
import sys
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import socket
import ssl
import subprocess
import threading
import time
import webbrowser

import dupla as d


def addresses():
    result = []
    for net in d.interfaces():
        name = net.get("ifname")
        if not name or not (Path("/sys/class/net")/name/"device").exists():
            continue
        for addr in net.get("addr_info", []):
            try:
                result.append(d.private(addr["local"]))
            except (KeyError,ValueError):
                pass
    return result


def temporary(peer, local, dev):
    if not shutil.which("firewall-cmd") or not shutil.which("pkexec"):
        raise ValueError("Falta firewalld o pkexec. Puedes probar sin permiso temporal.")
    zone = d.run("firewall-cmd", "--get-zone-of-interface="+dev)
    if not re.fullmatch(r"[\w-]+",zone):
        raise ValueError("Revisa la zona de firewalld para la interfaz activa.")
    rule = d.rule(peer,local,d.PORT,"tcp")
    args = ["/usr/bin/firewall-cmd","--zone="+zone]
    if subprocess.call([*args,"--query-rich-rule="+rule],stdout=subprocess.DEVNULL)==0:
        return
    subprocess.run(["/usr/bin/pkexec",*args,"--add-rich-rule="+rule,"--timeout=300"],
                   check=True,timeout=70,stdin=subprocess.DEVNULL)


class Hub:
    def __init__(self):
        self.token = secrets.token_urlsafe(32)
        self.dead = threading.Event()
        self.loaded = threading.Event()
        self.guard = threading.RLock()
        self.stage = "idle"
        self.note = self.pin = ""
        try:
            self.ips = addresses()
        except (OSError,ValueError,subprocess.SubprocessError):
            self.ips = []
        if not self.ips:
            self.note = "Revisa tu conexión Wi-Fi o Ethernet y vuelve a abrir Dupla."
        self.last = time.monotonic()
        self.session = None
        self.sock = None

    def status(self):
        with self.guard:
            self.last = time.monotonic()
            return dict(stage=self.stage,note=self.note,pin=self.pin,ips=self.ips)

    def begin(self, payload):
        role, peer, pin = (payload.get(k,"") for k in ("role","peer","pin"))
        if role not in ("aio","laptop") or not isinstance(peer,str) or not isinstance(pin,str):
            raise ValueError("Comprueba el rol y los datos.")
        peer = d.private(peer.strip())
        if role == "laptop" and not re.fullmatch("[0-9a-fA-F]{32}", "".join(pin.split())):
            raise ValueError("Copia los ocho grupos de la clave de la AIO.")
        with self.guard:
            if self.stage not in ("idle","error"):
                raise ValueError("Ya hay un enlace en curso.")
            self.stage,self.note = "busy","Comprobando la ruta local…"
            key = secrets.token_bytes(16) if role == "aio" else bytes.fromhex(pin)
            threading.Thread(target=self.link,args=(role,peer,key,payload.get("permit") is True),
                             daemon=True).start()

    def link(self,role,peer,key,permit):
        error = "No se pudo conectar. Comprueba la IP, la clave y el cortafuegos."
        try:
            local,dev = d.route(peer)
            if local not in self.ips:
                raise ValueError("Usa Wi-Fi o Ethernet físico y vuelve a abrir Dupla.")
            if role == "aio":
                if permit:
                    self.note = "Autoriza en el diálogo del sistema el permiso temporal de cinco minutos."
                    temporary(peer,local,dev)
                with self.guard:
                    self.pin = " ".join(key[i:i+4].hex() for i in range(0,16,4))
                    self.note = f"En la laptop indica {local} y escribe esta clave. Caduca en cinco minutos."
                    self.stage = "waiting"
                sock = d.accept(local,peer,key,cancel=self.dead)
            else:
                self.note = "Verificando la clave del otro equipo…"
                sock = d.connect(local,peer,key)
            with sock:
                # Confirmar la identidad TLS en ambos extremos antes de mostrar el panel.
                sock.setsockopt(socket.IPPROTO_TCP,socket.TCP_NODELAY,1)
                if role == "laptop":
                    sock.sendall(b"D")
                    if sock.recv(1)!=b"A":
                        raise ValueError("Actualiza Dupla en ambos equipos.")
                else:
                    if sock.recv(1)!=b"D":
                        raise ValueError("Abre Dupla desde el menú en ambos equipos.")
                    sock.sendall(b"A")
                with self.guard:
                    if self.dead.is_set():
                        return
                    self.sock = sock
                    self.pin = self.note = ""
                    self.session = d.Session(role,peer,desktop=True)
                    self.session.token = self.token
                    self.stage = "connected"
                self.session.exchange(sock)
                self.dead.set()
                return
        except TimeoutError:
            error = "Se agotó el tiempo. Crea una invitación nueva en la AIO."
        except ValueError as exc:
            error = str(exc)
        except subprocess.SubprocessError:
            error = "Comprueba la ruta y el permiso temporal de firewalld."
        except (OSError,KeyError,IndexError):
            pass
        with self.guard:
            self.stage,self.note,self.pin = "error",error,""

    def close(self):
        self.dead.set()
        if self.session:
            self.session.stop.set()
            self.session.control.stop()
            self.session.clip.enable(False)
        if self.sock:
            try:
                self.sock.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass


class Home(d.Panel):
    def do_GET(self):
        assets = {"/inicio":("inicio.html","text/html"), "/inicio.js":("inicio.js","text/javascript"),
                  "/marca.svg":("marca.svg","image/svg+xml")}
        if self.path not in assets:
            return super().do_GET()
        if not self.allowed():
            return self.send(b"{}",code=403)
        name, mime = assets[self.path]
        self.send((d.HERE/name).read_bytes(),mime)

    def do_POST(self):
        hub = self.server.hub
        if (not self.allowed() or self.headers.get("Origin") != "http://"+self.headers["Host"]
                or not secrets.compare_digest(self.headers.get("X-Session","").encode(),hub.token.encode())):
            return self.send(b"{}",code=403)
        if self.path == "/energy":
            try:
                subprocess.Popen([str(Path.home()/".local/bin/ajustes-abrir.sh"),"energia"],
                                  start_new_session=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
            except OSError:
                return self.send(b"{}",code=409)
            return self.send(b"{}")
        if self.path not in ("/begin","/status","/cancel"):
            if not hub.session:
                return self.send(b"{}",code=409)
            self.server.session = hub.session
            return super().do_POST()
        try:
            n = int(self.headers.get("Content-Length","0"))
            if not 0 <= n <= 2048:
                raise ValueError()
            req = json.loads(self.rfile.read(n) or b"{}")
            if not isinstance(req,dict):
                raise ValueError()
            if self.path == "/begin":
                hub.begin(req)
            if self.path == "/status":
                hub.loaded.set()
            result = hub.status()
        except (ValueError,RecursionError) as exc:
            result = dict(stage="error",note=str(exc) or "Datos inválidos.")
        try:
            self.send(json.dumps(result).encode())
        finally:
            if self.path == "/cancel" and not hub.session:
                hub.close()


def notice(text):
    if os.isatty(2):
        print(text, file=sys.stderr, flush=True)
    elif shutil.which("notify-send"):
        try:
            subprocess.run(["notify-send","Dupla",text], timeout=3, check=False)
        except (OSError,subprocess.SubprocessError):
            pass


def open_browser(hub,url,mode):
    """El primer POST autenticado confirma que la página ejecutó el JS."""
    if mode == "manual":
        return
    if mode == "auto":
        # Un abridor puede quedar esperando a que se cierre el navegador.
        def default():
            try:
                webbrowser.open(url,new=2)
            except (OSError,webbrowser.Error,subprocess.SubprocessError):
                pass
        threading.Thread(target=default,daemon=True).start()
        if hub.loaded.wait(8) or hub.dead.is_set():
            return
    firefox = shutil.which("firefox")
    if firefox and not hub.loaded.is_set() and not hub.dead.is_set():
        try:
            proc = subprocess.Popen([firefox,"--new-tab",url],stdin=subprocess.DEVNULL,
                                    stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,
                                    start_new_session=True)
            threading.Thread(target=proc.wait,daemon=True).start()
            if hub.loaded.wait(12):
                return
        except OSError:
            pass
    if not hub.dead.is_set() and not hub.loaded.is_set():
        notice("No se pudo confirmar la apertura. Ejecuta en una terminal " +
               "/usr/bin/python3 -B " + shlex.quote(str(Path(__file__).resolve())) + " --manual")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--manual",dest="mode",action="store_const",const="manual",
                       help="mostrar el enlace privado únicamente en la terminal")
    group.add_argument("--firefox",dest="mode",action="store_const",const="firefox",
                       help="abrir directamente en Firefox")
    parser.set_defaults(mode="auto")
    mode = parser.parse_args().mode
    if mode=="manual" and not os.isatty(1):
        raise SystemExit("El enlace privado requiere una terminal interactiva.")
    if not getattr(ssl,"HAS_PSK",False) or os.geteuid()==0:
        notice("Abre Dupla como usuario de Niri con Python 3.13+ y TLS-PSK.")
        raise SystemExit(1)
    hub = Hub()
    with d.ThreadingHTTPServer(("127.0.0.1",0),Home) as server:
        server.hub = hub
        server.timeout = .35
        url = f"http://127.0.0.1:{server.server_port}/inicio#{hub.token}"
        if os.isatty(1):
            print("Panel privado de Dupla ·",url,flush=True)
        threading.Thread(target=open_browser,args=(hub,url,mode),daemon=True).start()
        try:
            while not hub.dead.is_set():
                server.handle_request()
                if not hub.session and time.monotonic()-hub.last > (100 if hub.loaded.is_set() else 300):
                    break
        finally:
            hub.close()


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
    except OSError as exc:
        notice(f"No se pudo iniciar el panel local ({exc.strerror}).")
        raise SystemExit(1)
