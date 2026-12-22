"""Un compositor de prueba con dos sockets Unix y descriptores de memoria reales."""
import array
import os
from pathlib import Path
import socket
import sys
import threading
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import wayseat as w


class Compositor:
    interfaces = ("wl_seat","wl_shm","zwp_pointer_constraints_v1",
        "zwp_keyboard_shortcuts_inhibit_manager_v1","zwp_relative_pointer_manager_v1",
        "wl_compositor","zwlr_layer_shell_v1","zwp_virtual_keyboard_manager_v1",
        "zwlr_virtual_pointer_manager_v1")

    def __init__(self):
        self.client,self.server = socket.socketpair()
        self.objects = {1:"display"}
        self.events = []
        self.ids = {}
        self.fail = None
        self.fds = []
        self.worker = threading.Thread(target=self.serve,daemon=True)
        self.worker.start()

    def send(self, obj, op, *args, fd=None):
        data = w.pack(*args)
        hdr = w.pack(obj,(8+len(data))<<16|op)
        if fd is None:
            self.server.sendall(hdr+data)
        else:
            self.server.sendmsg([hdr,data],[(socket.SOL_SOCKET,socket.SCM_RIGHTS,array.array("i",[fd]))])

    def serve(self):
        buf = bytearray()
        try:
            while True:
                data,extra,_,_=self.server.recvmsg(65536,socket.CMSG_SPACE(64))
                if not data:
                    return
                for level,kind,body in extra:
                    fds = array.array("i")
                    fds.frombytes(body)
                    self.fds.extend(fds)
                buf.extend(data)
                while len(buf)>=8:
                    obj,t = w.HEADER.unpack_from(buf)
                    n=t>>16
                    if len(buf)<n:
                        break
                    args=w.words(buf[8:n])
                    del buf[:n]
                    self.handle(self.objects[obj],t&65535,args)
        except BaseException as exc:
            self.fail=exc
        finally:
            self.server.close()
            for fd in self.fds:
                os.close(fd)

    def register(self,obj,kind):
        self.objects[obj]=kind
        self.ids[kind]=obj

    def handle(self,kind,op,args):
        self.events.append((kind,op,args))
        if kind=="display" and op==1:
            self.register(args[0],"registry")
            for i,name in enumerate(self.interfaces):
                self.send(args[0],0,i+1,name,5)
        elif kind=="display":
            self.send(args[0],0,100)
            self.send(1,1,args[0])
        elif kind=="registry":
            self.register(args[-1],self.interfaces[args[0]-1])
        elif kind=="wl_seat":
            self.register(args[0],"keyboard" if op==1 else "pointer")
            if op==1:
                with w.memory(b"dummy\0") as fd:
                    self.send(args[0],0,1,6,fd=fd)
        elif kind=="wl_compositor":
            self.register(args[0],"surface")
        elif kind=="zwlr_layer_shell_v1":
            self.register(args[0],"layer")
            self.send(args[0],0,99,2,960)
        elif kind=="wl_shm":
            self.register(args[0],"pool")
            os.close(self.fds.pop(0))
        elif kind=="pool" and op==0:
            self.register(args[0],"buffer")
        elif kind=="zwp_relative_pointer_manager_v1":
            self.register(args[0],"relative")
        elif kind=="zwp_pointer_constraints_v1":
            self.register(args[0],"lock")
            self.send(args[0],0)
        elif kind=="zwp_keyboard_shortcuts_inhibit_manager_v1":
            self.register(args[0],"inhibitor")
            self.send(args[0],0)
        elif kind=="layer" and op==4 and args[0]:
            self.send(self.ids["keyboard"],1,22,self.ids["surface"],0)
        elif kind=="zwp_virtual_keyboard_manager_v1":
            self.register(args[1],"virtual")
        elif kind=="virtual" and op==0:
            fd=self.fds.pop(0)
            self.map=os.pread(fd,6,0)
            os.close(fd)
        elif kind=="zwlr_virtual_pointer_manager_v1":
            self.register(args[1],"virtual-pointer")


class Protocol(unittest.TestCase):
    def setUp(self):
        self.c=Compositor()
        self.addCleanup(self.finish)
        fake = self.c.client
        class Connected:
            def connect(self,path):
                pass
            def __getattr__(self,key):
                return getattr(fake,key)
        self.enterContext(patch.dict(os.environ,WAYLAND_DISPLAY="wayland-test",XDG_RUNTIME_DIR="/tmp"))
        self.enterContext(patch.object(socket,"socket",return_value=Connected()))

    def finish(self):
        self.c.client.close()
        self.c.worker.join(2)
        if self.c.fail:
            raise self.c.fail

    def test_enter_leave(self):
        c,output=self.c,[]
        edge=w.Edge("left",output.append)
        edge.last_exit=0
        edge.sync()
        c.send(c.ids["pointer"],0,1,c.ids["surface"],0,480*256)
        edge.sync()
        edge.sync()
        self.assertTrue(edge.active)
        c.send(c.ids["relative"],0,1,2,-512,256,-512,256)
        c.send(c.ids["keyboard"],3,1,2,125,1)
        c.send(c.ids["keyboard"],3,1,2,88,1)
        edge.sync()
        edge.sync()
        self.assertEqual(output,[["enter","left",32768],["m",-512,256],["k",125,1],["exit"]])
        self.assertFalse(edge.active)

    def test_virtual(self):
        seat=w.VirtualSeat()
        seat.key(125,True)
        seat.modifiers(64)
        seat.key(125,False)
        seat.modifiers(0)
        seat.move(490,420,900,900)
        seat.sync()
        self.assertEqual(self.c.map,b"dummy\0")
        self.assertIn(("virtual",2,(64,0,0,0)),self.c.events)
        self.assertIn(("virtual-pointer",4,()),self.c.events)
