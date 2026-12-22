"""Cliente Wayland mínimo para dos sesiones Niri. Sin evdev, uinput ni root.

Solo observa su propia superficie con foco. Los opcodes son los del XML
de cada protocolo, ordenados desde cero. El receptor usa su propio mapa.
"""
import array
import os
import select
import socket
import struct
import time
from collections import deque
from contextlib import contextmanager

U = struct.Struct("=I")
HEADER = struct.Struct("=II")


def pack(*args):
    body = bytearray()
    for value in args:
        if isinstance(value, str):
            data = value.encode() + b"\0"
            body += U.pack(len(data)) + data + bytes(-len(data) % 4)
        else:
            body += U.pack(value & 0xffffffff)
    return bytes(body)


def words(body):
    return struct.unpack(f"={len(body)//4}i", body)


@contextmanager
def memory(data):
    fd = os.memfd_create("dupla")
    try:
        with os.fdopen(os.dup(fd), "wb") as file:
            file.write(data)
        os.lseek(fd, 0, 0)
        yield fd
    finally:
        os.close(fd)


class Wayland:
    def __init__(self):
        display = os.getenv("WAYLAND_DISPLAY")
        if not display:
            raise ValueError("Abre Dupla desde la sesión gráfica de Niri.")
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.settimeout(1)
        self.fds = deque()
        self.buffer = bytearray()
        self.globals = {}
        self.next_id = 2
        self.handlers = {}
        try:
            self.sock.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], display))
            self.registry = self.new(self.register)
            self.send(1, 1, self.registry)
            self.sync()
            self.seat = self.bind("wl_seat", 5)
            self.keyboard = self.new(self.keyboard_event)
            self.send(self.seat, 1, self.keyboard)
            self.keymap = None
            self.sync()
        except BaseException:
            self.close()
            raise

    def close(self):
        self.sock.close()
        while self.fds:
            os.close(self.fds.popleft())

    def new(self, handler=None):
        obj = self.next_id
        self.next_id += 1
        if handler:
            self.handlers[obj] = handler
        return obj

    def send(self, obj, opcode, *values, fd=None):
        body = pack(*values)
        msg = HEADER.pack(obj, (len(body)+8) << 16 | opcode) + body
        if fd is None:
            self.sock.sendall(msg)
        else:
            count = self.sock.sendmsg([msg], [(socket.SOL_SOCKET, socket.SCM_RIGHTS, array.array("i",[fd]))])
            if count != len(msg):
                self.sock.sendall(msg[count:])

    def register(self, op, body):
        if op == 0:
            name, length = HEADER.unpack_from(body)
            interface = body[8:7+length].decode()
            self.globals.setdefault(interface, (name, U.unpack_from(body, len(body)-4)[0]))

    def bind(self, name, version=1):
        if name not in self.globals or self.globals[name][1] < version:
            raise ValueError(f"Niri no anuncia {name} v{version}.")
        obj = self.new()
        self.send(self.registry, 0, self.globals[name][0], name, version, obj)
        return obj

    def receive(self):
        data, aux, flags, _ = self.sock.recvmsg(65536, socket.CMSG_SPACE(128), socket.MSG_CMSG_CLOEXEC)
        for level, kind, payload in aux:
            if level == socket.SOL_SOCKET and kind == socket.SCM_RIGHTS:
                fds = array.array("i")
                fds.frombytes(payload)
                self.fds.extend(fds)
        if not data or flags & socket.MSG_CTRUNC:
            raise OSError("Se cerró la sesión Wayland.")
        self.buffer.extend(data)
        while len(self.buffer) >= 8:
            obj, tag = HEADER.unpack_from(self.buffer)
            size, op = tag >> 16, tag & 65535
            if size < 8 or size % 4:
                raise ValueError("Mensaje Wayland inválido.")
            if len(self.buffer) < size:
                break
            body = bytes(self.buffer[8:size])
            del self.buffer[:size]
            if obj == 1 and op == 0:
                raise ValueError("Niri rechazó una operación de entrada.")
            if obj == 1 and op == 1:
                self.handlers.pop(U.unpack(body)[0], None)
            if obj in self.handlers:
                self.handlers[obj](op, body)

    def sync(self):
        done = []
        self.send(1, 0, self.new(lambda *_: done.append(True)))
        deadline = time.monotonic()+2
        while not done:
            if time.monotonic() >= deadline:
                raise TimeoutError()
            self.receive()

    def keyboard_event(self, op, body):
        if op == 0:
            fmt, size = words(body)
            fd = self.fds.popleft()
            try:
                if fmt == 1 and 0 < size < 4194304:
                    self.keymap = os.pread(fd, size, 0)
            finally:
                os.close(fd)

    def poll(self, timeout):
        if select.select([self.sock], [], [], timeout)[0]:
            self.receive()


ANCHOR = {"left":7, "right":11, "top":13, "bottom":14}


class Edge(Wayland):
    """Borde de dos píxeles. F12 libera la captura en el propio emisor."""
    def __init__(self, side, emit):
        self.side, self.emit = side, emit
        self.active = self.focus = self.locked = self.inhibited = False
        self.capture = False
        self.axis = 1 if side in ("left","right") else 0
        self.sizes = (1,1)
        self.last_exit = time.monotonic()
        self.started = 0
        super().__init__()
        try:
            self.shm = self.bind("wl_shm")
            self.constraints = self.bind("zwp_pointer_constraints_v1")
            self.shortcuts = self.bind("zwp_keyboard_shortcuts_inhibit_manager_v1")
            self.pointer = self.new(self.pointer_event)
            self.send(self.seat, 0, self.pointer)
            self.relative = self.new(self.motion)
            self.send(self.bind("zwp_relative_pointer_manager_v1"),1,self.relative,self.pointer)
            self.surface = self.new()
            self.send(self.bind("wl_compositor", 4),0,self.surface)
            self.layer = self.new(self.configure)
            self.send(self.bind("zwlr_layer_shell_v1"),0,self.layer,self.surface,0,3,"dupla-edge")
            self.send(self.layer,0,2 if self.axis else 0,0 if self.axis else 2)
            self.send(self.layer,1,ANCHOR[side])
            self.send(self.layer,2,-1)
            self.send(self.surface,6)
            self.sync()
        except BaseException:
            self.close()
            raise

    def paint(self):
        width, height = self.sizes
        color = 0xffff629a if self.capture else 0xffbcaaff
        with memory(U.pack(color)*width*height) as fd:
            pool, buf = self.new(), self.new()
            self.send(self.shm,0,pool,width*height*4,fd=fd)
            self.send(pool,0,buf,0,width,height,width*4,0)
            self.send(pool,1)
            self.send(self.surface,1,buf,0,0)
            self.send(self.surface,2,0,0,width,height)
            self.send(self.surface,6)
            self.send(buf,0)

    def configure(self, op, body):
        if op == 1:
            raise ValueError("Se retiró la pantalla.")
        serial, w, h = words(body)
        if not 0 < w*h <= 262144:
            raise ValueError("Tamaño de borde inválido.")
        self.sizes = (w,h)
        self.send(self.layer,6,serial)
        self.paint()

    def pointer_event(self, op, body):
        if op == 0 and not self.capture and time.monotonic()-self.last_exit > .25:
            serial, surface, x, y = words(body)
            if surface != self.surface:
                return
            self.fraction = int(max(0,min(65535,(x,y)[self.axis]*256/self.sizes[self.axis])))
            self.started = time.monotonic()
            self.capture = True
            self.lock = self.new(self.on_lock)
            self.inhibitor = self.new(self.on_inhibit)
            self.send(self.pointer,0,serial,0,0,0)
            self.send(self.constraints,1,self.lock,self.surface,self.pointer,0,1)
            self.send(self.shortcuts,1,self.inhibitor,self.surface,self.seat)
            self.send(self.layer,4,1)
            self.paint()
        elif op == 1 and self.capture:
            self.release()
        elif self.active and op == 3:
            _, _, button, state = words(body)
            if 272 <= button <= 279:
                self.emit(["b",button,state])
        elif self.active and op == 4:
            _, axis, value = words(body)
            self.emit(["w",axis,value])

    def motion(self, op, body):
        if self.active:
            _, _, x, y, _, _ = words(body)
            self.emit(["m",x,y])

    def on_lock(self, op, body):
        if op:
            self.release()
        else:
            self.locked = True
            self.check()

    def on_inhibit(self, op, body):
        if op:
            self.release()
        else:
            self.inhibited = True
            self.check()

    def check(self):
        if self.capture and self.focus and self.locked and self.inhibited and not self.active:
            self.active = True
            self.emit(["enter", self.side, self.fraction])

    def keyboard_event(self, op, body):
        if op == 0:
            return super().keyboard_event(op, body)
        if not self.capture:
            return
        if op == 1:
            self.focus = True
            self.check()
        elif op == 2:
            self.release()
        elif op == 3:
            _, _, code, state = words(body)
            if code == 88 and state:
                self.release()
            elif self.active and 1 <= code <= 255 and code != 88:
                self.emit(["k",code,state])

    def release(self):
        if not self.capture:
            return
        if self.active:
            self.emit(["exit"])
        self.active = self.focus = self.locked = self.inhibited = self.capture = False
        for obj in (self.lock,self.inhibitor):
            self.handlers.pop(obj,None)
            self.send(obj,0)
        self.send(self.layer,4,0)
        self.paint()
        self.last_exit = time.monotonic()


class VirtualSeat(Wayland):
    def __init__(self):
        super().__init__()
        try:
            if not self.keymap:
                raise ValueError("Niri no entregó el mapa de teclado local.")
            self.kbd, self.mouse = self.new(), self.new()
            self.send(self.bind("zwp_virtual_keyboard_manager_v1"),0,self.seat,self.kbd)
            with memory(self.keymap) as fd:
                self.send(self.kbd,0,1,len(self.keymap),fd=fd)
            self.send(self.bind("zwlr_virtual_pointer_manager_v1"),0,self.seat,self.mouse)
            self.sync()
        except BaseException:
            self.close()
            raise

    @staticmethod
    def stamp():
        return int(time.monotonic()*1000) & 0xffffffff

    def key(self, code, down):
        self.send(self.kbd,1,self.stamp(),code,int(down))

    def move(self, x, y, w, h):
        self.send(self.mouse,1,self.stamp(),x,y,w,h)
        self.send(self.mouse,4)

    def button(self, code, down):
        self.send(self.mouse,2,self.stamp(),code,int(down))
        self.send(self.mouse,4)

    def scroll(self, axis, value):
        self.send(self.mouse,3,self.stamp(),axis,value)
        self.send(self.mouse,4)

    def modifiers(self, mask):
        self.send(self.kbd,2,mask,0,0,0)
