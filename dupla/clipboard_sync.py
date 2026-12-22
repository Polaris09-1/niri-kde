"""Portapapeles de una sesión. Sin historial y sin contenido en el panel HTTP."""
import hashlib
import io
import os
from pathlib import Path
import re
import secrets
import shutil
import signal
import subprocess
import sys
import threading

from clipboard_watch import LIMITS, TEXT, PNG

try:
    from PIL import Image
except ImportError:
    Image = None


def valid(kind, data):
    if not data or len(data) > LIMITS.get(kind, 0):
        return False
    if kind == TEXT:
        try:
            return "\0" not in data.decode("utf-8")
        except UnicodeDecodeError:
            return False
    if Image is None:
        return False
    try:
        with Image.open(io.BytesIO(data), formats=["PNG" if kind == PNG else "JPEG"]) as img:
            if img.width * img.height > 24000000 or getattr(img, "is_animated", False):
                return False
            img.verify()
        return True
    except (ValueError, OSError, SyntaxError, Image.DecompressionBombError):
        return False


def copy(kind, data):
    subprocess.run(["wl-copy", "--type", kind], input=data, check=True,
                   timeout=5, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def token(value):
    if value is not None and (not isinstance(value, str) or not re.fullmatch("[a-f0-9]{32}", value)):
        raise ValueError("Identificador de portapapeles inválido.")
    return value


def read_frame(stream, meta):
    if not isinstance(meta, dict):
        raise ValueError("Cabecera inválida.")
    kind, length, tick = (meta.get(k) for k in ("kind", "length", "tick"))
    if (not isinstance(kind, str) or type(length) is not int or not 0 < length <= LIMITS.get(kind, 0)
            or type(tick) is not int or not 0 < tick < 2**63 or not token(meta.get("to"))):
        raise ValueError("Tamaño o formato inválido.")
    data = stream.read(length)
    if len(data) != length:
        raise ValueError("Selección incompleta.")
    return data


class Clipboard:
    def __init__(self, role):
        self.role = role
        self.lock = threading.RLock()
        self.local = self.peer = self.ack = None
        self.worker = None
        self.ready = False
        self.order = (0, "")
        self.pending = self.previous = None
        self.note = "En pausa"

    def status(self):
        with self.lock:
            return dict(enabled=bool(self.local), active=self.ready and self.ack == self.local,
                        note=self.note, peer=bool(self.peer))

    def enable(self, on):
        if type(on) is not bool:
            raise ValueError()
        with self.lock:
            if not on:
                self.local = None
                self.reset()
                self.note = "En pausa"
            elif not self.local:
                if not Image or not all(shutil.which(c) for c in ("wl-copy", "wl-paste")):
                    self.note = "Instala wl-clipboard y python-pillow."
                    return
                self.local = secrets.token_hex(16)
                self.start()

    def reset(self):
        proc, self.worker = self.worker, None
        self.ready = False
        self.pending = self.previous = self.ack = None
        if proc is not None and proc.poll() is None:
            try:
                os.killpg(proc.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass

    def start(self):
        if not self.local:
            return
        if not self.peer:
            self.note = "Esperando al otro equipo"
            return
        self.note = "Preparando portapapeles"
        try:
            proc = subprocess.Popen(["wl-paste", "--watch", sys.executable, "-I",
                                     str(Path(__file__).with_name("clipboard_watch.py"))],
                                    stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                    stderr=subprocess.DEVNULL, start_new_session=True)
        except OSError:
            self.local = None
            self.note = "No se pudo abrir wl-paste."
            return
        self.worker = proc
        threading.Thread(target=self.watch, args=(proc,), daemon=True).start()

    def watch(self, proc):
        try:
            with proc.stdout as stream:
                while line := stream.readline(80):
                    kind, length = line.decode().rstrip("\n").split(" ")
                    size = int(length)
                    if not 0 <= size <= LIMITS.get(kind, 0):
                        break
                    data = stream.read(size)
                    if len(data) != size:
                        break
                    with self.lock:
                        if proc is not self.worker:
                            return
                        if not self.ready:
                            # wl-paste comienza notificando la selección anterior o nil.
                            self.ready = True
                            self.note = "Listo para nuevas copias"
                        else:
                            self.copied(kind, data)
                    del data
        except (ValueError, OSError):
            pass
        finally:
            with self.lock:
                if proc is self.worker:
                    self.local = None
                    self.reset()
                    self.note = "Revisa Wayland y wl-paste --watch."
            proc.wait()

    def copied(self, kind, data):
        if not self.ready or not self.local or not self.peer:
            return
        if not valid(kind, data):
            self.pending = self.previous = None
            self.note = "Copia omitida por tipo, privacidad o tamaño"
            return
        digest = hashlib.sha256(data).digest()
        if digest == self.previous:
            return
        self.previous = digest
        self.order = (self.order[0] + 1, self.role)
        self.pending = (kind, data)
        self.note = "Copia en cola"

    def outgoing(self, packet):
        with self.lock:
            packet["sync"] = self.local
            packet["ready"] = self.peer if self.ready else None
            if not self.local or not self.peer or not self.ready or self.ack != self.local or not self.pending:
                return b""
            kind, data = self.pending
            self.pending = None
            packet["clip"] = dict(kind=kind, length=len(data), tick=self.order[0], to=self.peer)
            self.note = "Envío de texto" if kind == TEXT else "Envío de imagen"
            return data

    def receive(self, packet, stream):
        peer, ack = token(packet.get("sync")), token(packet.get("ready"))
        with self.lock:
            if peer != self.peer:
                self.reset()
                self.peer = peer
                self.start()
            self.ack = ack
        if "clip" not in packet:
            return
        meta = packet["clip"]
        data = read_frame(stream, meta)
        with self.lock:
            if not (self.local and self.peer and self.ready and self.local == meta["to"] == ack):
                return
            # Orden total incluso si los dos copian durante el mismo viaje de red.
            order = (meta["tick"], "aio" if self.role == "laptop" else "laptop")
            if order <= self.order:
                return
            kind = meta["kind"]
            if not valid(kind, data):
                self.note = "Contenido recibido inválido"
                return
            try:
                copy(kind, data)
            except (OSError, subprocess.SubprocessError):
                self.note = "No se pudo escribir en Wayland"
                return
            self.order, self.pending = order, None
            self.previous = hashlib.sha256(data).digest()
            self.note = "Texto recibido" if kind == TEXT else "Imagen recibida"
