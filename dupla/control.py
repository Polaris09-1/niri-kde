"""Control interactivo voluntario en una única sesión de Dupla."""
import json
from pathlib import Path
import queue
import secrets
import subprocess
import threading
import time

from wayseat import Edge, VirtualSeat, ANCHOR

# Las acciones se resuelven localmente. No se aceptan argumentos ni rutas del par.
QUICK = {
    20: ("env", "ESCRITORIO_TERMINAL=1", "alacritty"),
    30: ("qs", "-c", "cajon", "ipc", "call", "cajon", "toggle"),
    31: (str(Path.home()/".local/bin/ajustes-abrir.sh"),),
    32: ("fuzzel",),
}
SUPER = {125,126}
MOD = {42:1,54:1,29:4,97:4,56:8,100:128,125:64,126:64}


def action(key):
    proc = subprocess.Popen(QUICK[key], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                            stderr=subprocess.DEVNULL, start_new_session=True)
    threading.Thread(target=proc.wait, daemon=True).start()


def screen():
    outputs = json.loads(subprocess.check_output(["niri","msg","-j","outputs"], timeout=2))
    mapped = [i["logical"] for i in outputs.values() if i.get("logical")]
    if len(mapped) != 1:
        raise ValueError("Esta versión de Dupla admite una pantalla activa por equipo.")
    return mapped[0]["width"], mapped[0]["height"]


def unlocked():
    status = subprocess.check_output(["qs","-c","bloqueo","ipc","call","bloqueo","estado"],
                                     timeout=1, stderr=subprocess.DEVNULL)
    return status.strip() == b"desbloqueado"


class Receiver:
    def __init__(self, seat, size, quick=True):
        self.seat, self.quick = seat, quick
        self.width,self.height = (i * 256 for i in size)
        self.side = None
        self.keys, self.buttons, self.used = set(),set(),set()
        self.last_action = 0

    def release(self):
        self.side = None
        for key in sorted(self.keys, key=lambda k:k in MOD):
            self.seat.key(key,False)
        self.seat.modifiers(0)
        for button in self.buttons:
            self.seat.button(button,False)
        self.keys.clear()
        self.buttons.clear()
        self.used.clear()

    def key(self, key, state):
        if state and key in self.keys | self.used:
            return
        if not state and key in self.used:
            self.used.remove(key)
            return
        if not state and key not in self.keys:
            return
        if state and self.quick and key in QUICK and self.keys and self.keys <= SUPER:
            self.used.add(key)
            now = time.monotonic()
            if now - self.last_action > .35:
                self.last_action = now
                action(key)
            return
        (self.keys.add if state else self.keys.remove)(key)
        self.seat.key(key,state)
        if key in MOD:
            mask = 0
            for k in self.keys:
                mask |= MOD.get(k,0)
            self.seat.modifiers(mask)

    def event(self, e):
        if not isinstance(e,list) or not e:
            raise ValueError()
        if e == ["exit"]:
            self.release()
            return
        if len(e) != 3:
            raise ValueError()
        cmd,a,b = e
        w,h = self.width,self.height
        if cmd == "enter":
            if self.side or not isinstance(a,str) or a not in ANCHOR or type(b) is not int or not 0 <= b < 65536:
                raise ValueError()
            self.side = a
            self.x = {"left":w-1536,"right":1536}.get(a,w*b//65536)
            self.y = {"top":h-1536,"bottom":1536}.get(a,h*b//65536)
            self.seat.move(self.x,self.y,w,h)
            return
        if type(a) is not int or type(b) is not int or max(abs(a),abs(b)) > 2**24:
            raise ValueError()
        if not self.side:
            return
        if cmd == "m":
            x,y = self.x+a,self.y+b
            crossed = {"left":x>=w, "right":x<0, "top":y>=h, "bottom":y<0}
            if crossed[self.side] and not self.buttons:
                self.release()
                return "return"
            self.x,self.y = min(w-1,max(0,x)),min(h-1,max(0,y))
            self.seat.move(self.x,self.y,w,h)
        elif cmd == "k" and 1 <= a <= 255 and a != 88 and b in (0,1):
            self.key(a,b)
        elif cmd == "b" and 272 <= a <= 279 and b in (0,1):
            if bool(b) != (a in self.buttons):
                (self.buttons.add if b else self.buttons.remove)(a)
                self.seat.button(a,b)
        elif cmd == "w" and a in (0,1):
            self.seat.scroll(a,b)
        else:
            raise ValueError()


class Control:
    """Una autorización local nueva por activación. El navegador no recibe las teclas."""
    def __init__(self, source, side="left"):
        self.source, self.side = source, side
        self.lock = threading.RLock()
        self.local = self.peer = self.ready = self.worker = None
        self.quick = True
        self.busy = False
        self.note = "Control apagado"
        self.tx, self.rx = queue.Queue(1024),queue.Queue(1024)
        self.heard = 0

    def status(self):
        with self.lock:
            return dict(enabled=bool(self.local),active=bool(self.ready),busy=self.busy,
                        note=self.note,side=self.side,peer=bool(self.peer),quick=self.quick)

    def stop(self, note="Control apagado"):
        with self.lock:
            self.local = self.ready = None
            self.busy = False
            self.note = note
            self.tx,self.rx = queue.Queue(1024),queue.Queue(1024)

    def enable(self, value, quick=True):
        if type(value) is not bool or type(quick) is not bool:
            raise ValueError()
        with self.lock:
            if not value:
                self.stop()
            elif not self.local:
                self.quick = quick
                self.local = secrets.token_hex(16)
                self.note = "Esperando autorización del otro equipo"

    def send(self, packet):
        with self.lock:
            events = []
            if self.ready and self.local and self.peer:
                while len(events) < 120:
                    try:
                        item = self.tx.get_nowait()
                    except queue.Empty:
                        break
                    if item[0] == "m" and events and events[-1][0] == "m":
                        events[-1][1] += item[1]
                        events[-1][2] += item[2]
                    else:
                        events.append(item)
            packet["input"] = [self.local, self.peer if self.local else None, events]

    def receive(self, packet):
        data = packet.get("input",[None,None,[]])
        if not isinstance(data,list) or len(data)!=3:
            raise ValueError()
        peer,ack,events = data
        for value in (peer,ack):
            if value is not None and (not isinstance(value,str) or len(value)!=32 or
                                      any(c not in "0123456789abcdef" for c in value)):
                raise ValueError()
        if not isinstance(events,list) or len(events)>120:
            raise ValueError()
        with self.lock:
            self.heard = time.monotonic()
            if self.peer and self.peer != peer and self.local and self.worker:
                self.stop("El otro equipo pausó el control")
            self.peer = peer
            if not (peer and self.local and ack == self.local):
                return
            if not self.worker or not self.worker.is_alive():
                self.note = "Preparando el escritorio"
                self.worker = threading.Thread(target=self.run,
                    args=(self.local, self.peer, self.tx, self.rx),daemon=True)
                self.worker.start()
            for event in events:
                if self.source and event != ["return"]:
                    raise ValueError()
                self.rx.put_nowait(event)

    def run(self, local, peer, tx, rx):
        device = receiver = None
        def current():
            return local == self.local and peer == self.peer
        try:
            size = screen()
            if not unlocked():
                raise ValueError("Desbloquea el escritorio y vuelve a activar.")
            if self.source:
                device = Edge(self.side,tx.put_nowait)
            else:
                device = VirtualSeat()
                receiver = Receiver(device,size,self.quick)
            with self.lock:
                if not current():
                    return
                self.ready = local
                self.note = "Mueve el puntero al borde violeta" if self.source else "Preparado para recibir"
            until = time.monotonic()+1
            while current():
                now = time.monotonic()
                if now-self.heard > 3:
                    raise ValueError("Enlace lento. Control pausado por seguridad.")
                if now >= until:
                    if not unlocked():
                        raise ValueError("Control pausado por bloqueo de sesión.")
                    until = now+1
                if self.source and device.capture and not device.active and now-device.started > 1.5:
                    raise ValueError("Niri no entregó el teclado y el puntero. Cierra otros controles.")
                device.poll(.004 if self.source or self.busy else .014)
                for _ in range(128):
                    if not current():
                        return
                    try:
                        e = rx.get_nowait()
                    except queue.Empty:
                        break
                    if self.source:
                        device.release()
                    elif receiver.event(e):
                        tx.put_nowait(["return"])
                if current():
                    self.busy = device.active if self.source else bool(receiver.side)
        except (ValueError,OSError,subprocess.SubprocessError,queue.Full,KeyError,IndexError,TypeError) as exc:
            with self.lock:
                if current():
                    self.stop(str(exc) if type(exc) is ValueError and str(exc) else
                              "Control pausado. Revisa Niri, Quickshell y los permisos de Wayland.")
        finally:
            if device:
                try:
                    if receiver:
                        receiver.release()
                    elif device.capture:
                        device.release()
                except (OSError, queue.Full):
                    pass
                finally:
                    device.close()
            with self.lock:
                if current():
                    self.stop("Se cerró el control.")
