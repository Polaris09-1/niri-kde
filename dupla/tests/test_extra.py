import io
import os
from pathlib import Path
import secrets
import socket
import ssl
import sys
import tempfile
import threading
import time
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import dupla as d
import actualizar_pantalla as power
import clipboard_sync as sync
from clipboard_watch import selection, PNG, JPEG, TEXT, LIMITS


class Edges(unittest.TestCase):
    def test_hot_change(self):
        with tempfile.TemporaryDirectory() as tmp, patch.dict(os.environ, XDG_CONFIG_HOME=tmp):
            target = Path(tmp) / "lan-mouse/config.toml"
            d.mouse_profile("10.1.2.3", "left")
            def listing(side):
                return f"id 8: unknown:4242 ({side}) active: true, ips: {{10.1.2.3}}\n"
            with patch("subprocess.check_output", side_effect=[listing("left"), "", listing("top")]) as cli:
                self.assertEqual(d.position("10.1.2.3", "top")["side"], "top")
                self.assertEqual(cli.call_args_list[1].args[0], ["lan-mouse","cli","set-position","8","top"])
            self.assertIn('position = "top"', target.read_text())
            target.write_text("# custom")
            with patch("subprocess.check_output", return_value=listing("top")):
                self.assertIn("sesión", d.position("10.1.2.3", "top")["note"])
            self.assertEqual(target.read_text(), "# custom")
            extra = "id 9: x:4242 (right) active: true, ips: [10.1.2.30]\n"
            for lines in [extra, listing("left")*2, listing("left")+extra]:
                with patch("subprocess.check_output", return_value=lines) as cli, self.assertRaises(ValueError):
                    d.position("10.1.2.3", "right")
                self.assertEqual(cli.call_count, 1)

    def test_power_conflict(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            for name in power.PREVIOUS:
                path = home / ".config/quickshell" / name
                path.parent.mkdir(parents=True)
                path.write_bytes((power.SOURCE / name).read_bytes())
            power.update(home)
            path.write_text("local")
            with self.assertRaises(ValueError):
                power.update(home)
            self.assertEqual(path.read_text(), "local")


class Clips(unittest.TestCase):
    def test_limits_and_filters(self):
        for state, types in [("sensitive", [TEXT]), ("nil", []), ("data", [TEXT,"text/uri-list"]),
                             ("data", [TEXT, "x-kde-passwordManagerHint"])]:
            with self.subTest(state=state):
                self.assertEqual(selection(state, TEXT, types, None), ("", b""))
        self.assertFalse(sync.valid(TEXT, b"\x00"))
        self.assertFalse(sync.valid(TEXT, b"\xff"))
        self.assertFalse(sync.valid(PNG, b"text"))
        self.assertFalse(sync.valid(JPEG, b"data"))
        for n in [-2, True, 0, LIMITS[PNG]+1, "23"]:
            with self.assertRaises(ValueError):
                sync.read_frame(None, dict(kind=PNG, length=n, tick=1, to="a"*32))

    def test_stale_and_conflict(self):
        nodes = [sync.Clipboard(r) for r in ("aio","laptop")]
        a,b = nodes
        for c in nodes:
            c.local = c.ack = secrets.token_hex(16)
        a.peer,b.peer = b.local,a.local
        packets = []
        for c in nodes:
            c.ready = True
            c.copied(TEXT, c.role.encode())
            packet = {}
            packets.append((packet,io.BytesIO(c.outgoing(packet))))
        with patch.object(sync,"copy") as write:
            b.receive(*packets[0])
            self.assertFalse(write.called)
            a.receive(*packets[1])
            write.assert_called_once_with(TEXT, b"laptop")
            a.copied(TEXT,b"laptop")
            self.assertIsNone(a.pending)
            b.copied(TEXT,b"new")
            header = {}
            data = b.outgoing(header)
            a.enable(False)
            a.receive(header, io.BytesIO(data))
            self.assertEqual(write.call_count, 1)

    @unittest.skipUnless(getattr(ssl,"HAS_PSK",False) and sync.Image, "Python TLS-PSK y Pillow")
    def test_two_way_tls(self):
        a, b = d.Session("aio"), d.Session("laptop")
        key = secrets.token_bytes(16)
        one, two = socket.socketpair()
        for sock in [one,two]:
            sock.settimeout(4)
        def serve():
            with d.context(True,key).wrap_socket(one,server_side=True) as tls:
                a.exchange(tls)
        def wait(condition):
            for _ in range(200):
                if condition():
                    return
                time.sleep(.025)
            self.fail("Tiempo de prueba agotado")
        # La primera oferta representa algo copiado antes del consentimiento.
        def watcher(clip):
            if not clip.local or not clip.peer:
                return
            clip.worker = proc = sync.subprocess.Popen([
                sys.executable,"-c","import sys,time;print('text/plain;charset=utf-8 3\\nold', end='',flush=True);time.sleep(15)"
            ],stdout=sync.subprocess.PIPE, start_new_session=True)
            threading.Thread(target=clip.watch,args=(proc,),daemon=True).start()
        with patch.object(sync.Clipboard,"start",watcher), patch.object(sync,"copy") as write, \
                patch("shutil.which",return_value="test"), patch.object(d,"monitor",return_value=None):
            server = threading.Thread(target=serve, daemon=True)
            server.start()
            with d.context(False,key).wrap_socket(two) as sock:
                client = threading.Thread(target=b.exchange,args=(sock,),daemon=True)
                client.start()
                a.clip.enable(True)
                wait(lambda:b.clip.peer)
                self.assertIsNone(a.clip.worker)
                b.clip.enable(True)
                wait(lambda:all(x.clip.status()["active"] for x in (a,b)))
                self.assertFalse(write.called)
                msg = "¡Árbol!\nsegunda línea\n".encode()
                with a.clip.lock:
                    a.clip.copied(TEXT,msg)
                wait(lambda:write.called)
                write.assert_called_once_with(TEXT,msg)
                f = io.BytesIO()
                sync.Image.frombytes("RGB",(600,500),os.urandom(900000)).save(f,format="PNG")
                image = f.getvalue()
                self.assertGreater(len(image),d.LIMIT)
                with b.clip.lock:
                    b.clip.copied(PNG,image)
                wait(lambda:write.call_count==2)
                self.assertEqual(write.call_args.args,(PNG,image))
                b.clip.enable(False)
                wait(lambda:a.clip.worker is None)
                self.assertFalse(a.clip.status()["active"])
                b.stop.set()
                client.join(3)
            server.join(3)
            self.assertFalse(server.is_alive() or client.is_alive())
