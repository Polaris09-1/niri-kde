from pathlib import Path
import array
import socket
import sys
import time
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import control as c
import wayseat as w
import escritorio as app


class Inputs(unittest.TestCase):
    def setUp(self):
        self.seat = Mock()
        self.receiver = c.Receiver(self.seat,(1920,1080))

    def test_edges_and_release(self):
        r = self.receiver
        for edge,dx,dy in [("left",2000,0),("right",-2000,0),("top",0,2000),("bottom",0,-2000)]:
            r.event(["enter",edge,32768])
            r.event(["k",42,1])
            r.event(["b",272,1])
            self.assertIsNone(r.event(["m",dx,dy]))
            r.event(["b",272,0])
            self.assertEqual(r.event(["m",dx,dy]),"return")
            self.assertFalse(r.keys or r.buttons or r.side)
            self.seat.key.assert_called_with(42,False)

    def test_shortcuts(self):
        r=self.receiver
        r.event(["k",20,1])
        self.seat.key.assert_not_called()
        r.event(["enter","left",100])
        with patch.object(c,"action") as act:
            for key in c.QUICK:
                r.last_action=0
                for code,press in [(125,1),(key,1),(key,0),(125,0)]:
                    r.event(["k",code,press])
                act.assert_called_with(key)
            self.assertEqual(act.call_count,4)
            self.assertEqual(self.seat.key.call_count,8)
            r.quick=False
            r.event(["k",125,1])
            r.event(["k",20,1])
            self.seat.key.assert_called_with(20,1)
            self.seat.modifiers.assert_called_with(64)
            r.event(["exit"])
            self.seat.modifiers.assert_called_with(0)

    def test_bad_types(self):
        r=self.receiver
        r.event(["enter","right",90])
        for e in ([],["k",True,0],["b",22,1],["w",3,1],["k",20,3],["command",0,0],["k",88,1]):
            with self.assertRaises(ValueError):
                r.event(e)
        self.seat.key.assert_not_called()

    def test_no_consent(self):
        controller=c.Control(False)
        controller.receive({"input":["a"*32,None,[["enter","top",0]]]})
        self.assertIsNone(controller.worker)
        controller.enable(True)
        controller.receive({"input":["a"*32,"f"*32,[["enter","top",0]]]})
        self.assertIsNone(controller.worker)
        controller.stop()
        self.assertTrue(controller.rx.empty())

    def test_emergency(self):
        edge=w.Edge.__new__(w.Edge)
        edge.capture=edge.active=True
        edge.emit=Mock()
        edge.send=Mock()
        edge.paint=Mock()
        edge.lock,edge.inhibitor,edge.layer=7,8,9
        edge.handlers={}
        edge.keyboard_event(3,w.pack(0,0,88,1))
        edge.emit.assert_called_once_with(["exit"])
        self.assertFalse(edge.capture)

    def test_stop_during_input(self):
        b=c.Control(False)
        fake=Mock()
        fake.poll.side_effect=lambda dt:time.sleep(.002)
        with patch.object(c,"unlocked",return_value=True), patch.object(c,"screen",return_value=(800,600)), \
             patch.object(c,"VirtualSeat",return_value=fake):
            b.enable(True)
            peer="2"*32
            b.receive({"input":[peer,b.local,[["enter","top",1],["k",29,1],["b",272,1]]]})
            for _ in range(100):
                if fake.button.called:
                    break
                time.sleep(.005)
            fake.button.assert_called_with(272,1)
            b.receive({"input":[None,None,[]]})
            b.worker.join(2)
            fake.button.assert_called_with(272,False)
            fake.key.assert_called_with(29,False)
            fake.close.assert_called_once()

    def test_fragments_and_fds(self):
        a,b=socket.socketpair()
        with a,b,w.memory(b"test") as fd:
            obj=w.Wayland.__new__(w.Wayland)
            obj.sock=a
            obj.fds=w.deque()
            obj.buffer=bytearray()
            obj.handlers={6:obj.keyboard_event}
            data=w.pack(6,16<<16,1,4)
            b.sendall(data[:3])
            obj.receive()
            b.sendmsg([data[3:]],[(socket.SOL_SOCKET,socket.SCM_RIGHTS,array.array("i",[fd]))])
            obj.receive()
            self.assertEqual(obj.keymap,b"test")
            self.assertFalse(obj.fds)

    def test_live_socket(self):
        # Enlace real por loopback. No consulta ni toca las interfaces físicas.
        if not getattr(app.ssl,"HAS_PSK",False):
            self.skipTest("TLS-PSK")
        with patch.object(app,"addresses",return_value=["127.0.0.1","127.0.0.2"]), \
             patch.object(app.d,"route",side_effect=lambda ip:("127.0.0.2" if ip=="127.0.0.1" else "127.0.0.1","lo")), \
             patch.object(app.d,"monitor",return_value=None),patch.object(app.d,"private",side_effect=str):
            a,b=app.Hub(),app.Hub()
            try:
                a.begin(dict(role="aio",peer="127.0.0.2"))
                for _ in range(100):
                    if a.pin:
                        break
                    time.sleep(.01)
                time.sleep(.08)
                b.begin(dict(role="laptop",peer="127.0.0.1",pin=a.pin))
                for _ in range(150):
                    if a.session and b.session and a.session.control.heard:
                        break
                    time.sleep(.02)
                self.assertEqual((a.stage,b.stage),("connected","connected"))
                self.assertEqual(a.pin,"")
                self.assertFalse(a.session.control.local or b.session.control.local)
                self.assertFalse(a.session.clip.local or b.session.clip.local)
                self.assertGreater(a.session.control.heard,0)
            finally:
                b.close()
                a.close()
