#!/usr/bin/env python3
"""dock-miniatura.py <id-ventana> — guarda la miniatura de una ventana para el dock.

niri 26.04 no deja capturar una ventana suelta (screenshot-window copia al portapapeles) ni da la
posición de las ventanas en mosaico. Así que, con la ventana ya enfocada, se captura su monitor con
grim y se recorta buscando el anillo de foco de niri (su color sale de ~/.config/niri/colors.kdl).
Si no se encuentra, se guarda el monitor entero (la pantalla tal como estaba con esa ventana).

Caché en $XDG_RUNTIME_DIR/dock-miniaturas (memoria, 700; se borra al cerrar sesión), con límite:
se borran las de ventanas que ya no existen y, si aun así hay más de MAX_ARCHIVOS o MAX_BYTES,
las más viejas.
"""
import json
import os
import re
import subprocess
import sys
import time

from PIL import Image

ANCHO = 360                 # px de ancho de la miniatura guardada (el dock la escala)
MAX_ARCHIVOS = 40
MAX_BYTES = 8 * 1024 * 1024
ENV = dict(os.environ, LC_ALL="C.UTF-8")
CARPETA = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "dock-miniaturas")


def niri(*args):
    r = subprocess.run(["niri", "msg", "-j", *args], capture_output=True, text=True, env=ENV, timeout=3)
    return json.loads(r.stdout) if r.returncode == 0 and r.stdout.strip() else None


def color_anillo():
    try:
        t = open(os.path.expanduser("~/.config/niri/colors.kdl")).read()
        m = re.search(r'focus-ring\s*\{[^}]*?\bactive-color\s+"#([0-9a-fA-F]{6})"', t)
        if m:
            h = m.group(1)
            return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))
    except OSError:
        pass
    return None


def parecido(p, c, tol=14):
    return abs(p[0] - c[0]) <= tol and abs(p[1] - c[1]) <= tol and abs(p[2] - c[2]) <= tol


def recortar(img, escala, ancho_ventana, alto_ventana, color):
    """Busca el anillo de foco: dos tramos verticales separados por el ancho de la ventana."""
    if not color:
        return None
    w, h = img.size
    px = img.load()
    aw = ancho_ventana * escala
    for y in (h // 2, h // 3, (2 * h) // 3):
        xs = [x for x in range(w) if parecido(px[x, y], color)]
        if not xs:
            continue
        # comienzo de cada tramo de anillo (píxeles seguidos del color)
        tramos = [x for i, x in enumerate(xs) if i == 0 or xs[i - 1] != x - 1]
        finales = [x for i, x in enumerate(xs) if i == len(xs) - 1 or xs[i + 1] != x + 1]
        for izq_fin in finales:
            for der_ini in tramos:
                if abs((der_ini - izq_fin - 1) - aw) <= max(4, aw * 0.02):
                    x0, x1 = izq_fin + 1, der_ini
                    # alto: tramo vertical del anillo justo fuera del borde izquierdo
                    cx = izq_fin
                    ys = [yy for yy in range(h) if parecido(px[cx, yy], color)]
                    if ys:
                        y0 = ys[0]
                        y1 = ys[-1]
                        # el anillo rodea la ventana: dentro, ~ (y0 + grosor, y1 - grosor)
                        grosor = max(1, round(3 * escala))
                        y0, y1 = y0 + grosor, y1 - grosor + 1
                        if y1 - y0 > alto_ventana * escala * 0.5:
                            return (x0, y0, x1, y1)
                    return (x0, max(0, round((h - alto_ventana * escala) / 2)), x1,
                            min(h, round((h + alto_ventana * escala) / 2)))
    return None


def limpiar(vivas):
    try:
        archivos = [os.path.join(CARPETA, f) for f in os.listdir(CARPETA) if f.endswith(".jpg")]
    except OSError:
        return
    for f in archivos:
        if os.path.basename(f)[:-4] not in vivas:
            try:
                os.remove(f)
            except OSError:
                pass
    archivos = sorted((f for f in archivos if os.path.exists(f)), key=os.path.getmtime)
    total = sum(os.path.getsize(f) for f in archivos)
    while archivos and (len(archivos) > MAX_ARCHIVOS or total > MAX_BYTES):
        f = archivos.pop(0)
        total -= os.path.getsize(f)
        os.remove(f)


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    vid = int(sys.argv[1])
    os.makedirs(CARPETA, mode=0o700, exist_ok=True)
    ventanas = niri("windows") or []
    limpiar({str(v["id"]) for v in ventanas})
    v = next((x for x in ventanas if x["id"] == vid), None)
    if not v or not v.get("is_focused"):
        return 1                                   # ya no tiene el foco: la captura no sería suya
    salida = niri("focused-output")
    if not salida or not salida.get("logical"):
        return 1
    tile = v["layout"]["tile_size"]
    log = salida["logical"]
    escala = log.get("scale", 1.0) or 1.0
    r = subprocess.run(["grim", "-o", salida["name"], "-t", "ppm", "-"], capture_output=True, timeout=5)
    if r.returncode != 0:
        return 1
    import io
    img = Image.open(io.BytesIO(r.stdout)).convert("RGB")
    caja = None
    pos = v["layout"].get("tile_pos_in_workspace_view")
    if pos:                                        # flotante: niri da la posición exacta
        x, y = pos
        caja = (round(x * escala), round(y * escala), round((x + tile[0]) * escala), round((y + tile[1]) * escala))
    elif tile[0] >= log["width"] - 2:              # pantalla completa
        caja = (0, 0, img.size[0], img.size[1])
    else:
        caja = recortar(img, escala, tile[0], tile[1], color_anillo())
    if caja:
        caja = (max(0, caja[0]), max(0, caja[1]), min(img.size[0], caja[2]), min(img.size[1], caja[3]))
        if caja[2] - caja[0] > 20 and caja[3] - caja[1] > 20:
            img = img.crop(caja)
    alto = max(1, round(img.size[1] * ANCHO / img.size[0]))
    img = img.resize((ANCHO, alto), Image.LANCZOS)
    destino = os.path.join(CARPETA, f"{vid}.jpg")
    tmp = destino + ".tmp"
    img.save(tmp, "JPEG", quality=78)
    os.chmod(tmp, 0o600)
    os.replace(tmp, destino)
    print(json.dumps({"id": vid, "recorte": bool(caja), "t": time.time()}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
