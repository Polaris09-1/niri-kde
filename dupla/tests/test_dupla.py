import http.client
import json
from pathlib import Path
import secrets
import socket
import ssl
import sys
import threading
import time
import unittest
import tempfile
import tomllib
from unittest.mock import patch
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import dupla as d


class Network(unittest.TestCase):
    def test_private_only(self):
        for addr in ("127.0.0.1", "0.0.0.0", "224.0.0.1", "::1", "example.invalid", "10.1.1.8/24"):
            with self.assertRaises(ValueError):
                d.private(addr)

    def test_route(self):
        get = [{"dev": "wl0", "prefsrc": "10.8.0.2"}]
        dev = [{"ifname": "wl0", "link_type": "ether", "addr_info": [{"local": "10.8.0.2", "prefixlen": 24}]}]
        with patch.object(d, "interfaces", return_value=dev):
            with patch.object(d, "run", return_value=json.dumps(get)):
                self.assertEqual(d.route("10.8.0.3"), ("10.8.0.2", "wl0"))
                for ip in ("10.8.0.2", "10.8.0.255", "10.0.0.4"):
                    with self.assertRaises(ValueError):
                        d.route(ip)
            get[0]["gateway"] = "10.8.0.1"
            with patch.object(d, "run", return_value=json.dumps(get)), self.assertRaises(ValueError):
                d.route("10.8.0.3")

    def test_rule(self):
        rule = d.rule("10.8.0.2", "10.8.0.3", 4242, "udp")
        self.assertIn('source address="10.8.0.2/32"', rule)
        self.assertIn('destination address="10.8.0.3/32"', rule)

    def test_wire_plan(self):
        with patch.object(d, "run", side_effect=["ethernet", "", "", "[]"]), patch.object(
                Path, "exists", return_value=True), patch("subprocess.run") as run, patch("builtins.print") as log:
            d.ethernet("laptop", "eth0")
            self.assertIn("ipv4.never-default yes", log.call_args.args[0])
            run.assert_not_called()

    def test_wire_collision(self):
        with patch.object(d, "run", side_effect=["ethernet", "", "", '[{"dst":"10.0.0.0/8"}]']), patch.object(
                Path, "exists", return_value=True), self.assertRaises(ValueError):
            d.ethernet("aio", "eth0", True)

    def test_wire_active(self):
        with patch.object(d, "run", side_effect=["ethernet", "", "office"]), patch.object(
                Path, "exists", return_value=True), self.assertRaises(ValueError):
            d.ethernet("aio", "eth0", True)

    def test_reject_unrecognized_event(self):
        for x in (None, {}, {"type":"command"}, {"type":"offer", "sdp":"x"*50000}):
            with self.assertRaises(ValueError):
                d.validate(x)

    def test_mouse(self):
        with tempfile.TemporaryDirectory() as folder, patch.dict("os.environ", XDG_CONFIG_HOME=folder), patch("builtins.print"):
            conf = Path(folder)/"lan-mouse/config.toml"
            self.assertTrue(d.mouse_profile("10.8.0.2","left"))
            self.assertEqual(conf.stat().st_mode & 0o777, 0o600)
            before = conf.read_text()
            profile = tomllib.loads(before)
            self.assertNotIn("authorized_fingerprints",profile)
            self.assertEqual(profile["clients"][0]["position"],"left")
            self.assertFalse(d.mouse_profile("10.8.0.3","right"))
            self.assertEqual(conf.read_text(),before)

    def test_minimal_metrics(self):
        with patch("http.client.HTTPConnection") as conn:
            resp = conn.return_value.getresponse.return_value
            resp.status = 200
            resp.read.return_value = b'{"memory_total_mib":8000,"memory_available_mib":5360,"node":"private"}'
            self.assertEqual(d.monitor(), 33)


@unittest.skipUnless(getattr(ssl, "HAS_PSK", False), "requiere TLS-PSK")
class Bridge(unittest.TestCase):
    def test_wrong_key(self):
        a,b = socket.socketpair()
        def reject():
            try:
                with d.context(True, secrets.token_bytes(16)).wrap_socket(a, server_side=True):
                    self.opened = True
            except OSError:
                pass
        worker = threading.Thread(target=reject)
        worker.start()
        with self.assertRaises(OSError):
            d.context(False, secrets.token_bytes(16)).wrap_socket(b)
        worker.join(3)
        self.assertFalse(getattr(self,"opened",False))
        self.assertFalse(worker.is_alive())

    def test_two_nodes(self):
        aio,client = d.Session("aio"),d.Session("laptop")
        key = secrets.token_bytes(16)
        with socket.socket() as reserve:
            reserve.bind(("127.0.0.1",0))
            port = reserve.getsockname()[1]
        def serve():
            with d.accept("127.0.0.1","127.0.0.2",key,port) as tls:
                aio.exchange(tls)
        worker = threading.Thread(target=serve,daemon=True)
        worker.start()
        for _ in range(100):
            try:
                sock = d.connect("127.0.0.2","127.0.0.1",key,port)
                break
            except ConnectionRefusedError:
                time.sleep(.01)
        else:
            self.fail("No se creó el enlace")
        with sock:
            self.assertEqual(sock.version(),"TLSv1.3")
            self.assertIsNone(sock.getpeercert(binary_form=True))
            other = threading.Thread(target=client.exchange,args=(sock,),daemon=True)
            other.start()
            first = dict(type="offer",sdp="prueba")
            second = dict(type="media",video="screen",mic=False)
            client.tx.put(first)
            self.assertEqual(aio.rx.get(timeout=4),first)
            aio.tx.put(second)
            self.assertEqual(client.rx.get(timeout=4),second)
            client.stop.set()
            other.join(3)
        self.assertTrue(aio.stop.wait(3))


class Browser(unittest.TestCase):
    def setUp(self):
        self.session = d.Session("aio")
        self.server, self.url = d.panel(self.session)
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        self.origin=self.url.partition("/#")[0]

    def request(self,origin,token):
        conn=http.client.HTTPConnection("127.0.0.1",self.server.server_port,timeout=3)
        try:
            conn.request("POST","/poll","{}",{"Origin":origin,"X-Session":token})
            resp=conn.getresponse()
            return resp.status,json.loads(resp.read())
        finally:
            conn.close()

    def test_local_access(self):
        self.assertEqual(self.request(self.origin,self.session.token)[0],200)
        self.assertEqual(self.request(self.origin,"")[0],403)
        self.assertEqual(self.request("https://example.invalid",self.session.token)[0],403)
        self.assertEqual(self.server.server_address[0],"127.0.0.1")

