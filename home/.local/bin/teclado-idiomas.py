#!/usr/bin/env python3
"""teclado-idiomas.py lista — idiomas (distribuciones XKB) con su nombre en español, en JSON.

Lee /usr/share/X11/xkb/rules/evdev.xml y traduce las descripciones con el catálogo de
xkeyboard-config del sistema (gettext). Cada elemento: {"c": "latam" | "us(intl)", "n": nombre,
"corto": "ES-LA"}. Lo usa Ajustes → Teclado → «Idiomas del teclado» (buscador de «Añadir idioma»).
"""
import gettext
import json
import sys
import xml.etree.ElementTree as ET

EVDEV = "/usr/share/X11/xkb/rules/evdev.xml"

# Nombres preferidos por el usuario (el catálogo dice p. ej. «Español (latinoamericano)»)
PROPIOS = {
    "us": "Inglés (EE. UU.)",
    "latam": "Español (Latinoamérica)",
    "es": "Español (España)",
    "gb": "Inglés (Reino Unido)",
    "us(intl)": "Inglés (EE. UU., internacional con teclas muertas)",
    "us(altgr-intl)": "Inglés (EE. UU., internacional con AltGr)",
}
# Etiqueta corta para la barra (la misma tabla está en hola/shell.qml: cortoIdioma)
CORTOS = {"us": "EN", "latam": "ES-LA", "es": "ES", "gb": "EN-GB", "br": "PT-BR", "pt": "PT"}


def corto(codigo, breve):
    if codigo in CORTOS:
        return CORTOS[codigo]
    base = codigo.split("(")[0]
    if base in CORTOS:
        return CORTOS[base]
    return (breve or base)[:5].upper()


def main():
    if len(sys.argv) < 2 or sys.argv[1] != "lista":
        print(__doc__)
        return 2
    try:
        tr = gettext.translation("xkeyboard-config", languages=["es"]).gettext
    except OSError:
        tr = lambda s: s
    raiz = ET.parse(EVDEV).getroot()
    salida = []
    for lay in raiz.iter("layout"):
        ci = lay.find("configItem")
        nombre = ci.findtext("name")
        breve = ci.findtext("shortDescription") or ""
        desc = ci.findtext("description") or nombre
        salida.append({"c": nombre, "n": PROPIOS.get(nombre, tr(desc)), "corto": corto(nombre, breve)})
        for var in lay.iter("variant"):
            vi = var.find("configItem")
            vn = vi.findtext("name")
            vdesc = vi.findtext("description") or vn
            vbreve = vi.findtext("shortDescription") or breve
            codigo = f"{nombre}({vn})"
            salida.append({"c": codigo, "n": PROPIOS.get(codigo, tr(vdesc)), "corto": corto(codigo, vbreve)})
    salida.sort(key=lambda x: x["n"].casefold())
    json.dump(salida, sys.stdout, ensure_ascii=False)
    return 0


if __name__ == "__main__":
    sys.exit(main())
