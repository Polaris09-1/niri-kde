import json
import sys
import threading
import unittest
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import Request, urlopen
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))
from aio import create_server, metrics


class NodeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = create_server(0)
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()
        cls.url = f"http://127.0.0.1:{cls.server.server_port}"

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.thread.join()
        cls.server.server_close()

    def test_loopback_only(self):
        self.assertEqual(self.server.server_address[0], "127.0.0.1")

    def test_health(self):
        with urlopen(self.url + "/health") as r:
            self.assertEqual(json.load(r)["status"], "ok")

    def test_status(self):
        with urlopen(self.url + "/api/status") as r:
            m = json.load(r)
        self.assertGreater(m["memory_total_mib"], 0)
        self.assertNotIn("node", m)
        self.assertTrue(0 <= m["memory_used_percent"] <= 100)
        self.assertFalse(m["gpu_tasks_allowed"])
        self.assertFalse(m["camera_streaming"])
        self.assertFalse(m["microphone_streaming"])

    def test_invalid_host(self):
        with self.assertRaises(HTTPError) as error:
            urlopen(Request(self.url + "/api/status", headers={"Host": "example.invalid"}))
        self.assertEqual(error.exception.code, 403)

    def test_dashboard(self):
        with urlopen(self.url) as r:
            self.assertIn(b"Monitor AIO", r.read())
            self.assertEqual(r.headers["Cache-Control"], "no-store")

    def test_unknown_route(self):
        with self.assertRaises(HTTPError) as e:
            urlopen(self.url + "/unknown")
        self.assertEqual(e.exception.code, 404)

    def test_no_control_endpoint(self):
        with self.assertRaises(HTTPError) as e:
            urlopen(Request(self.url + "/api/status", data=b"{}", method="POST"))
        self.assertEqual(e.exception.code, 501)


if __name__ == "__main__":
    unittest.main()
