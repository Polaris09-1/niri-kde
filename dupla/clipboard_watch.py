"""Adaptador privado de wl-paste --watch. Una selección por invocación."""
import os
import subprocess
import sys

TEXT = "text/plain;charset=utf-8"
PNG = "image/png"
JPEG = "image/jpeg"
LIMITS = {TEXT: 256 * 1024, PNG: 16 * 1024 * 1024, JPEG: 16 * 1024 * 1024}


def kind_of(mime):
    mime = mime.lower().replace(" ", "")
    if mime in (TEXT, "text/plain", "utf8_string"):
        return TEXT
    if mime in (PNG, JPEG):
        return mime


def selection(state, mime, types, source):
    if state != "data" or not types:
        return "", b""
    if any(any(flag in t.lower() for flag in (
            "password", "secret", "sensitive", "uri-list", "copied-files",
            "cutselection", "filetransfer")) for t in types):
        return "", b""
    offered = {kind_of(t) for t in types}
    if mime:
        kind = kind_of(mime)
    else:
        # wl-clipboard anterior a CLIPBOARD_TYPE. Rechazar ofertas ambiguas.
        choices = offered - {None}
        kind = next(iter(choices)) if len(choices) == 1 else None
    if not kind or kind not in offered:
        return "", b""
    data = source.read(LIMITS[kind] + 1)
    if not data or len(data) > LIMITS[kind]:
        return "skip", b""
    return kind, data


def emit():
    state = os.environ.get("CLIPBOARD_STATE", "")
    kind, data = "", b""
    if state == "data":
        try:
            types = subprocess.check_output(["wl-paste", "--list-types"], timeout=2,
                                            stdin=subprocess.DEVNULL).decode().splitlines()
            kind, data = selection(state, os.getenv("CLIPBOARD_TYPE"), types, sys.stdin.buffer)
        except (ValueError, OSError, subprocess.SubprocessError):
            kind = "skip"
    # El contenido procede solo de stdin de la oferta original, nunca de una
    # segunda lectura del contenido. El padre descarta la oferta inicial.
    sys.stdout.buffer.write(f"{kind} {len(data)}\n".encode())
    sys.stdout.buffer.write(data)


if __name__ == "__main__":
    emit()
