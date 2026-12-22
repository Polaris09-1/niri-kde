"""Sesión de dos equipos, sin demonio permanente. Python 3.13+ con TLS-PSK."""
import argparse
import getpass
import http.client
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import ipaddress
import json
import os
from pathlib import Path
import queue
import re
import secrets
import shutil
import socket
import ssl
import subprocess
import threading
import time
import webbrowser
import tempfile

from clipboard_sync import Clipboard
from control import Control

HERE = Path(__file__).resolve().parent
PORT = 48765
LIMIT = 65536
LAN = tuple(map(ipaddress.ip_network, ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")))
WIRE = ipaddress.ip_network("10.77.0.0/30")


def run(*args):
    return subprocess.check_output(args, text=True, timeout=12).strip()


def private(value):
    addr = ipaddress.IPv4Address(value)
    if not any(addr in net for net in LAN):
        raise ValueError("Se necesita una IPv4 privada de la red local.")
    return str(addr)


def interfaces():
    # Algunas salidas de iproute2 contienen {} entre interfaces activas.
    rows = json.loads(run("ip", "-j", "address", "show", "up"))
    if not isinstance(rows,list):
        raise ValueError("La lista de interfaces no tiene el formato esperado.")
    result = []
    for row in rows:
        if not isinstance(row,dict):
            continue
        name = row.get("ifname")
        if not isinstance(name,str) or not re.fullmatch(r"[\w.-]+",name) or name in (".",".."):
            continue
        addresses = row.get("addr_info")
        if not isinstance(addresses,list):
            continue
        valid = [a for a in addresses if isinstance(a,dict) and isinstance(a.get("local"),str)]
        if valid:
            result.append(dict(row,addr_info=valid))
    return result


def route(peer):
    dest = private(peer)
    routes = json.loads(run("ip", "-j", "-4", "route", "get", dest))
    if not isinstance(routes,list):
        raise ValueError("No hay una ruta IPv4 disponible.")
    info = next((row for row in routes if isinstance(row,dict) and row), {})
    dev = info.get("dev")
    if (info.get("gateway") or not isinstance(dev,str) or dev in ("lo",".","..")
            or not re.fullmatch(r"[\w.-]+",dev)):
        raise ValueError("Usa otro equipo de la misma red sin puerta de enlace intermedia.")
    local = private(info.get("prefsrc", ""))
    for interface in interfaces():
        if interface.get("ifname") != dev or interface.get("link_type") != "ether":
            continue
        for addr in interface.get("addr_info",[]):
            prefix = addr.get("prefixlen")
            if addr.get("local") != local or type(prefix) is not int or not 0 <= prefix <= 32:
                continue
            net = ipaddress.ip_interface(f"{local}/{prefix}").network
            target = ipaddress.ip_address(dest)
            if target in net and dest != local and target not in (net.network_address, net.broadcast_address):
                return local, dev
    raise ValueError("No encuentro una ruta local directa por Wi-Fi o Ethernet.")



SIDES = {"left": "izquierda", "right": "derecha", "top": "arriba", "bottom": "abajo"}


def position(peer, side=None):
    """Solo se opera sobre la conexión de la IP ya elegida localmente."""
    peer = private(peer)
    if side is not None and (not isinstance(side, str) or side not in SIDES):
        raise ValueError("Lado desconocido.")
    def cli(*args):
        return subprocess.check_output(["lan-mouse", "cli", *args], text=True,
                                       stderr=subprocess.DEVNULL, timeout=2)
    def lookup():
        records = re.findall(r"^id (\d+): .*? \((left|right|top|bottom)\) active: (true|false), ips: (.*)$",
                             cli("list"), re.M | re.I)
        hits = [row for row in records if peer in re.findall(r"(?<![\w.:])\d+(?:\.\d+){3}(?![\w.])", row[3])]
        if len(hits) != 1:
            raise ValueError("Añade la IP de la AIO una sola vez en Lan Mouse de la laptop.")
        handle, before, active, _ = hits[0]
        if active.lower() != "true":
            raise ValueError("Activa la conexión de la AIO en Lan Mouse.")
        if any(h != handle and p.lower() == side and a.lower() == "true" for h, p, a, _ in records):
            raise ValueError("Ese borde ya lo usa otra conexión.")
        return handle, before.lower()
    try:
        handle, current = lookup()
        if side is None:
            return dict(side=current, note="AIO · " + SIDES[current])
        if current != side:
            cli("set-position", handle, side)
            if lookup() != (handle, side):
                raise ValueError("Comprueba el cambio en Lan Mouse.")
    except (OSError, subprocess.SubprocessError) as e:
        raise ValueError("Abre Lan Mouse en la laptop y vuelve a elegir el lado.") from e
    try:
        saved = mouse_profile(peer, side, update=True)
    except OSError:
        saved = False
    return dict(side=side, note="AIO · " + SIDES[side] + (" · guardado" if saved else " · solo en esta sesión"))



def mouse_profile(peer, side, update=False):
    """Configuración voluntaria para un primer arranque de Lan Mouse."""
    if side not in ("left", "right", "top", "bottom"):
        raise ValueError("Lado desconocido.")
    peer = private(peer)
    base = os.environ.get("XDG_CONFIG_HOME") or str(Path.home() / ".config")
    config = Path(base) / "lan-mouse" / "config.toml"
    if not config.is_absolute():
        raise ValueError("XDG_CONFIG_HOME debe ser una ruta absoluta.")
    config.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    profile = ('# Perfil local. Revisa la huella en el equipo receptor.\n'
               'release_bind = ["KeyA", "KeyS", "KeyD", "KeyF"]\n'
               'port = 4242\n[[clients]]\n'
               f'position = "{side}"\nips = ["{peer}"]\nactivate_on_startup = true\n')
    if update:
        if config.is_symlink() or not config.is_file() or config.stat().st_size > 1024:
            return False
        old = config.read_bytes()
        if not any(old == profile.replace(f'position = "{side}"', f'position = "{pos}"').encode()
                   for pos in SIDES):
            return False
        with tempfile.NamedTemporaryFile(dir=config.parent, delete=False) as file:
            file.write(profile.encode())
        try:
            if config.is_symlink() or config.read_bytes() != old:
                return False
            os.replace(file.name, config)
        finally:
            Path(file.name).unlink(missing_ok=True)
        return True
    # Apertura exclusiva, sin seguir enlaces ni truncar un archivo existente.
    try:
        fd = os.open(config, os.O_CREAT | os.O_WRONLY | os.O_EXCL, 0o600)
    except FileExistsError:
        print("Ya tienes configuración. Se conserva, añade la IP desde Lan Mouse.")
        return False
    with os.fdopen(fd, "w") as file:
        file.write(profile)
    print("Creado", config, "· A+S+D+F simultáneas para liberar el puntero.")
    return True


def diagnose():
    print("IPv4 locales · usa la de la misma red en el otro equipo")
    for interface in interfaces():
        for addr in interface.get("addr_info", []):
            try:
                print(interface["ifname"], private(addr.get("local", "")))
            except ValueError:
                pass
    print("Sesión", os.getenv("XDG_SESSION_TYPE", "sin identificar"))
    print("TLS-PSK", "OK" if getattr(ssl, "HAS_PSK", False) else "requiere Python 3.13+ con OpenSSL PSK")
    for cmd in ("firefox", "lan-mouse", "firewall-cmd", "nmcli", "wayland-info", "wl-paste", "wl-copy"):
        print(cmd, "disponible" if shutil.which(cmd) else "no encontrado")
    if shutil.which("wayland-info") and os.getenv("WAYLAND_DISPLAY"):
        protocols = run("wayland-info")
        for name in ("zwp_keyboard_shortcuts_inhibit_manager_v1", "zwp_pointer_constraints_v1",
                     "zwp_relative_pointer_manager_v1", "zwlr_data_control_manager_v1", "zwlr_layer_shell_v1", "zwlr_virtual_pointer_manager_v1", "zwp_virtual_keyboard_manager_v1"):
            print(name, "OK" if name in protocols else "no anunciado")
    if shutil.which("systemctl"):
        for unit in ("pipewire", "xdg-desktop-portal", "xdg-desktop-portal-gnome"):
            print(unit, "activo" if subprocess.call(["systemctl", "--user", "is-active", "--quiet", unit]) == 0 else "sin activar")


def rule(peer, local, port, proto):
    return (f'rule family="ipv4" source address="{private(peer)}/32" '
            f'destination address="{private(local)}/32" port port="{port}" protocol="{proto}" accept')


def firewall(peer, local, dev, mouse=False):
    if not shutil.which("firewall-cmd") or subprocess.call(
            ["firewall-cmd", "--state"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL):
        print("Sin firewalld activo. Si usas otro cortafuegos, consulta la guía.")
        return
    try:
        zone = run("firewall-cmd", "--get-zone-of-interface=" + dev)
    except subprocess.CalledProcessError:
        zone = ""
    if not zone or zone == "no zone":
        zone = run("firewall-cmd", "--get-default-zone")
    if not re.fullmatch(r"[\w.-]+", zone):
        raise ValueError("Comprueba la zona de firewalld.")
    port, proto, ttl = (4242, "udp", 3600) if mouse else (PORT, "tcp", 300)
    entry = rule(peer, local, port, proto)
    base = ["firewall-cmd", "--zone=" + zone]
    if subprocess.call([*base, "--query-rich-rule=" + entry], stdout=subprocess.DEVNULL) == 0:
        return
    print(f"Regla temporal en {zone} para {peer} → {local} · {port}/{proto} · {ttl // 60} min")
    if input("¿Permitir con sudo? [s/N] ").strip().lower() == "s":
        subprocess.run(["sudo", *base, "--add-rich-rule=" + entry, "--timeout=" + str(ttl)], check=True)
    else:
        print("Se conserva la política actual.")


def ethernet(role, dev, apply=False):
    if not re.fullmatch(r"[A-Za-z][\w.-]{0,14}", dev) or run("nmcli", "-g", "GENERAL.TYPE", "device", "show", dev) != "ethernet":
        raise ValueError("Elige una interfaz Ethernet real de nmcli device status.")
    if not (Path("/sys/class/net") / dev / "device").exists():
        raise ValueError("Se necesita un adaptador físico.")
    name = "niri-direct-" + role
    if name in run("nmcli", "-g", "NAME", "connection", "show").splitlines():
        raise ValueError("Perfil existente. Revísalo con nmcli connection show " + name)
    if run("nmcli", "-g", "GENERAL.CONNECTION", "device", "show", dev) not in ("", "--"):
        raise ValueError("La interfaz ya tiene un perfil activo. No se sustituye.")
    for r in json.loads(run("ip", "-j", "-4", "route", "show", "table", "all")):
        dst = r.get("dst", "default")
        if dst not in ("default", "0.0.0.0/0") and WIRE.overlaps(ipaddress.ip_network(dst, strict=False)):
            raise ValueError("La red del cable ya está en uso. Revisa rutas y VPN.")
    addr = str(WIRE[2 if role == "aio" else 1]) + "/30"
    args = ["nmcli", "connection", "add", "type", "ethernet", "ifname", dev, "con-name", name,
            "connection.autoconnect", "no", "ipv4.method", "manual", "ipv4.addresses", addr,
            "ipv4.never-default", "yes", "ipv6.method", "disabled"]
    print(" ".join(args))
    if apply and input("Escribe CABLE para crear y activar el perfil: ").strip() == "CABLE":
        subprocess.run(args, check=True)
        subprocess.run(["nmcli", "connection", "up", "id", name], check=True)


def context(server, key):
    if not getattr(ssl, "HAS_PSK", False):
        raise ValueError("Se necesita Python 3.13 o superior con ssl.HAS_PSK.")
    if len(key) != 16:
        raise ValueError("Se necesitan los 32 dígitos de la sesión.")
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER if server else ssl.PROTOCOL_TLS_CLIENT)
    ctx.minimum_version = ssl.TLSVersion.TLSv1_3
    if server:
        ctx.set_psk_server_callback(lambda identity: key if identity == "niri-dupla-v1" else b"")
    else:
        # Autenticación mediante PSK de un solo uso. No hay certificados en este modo.
        ctx.check_hostname = False
        ctx.set_psk_client_callback(lambda hint: ("niri-dupla-v1", key))
    return ctx


def accept(local, peer, key, port=PORT, cancel=None):
    ctx = context(True, key)
    with socket.create_server((local, port)) as listener:
        end = time.monotonic() + 300
        while time.monotonic() < end:
            if cancel and cancel.is_set():
                raise InterruptedError()
            listener.settimeout(.5)
            try:
                conn, address = listener.accept()
            except TimeoutError:
                continue
            if address[0] != peer:
                conn.close()
                continue
            conn.settimeout(8)
            try:
                return ctx.wrap_socket(conn, server_side=True)
            except OSError:
                conn.close()
                print("Se rechazó una conexión. Comprueba la clave en la laptop.")
    raise TimeoutError("Caducó la invitación.")


def connect(local, peer, key, port=PORT):
    ctx = context(False, key)
    conn = socket.create_connection((peer, port), timeout=8, source_address=(local, 0))
    try:
        return ctx.wrap_socket(conn)
    except BaseException:
        conn.close()
        raise


def monitor():
    conn = http.client.HTTPConnection("127.0.0.1", 8765, timeout=.6)
    try:
        conn.request("GET", "/api/status")
        response = conn.getresponse()
        if response.status != 200:
            return None
        m = json.loads(response.read(4096))
        total, free = m["memory_total_mib"], m["memory_available_mib"]
        if type(total) is int and type(free) is int and 0 <= free <= total and total:
            return round(100 * (total - free) / total)
    except (KeyError, OSError, ValueError, TypeError, http.client.HTTPException):
        pass
    finally:
        conn.close()
    return None


def side_file():
    return Path.home()/".local/state/niri-dupla/borde"


def save_side(side):
    path = side_file()
    path.parent.mkdir(parents=True,exist_ok=True,mode=0o700)
    with tempfile.NamedTemporaryFile(dir=path.parent,delete=False) as f:
        f.write(side.encode())
    os.replace(f.name,path)


def previous_side():
    try:
        side = side_file().read_text().strip()
        if side in SIDES:
            return side
    except (OSError, UnicodeError):
        pass
    return "left"


class Session:
    def __init__(self, role, peer=None, desktop=False):
        self.desktop = desktop
        self.peer = peer
        self.clip = Clipboard(role)
        self.control = Control(role == 'laptop', previous_side())
        self.moving = threading.Lock()
        self.role = role
        self.token = secrets.token_urlsafe(32)
        self.tx, self.rx = queue.Queue(16), queue.Queue(16)
        self.stop = threading.Event()
        self.ram = None
        self.last = time.monotonic()

    def payload(self):
        try:
            item = self.tx.get_nowait()
        except queue.Empty:
            item = None
        return {"event": item, "ram": self.ram if self.role == "aio" else None}

    def incoming(self, packet):
        if not isinstance(packet, dict):
            raise ValueError("Formato de señal inválido.")
        value = packet.get("ram")
        if self.role == "laptop":
            self.ram = value if type(value) is int and 0 <= value <= 100 else None
        if packet.get("event") is not None:
            self.rx.put_nowait(validate(packet["event"]))

    def write_packet(self, sock):
        packet = self.payload()
        self.control.send(packet)
        data = self.clip.outgoing(packet)
        sock.sendall(json.dumps(packet).encode() + b"\n")
        if data:
            sock.sendall(data)

    def read_packet(self, stream):
        line = stream.readline(LIMIT + 1)
        if not line or len(line) > LIMIT or not line.endswith(b"\n"):
            raise ValueError("Fin del enlace.")
        packet = json.loads(line)
        self.incoming(packet)
        self.control.receive(packet)
        self.clip.receive(packet, stream)

    def exchange(self, sock):
        # Un único hilo toca TLS. El control requiere activación local en los dos extremos.
        next_sample = 0
        try:
            with sock.makefile("rb") as stream:
                while not self.stop.is_set():
                    now = time.monotonic()
                    if now - self.last > 120:
                        print("Panel inactivo. Cerrando sesión.")
                        break
                    if self.role == "aio" and now >= next_sample:
                        self.ram = monitor()
                        next_sample = now + 5
                    # Turnos para evitar que dos capturas grandes saturen ambos búferes.
                    if self.role == "aio":
                        self.read_packet(stream)
                        self.write_packet(sock)
                    else:
                        self.write_packet(sock)
                        self.read_packet(stream)
                        if self.control.ready:
                            # Sin cola de 250 ms en el camino del mouse.
                            self.stop.wait(.004 if self.control.busy else .035)
                        else:
                            self.stop.wait(.20)
        except (OSError, ValueError, queue.Full, RecursionError):
            print("Se interrumpió el enlace.")
        finally:
            self.stop.set()
            self.control.stop()
            self.clip.enable(False)


def validate(msg):
    if isinstance(msg, dict):
        if msg.get("type") in ("offer", "answer") and isinstance(msg.get("sdp"), str) and len(msg["sdp"]) < 42000:
            return {"type": msg["type"], "sdp": msg["sdp"]}
        if msg.get("type") == "media" and msg.get("video") in ("off", "screen", "camera") and type(msg.get("mic")) is bool:
            return {"type": "media", "video": msg["video"], "mic": msg["mic"]}
    raise ValueError("Señal desconocida.")


class Panel(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def send(self, body, content="application/json", code=200):
        self.send_response(code)
        self.send_header("Content-Type", content + "; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy", "default-src 'none'; script-src 'self'; style-src 'self'; media-src 'self' blob:; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'")
        self.end_headers()
        self.wfile.write(body)

    def allowed(self):
        return self.headers.get("Host") == f"127.0.0.1:{self.server.server_port}"

    def do_GET(self):
        assets = {"/": ("index.html", "text/html"), "/panel.js": ("panel.js", "text/javascript"),
                  "/panel.css": ("panel.css", "text/css")}
        if not self.allowed() or self.path not in assets:
            return self.send(b"{}", code=404)
        name, mime = assets[self.path]
        self.send((HERE / name).read_bytes(), mime)

    def do_POST(self):
        session = self.server.session
        if (not self.allowed() or self.headers.get("Origin") != "http://" + self.headers["Host"]
                or not secrets.compare_digest(self.headers.get("X-Session", "").encode(), session.token.encode())):
            return self.send(b"{}", code=403)
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 <= size <= LIMIT:
                raise ValueError()
            body = self.rfile.read(size)
            if self.path == "/end":
                session.stop.set()
                session.control.stop()
                session.clip.enable(False)
            elif session.stop.is_set() and self.path != "/poll":
                return self.send(b"{}", code=410)
            elif self.path in ("/position", "/clipboard", "/control"):
                args = json.loads(body)
                if not isinstance(args, dict):
                    raise ValueError()
                if self.path == "/control":
                    if not session.desktop:
                        return self.send(b"{}",code=403)
                    with session.control.lock:
                        if session.stop.is_set():
                            return self.send(b"{}",code=410)
                        session.control.enable(args.get("enabled"),args.get("quick",True))
                        info = session.control.status()
                elif self.path == "/position":
                    if session.role != "laptop" or not session.peer:
                        return self.send(b"{}", code=403)
                    if not session.desktop:
                        with session.moving:
                            try:
                                info = position(session.peer,args.get("side"))
                            except ValueError as e:
                                info = dict(note=str(e))
                        return self.send(json.dumps(info).encode())
                    with session.control.lock:
                        side = args.get("side",session.control.side)
                        if not isinstance(side,str) or side not in SIDES:
                            raise ValueError()
                        if side != session.control.side:
                            session.control.stop("Borde cambiado. Activa el control otra vez.")
                            session.control.side = side
                            try:
                                save_side(side)
                            except OSError:
                                return self.send(json.dumps(dict(side=side,note="Solo en esta sesión")).encode())
                        info = dict(side=side, note="AIO · " + SIDES[side])
                else:
                    with session.clip.lock:
                        if session.stop.is_set():
                            return self.send(b"{}", code=410)
                        session.clip.enable(args.get("enabled"))
                        info = session.clip.status()
                return self.send(json.dumps(info).encode())
            elif self.path == "/signal":
                session.tx.put_nowait(validate(json.loads(body)))
            elif self.path == "/poll":
                session.last = time.monotonic()
                try:
                    item = session.rx.get_nowait()
                except queue.Empty:
                    item = None
                return self.send(json.dumps(dict(role=session.role, event=item, ram=session.ram,
                                                control=session.control.status() if session.desktop else None, clip=session.clip.status(), closed=session.stop.is_set())).encode())
            else:
                return self.send(b"{}", code=404)
        except (ValueError, queue.Full, RecursionError):
            return self.send(b"{}", code=400)
        self.send(b"{}")


def panel(session):
    httpd = ThreadingHTTPServer(("127.0.0.1", 0), Panel)
    httpd.session = session
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    return httpd, f"http://127.0.0.1:{httpd.server_port}/#{session.token}"


def start(role, peer, local, dev):
    if not getattr(ssl, "HAS_PSK", False):
        raise ValueError("Se necesita Python 3.13+ con ssl.HAS_PSK.")
    if role == "aio":
        key = secrets.token_bytes(16)
        firewall(peer, local, dev)
        print(f"En la laptop usa «python dupla.py laptop {local}». Clave privada de 5 minutos:")
        print(" ".join(key[i:i+4].hex() for i in range(0, 16, 4)), flush=True)
        channel = accept(local, peer, key)
    else:
        if not os.isatty(0):
            raise ValueError("Introduce la clave en una terminal local.")
        key = bytes.fromhex(getpass.getpass("Clave de la AIO (entrada oculta): "))
        channel = connect(local, peer, key)
    with channel:
        print("Enlace autenticado.", channel.version(), "· Ctrl+C para cerrar.")
        session = Session(role, peer)
        httpd, url = panel(session)
        try:
            print("Panel privado, no compartas este enlace:", url, flush=True)
            threading.Thread(target=webbrowser.open, args=(url,), daemon=True).start()
            session.exchange(channel)
        finally:
            session.stop.set()
            httpd.shutdown()
            httpd.server_close()
    print("Sesión cerrada.")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("action", choices=("estado", "aio", "laptop", "raton", "cable", "posicion"))
    p.add_argument("other", nargs="?", help="IPv4 del otro equipo o rol para cable")
    p.add_argument("interface", nargs="?", help="interfaz Ethernet para cable")
    p.add_argument("--aplicar", action="store_true", help="crear perfil del cable tras confirmar")
    args = p.parse_args()
    if os.geteuid() == 0:
        p.error("Ejecuta como usuario normal.")
    if args.action == "estado":
        return diagnose()
    if args.action == "cable":
        if args.other not in ("aio", "laptop") or not args.interface:
            p.error("cable aio|laptop INTERFAZ [--aplicar]")
        return ethernet(args.other, args.interface, args.aplicar)
    if args.action == "posicion":
        sides = {v: k for k, v in SIDES.items()}
        if not args.other or args.interface not in sides or args.aplicar:
            p.error("posicion IP_AIO izquierda|derecha|arriba|abajo")
        return print(position(args.other, sides[args.interface])["note"])
    if args.action == "raton" and args.interface not in (None, "left", "right", "top", "bottom"):
        p.error("raton IP [left|right|top|bottom]")
    if not args.other or (args.interface and args.action != "raton") or args.aplicar:
        p.error("Indica solo la dirección IPv4 del otro equipo.")
    peer = private(args.other)
    local, dev = route(peer)
    print(f"Ruta directa por {dev} · {local} ↔ {peer}")
    if args.action == "raton":
        if not shutil.which("lan-mouse"):
            raise ValueError("Falta lan-mouse. Revisa la guía.")
        if args.interface:
            print(f"Perfil de envío hacia {peer} por el borde {args.interface}.")
            if input("¿Crear el perfil local y activarlo al abrir Lan Mouse? [s/N] ").strip().lower() == "s":
                mouse_profile(peer, args.interface)
        else:
            firewall(peer, local, dev, mouse=True)
        if args.interface:
            print("En la laptop, activa la conexión de la AIO y comprueba la huella local.")
        else:
            print("En la AIO, autoriza únicamente la huella que ves en la laptop.")
        subprocess.run(["lan-mouse"], check=True)
    else:
        start(args.action, peer, local, dev)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("\nCancelado.")
    except (ValueError, OSError, EOFError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        raise SystemExit(f"No se pudo completar la operación. {error}")
