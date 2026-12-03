#!/usr/bin/env python3
"""Ajustes → Terminal. Lee ~/.config/quickshell/ajustes/ajustes.json y genera:

- ~/.config/alacritty/ajustes.toml: solo lo que difiere de fábrica. Alacritty lo importa DESPUÉS de base.toml
  (los valores de fábrica), así que manda; sin este archivo queda base.toml. Alacritty lo recarga solo.
- ~/.config/bash/ajustes.sh: ESCRITORIO_PROMPT=0 / ESCRITORIO_FASTFETCH=0 si se apagaron; lo lee escritorio.sh
  al abrir cada terminal.

Uso: ajustes-terminal.py aplicar ['{"terminal.tamano": 12, …}'] · ajustes-terminal.py fuentes
(La app pasa el estado nuevo como JSON: así no depende de que ajustes.json ya esté escrito en disco.) (JSON con las fuentes de ancho fijo instaladas)
Los valores de fábrica deben coincidir con Catalogo.qml (terminal.*) y con base.toml.
"""
import json
import os
import subprocess
import sys

HOME = os.path.expanduser("~")
AJUSTES = os.path.join(HOME, ".config/quickshell/ajustes/ajustes.json")
TOML = os.path.join(HOME, ".config/alacritty/ajustes.toml")
BASH = os.path.join(HOME, ".config/bash/ajustes.sh")

FABRICA = {
    "terminal.fuente": "JetBrainsMono Nerd Font",
    "terminal.tamano": 11,
    "terminal.opacidad": 85,
    "terminal.margen": 12,
    "terminal.cursor": "Block",
    "terminal.parpadeo": False,
    "terminal.historial": 10000,
    "terminal.prompt": True,
    "terminal.fastfetch": True,
}
CURSORES = ("Block", "Beam", "Underline")


def leer():
    try:
        with open(AJUSTES, encoding="utf-8") as f:
            d = json.load(f)
        return d if isinstance(d, dict) else {}
    except (OSError, ValueError):
        return {}


def toml_texto(t):
    return '"' + str(t).replace("\\", "\\\\").replace('"', '\\"') + '"'


def numero(v, defecto, minimo, maximo):
    try:
        v = float(v)
    except (TypeError, ValueError):
        return defecto
    return max(minimo, min(maximo, v))


def escribir(ruta, texto):
    os.makedirs(os.path.dirname(ruta), exist_ok=True)
    tmp = ruta + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(texto)
    os.replace(tmp, ruta)       # de golpe: Alacritty nunca lee un archivo a medias


def aplicar(texto=None):
    d = leer()
    if texto is not None:
        try:
            d = json.loads(texto)
        except ValueError:
            sys.exit("JSON no válido")
        if not isinstance(d, dict):
            d = {}

    def v(k):
        return d.get(k, FABRICA[k])

    fuente = v("terminal.fuente")
    if not isinstance(fuente, str) or not fuente.strip() or len(fuente) > 100:
        fuente = FABRICA["terminal.fuente"]
    tamano = numero(v("terminal.tamano"), 11, 6, 30)
    opacidad = numero(v("terminal.opacidad"), 85, 20, 100) / 100
    margen = int(numero(v("terminal.margen"), 12, 0, 60))
    cursor = v("terminal.cursor") if v("terminal.cursor") in CURSORES else "Block"
    parpadeo = v("terminal.parpadeo") is True
    historial = int(numero(v("terminal.historial"), 10000, 0, 100000))

    l = ["# Generado por Ajustes → Terminal (ajustes-terminal.py). No lo edites: se reescribe.",
         "# Solo lo que difiere de fábrica (base.toml)."]
    if fuente != FABRICA["terminal.fuente"]:
        l += ["", "[font]", "normal = { family = %s, style = \"Regular\" }" % toml_texto(fuente)]
    if tamano != FABRICA["terminal.tamano"]:
        if "[font]" not in l:
            l += ["", "[font]"]
        l.append("size = %g" % tamano)
    ventana = []
    if round(opacidad * 100) != FABRICA["terminal.opacidad"]:
        ventana.append("opacity = %g" % round(opacidad, 2))
    if margen != FABRICA["terminal.margen"]:
        # Arriba y abajo un poco menos que a los lados, como en base.toml (12 × 10)
        ventana.append("padding = { x = %d, y = %d }" % (margen, max(0, margen - 2)))
    if ventana:
        l += ["", "[window]"] + ventana
    if cursor != "Block" or parpadeo:
        l += ["", "[cursor]",
              "style = { shape = %s, blinking = %s }" % (toml_texto(cursor), toml_texto("Always" if parpadeo else "Never"))]
    if historial != FABRICA["terminal.historial"]:
        l += ["", "[scrolling]", "history = %d" % historial]
    escribir(TOML, "\n".join(l) + "\n")

    b = ["# Generado por Ajustes → Terminal (ajustes-terminal.py). Lo lee escritorio.sh al abrir una terminal."]
    if v("terminal.prompt") is False:
        b.append("ESCRITORIO_PROMPT=0")
    if v("terminal.fastfetch") is False:
        b.append("ESCRITORIO_FASTFETCH=0")
    escribir(BASH, "\n".join(b) + "\n")


def fuentes():
    try:
        sal = subprocess.run(["fc-list", ":spacing=mono", "family"], capture_output=True, text=True, timeout=10).stdout
    except (OSError, subprocess.SubprocessError):
        sal = ""
    vistas = set()
    for linea in sal.splitlines():
        nombre = linea.split(",")[0].strip()
        # Fuera: iconos, variantes "Mono"/"NL" de Nerd Font (iguales en Alacritty) y fuentes de TeX
        if not nombre or "Material" in nombre or nombre in ("mtx",) or "Nerd Font Mono" in nombre or "NL Nerd" in nombre:
            continue
        vistas.add(nombre)
    lista = sorted(vistas, key=lambda n: (0 if "Nerd Font" in n else 1, n.lower()))
    print(json.dumps([{"v": n, "nerd": "Nerd Font" in n} for n in lista], ensure_ascii=False))


if __name__ == "__main__":
    orden = sys.argv[1] if len(sys.argv) > 1 else "aplicar"
    if orden == "aplicar":
        aplicar(sys.argv[2] if len(sys.argv) > 2 else None)
    elif orden == "fuentes":
        fuentes()
    else:
        sys.exit("uso: ajustes-terminal.py aplicar|fuentes")
