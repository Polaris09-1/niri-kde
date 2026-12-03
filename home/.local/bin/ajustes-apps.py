#!/usr/bin/env python3
"""ajustes-apps.py — apps predeterminadas y apps al inicio para la app de Ajustes (sección Aplicaciones).

  predeterminadas                  JSON: [{id, t, actual: {id, nombre, icono}|null, opciones: [...]}]
  poner <categoría> <app.desktop>  la hace predeterminada (xdg-mime; el navegador también con xdg-settings)
  restaurar <categoría> <json>     deja las líneas de esa categoría en ~/.config/mimeapps.list como estaban
                                   ({"tipo/mime": "app.desktop" | null}; lo da "predeterminadas" en "lineas")
  inicio                           JSON: [{id, nombre, icono, activo, sistema, propio}]
  inicio-activar <id> <si|no>      enciende/apaga una entrada (las del sistema se apagan con una copia Hidden=true)
  inicio-anadir <app.desktop>      copia la app a ~/.config/autostart
  inicio-quitar <id>               borra la copia propia (solo si no es del sistema)
  inicio-poner <id> <activo|apagado|ninguno>   deja una entrada en ese estado (lo usa Deshacer)

Las apps al inicio las arranca systemd (xdg-desktop-autostart.target) al iniciar sesión: los cambios valen
desde el próximo inicio. Lo que arranca niri (spawn-at-startup: barra, dock…) no pasa por aquí.
Nada recibe texto libre: los ids se comprueban contra los .desktop que existen.
"""
import configparser
import json
import os
import re
import shutil
import subprocess
import sys

HOME = os.path.expanduser("~")
AUTOSTART = os.path.join(os.environ.get("XDG_CONFIG_HOME", HOME + "/.config"), "autostart")
ESCRITORIO = set(os.environ.get("XDG_CURRENT_DESKTOP", "niri").lower().split(":"))

# Categoría → tipos MIME que se cambian juntos (el primero sirve para buscar candidatas y leer la actual)
CATEGORIAS = [
    ("navegador", "Navegador web", ["x-scheme-handler/https", "x-scheme-handler/http", "text/html", "application/xhtml+xml"]),
    ("archivos", "Archivos y carpetas", ["inode/directory"]),
    ("imagenes", "Imágenes", ["image/png", "image/jpeg", "image/webp", "image/gif", "image/bmp", "image/svg+xml"]),
    ("video", "Vídeo", ["video/mp4", "video/x-matroska", "video/webm", "video/quicktime", "video/x-msvideo"]),
    ("musica", "Música", ["audio/mpeg", "audio/flac", "audio/ogg", "audio/x-wav", "audio/mp4", "audio/x-opus+ogg"]),
    ("pdf", "Documentos PDF", ["application/pdf"]),
    ("texto", "Texto", ["text/plain", "text/markdown", "text/x-log"]),
    ("correo", "Correo", ["x-scheme-handler/mailto"]),
]


def carpetas_apps():
    datos = os.environ.get("XDG_DATA_DIRS", "/usr/local/share:/usr/share").split(":")
    extra = [HOME + "/.local/share/flatpak/exports/share", "/var/lib/flatpak/exports/share"]
    r = [os.environ.get("XDG_DATA_HOME", HOME + "/.local/share")] + datos + extra
    vistas, out = set(), []
    for d in r:
        d = os.path.join(d, "applications")
        if d not in vistas and os.path.isdir(d):
            vistas.add(d); out.append(d)
    return out


def leer_desktop(ruta):
    c = configparser.RawConfigParser(strict=False, interpolation=None)
    c.optionxform = str
    try:
        c.read(ruta, encoding="utf-8")
        return c["Desktop Entry"] if c.has_section("Desktop Entry") else None
    except Exception:
        return None


def nombre_es(e):
    for k in ("Name[es_EC]", "Name[es]", "Name"):
        if e.get(k): return e.get(k)
    return ""


def verdad(v): return str(v).strip().lower() == "true"


def apps():
    """id → {id, nombre, icono, mimes, ruta}; el primero encontrado gana (orden XDG)."""
    r = {}
    for d in carpetas_apps():
        for raiz, _, archivos in os.walk(d):
            for a in archivos:
                if not a.endswith(".desktop"): continue
                ide = os.path.relpath(os.path.join(raiz, a), d).replace("/", "-")
                if ide in r: continue
                e = leer_desktop(os.path.join(raiz, a))
                if e is None or e.get("Type", "Application") != "Application": continue
                r[ide] = {"id": ide, "nombre": nombre_es(e), "icono": e.get("Icon", ""),
                          "mimes": [m for m in e.get("MimeType", "").split(";") if m],
                          "oculta": verdad(e.get("NoDisplay", "")) or verdad(e.get("Hidden", "")),
                          "ruta": os.path.join(raiz, a)}
    return r


MIMEAPPS = os.path.join(os.environ.get("XDG_CONFIG_HOME", HOME + "/.config"), "mimeapps.list")


def lineas_propias(mimes):
    """Lo que ~/.config/mimeapps.list dice en [Default Applications] para esos tipos (None = no lo dice)."""
    r = {m: None for m in mimes}
    seccion = ""
    try:
        for l in open(MIMEAPPS, encoding="utf-8"):
            l = l.strip()
            if l.startswith("["): seccion = l
            elif seccion == "[Default Applications]" and "=" in l:
                k, v = l.split("=", 1)
                if k.strip() in r: r[k.strip()] = v.strip()
    except FileNotFoundError:
        pass
    return r


def restaurar(cid, texto):
    cat = next((c for c in CATEGORIAS if c[0] == cid), None)
    if not cat: sys.exit("Categoría desconocida: " + cid)
    try:
        antes = json.loads(texto)
    except Exception:
        sys.exit("Datos no válidos")
    antes = {m: v for m, v in antes.items() if m in cat[2] and (v is None or re.fullmatch(r"[\w.+;-]+\.desktop;?", v))}
    try:
        filas = open(MIMEAPPS, encoding="utf-8").read().splitlines()
    except FileNotFoundError:
        filas = []
    out, seccion, puestos = [], "", set()
    for l in filas:
        s = l.strip()
        if s.startswith("["):
            if seccion == "[Default Applications]":
                out += [m + "=" + v for m, v in antes.items() if v and m not in puestos]; puestos |= set(antes)
            seccion = s
        elif seccion == "[Default Applications]" and "=" in s and s.split("=", 1)[0].strip() in antes:
            m = s.split("=", 1)[0].strip()
            if antes[m] and m not in puestos: out.append(m + "=" + antes[m])
            puestos.add(m)
            continue
        out.append(l)
    if seccion == "[Default Applications]":
        out += [m + "=" + v for m, v in antes.items() if v and m not in puestos]; puestos |= set(antes)
    faltan = [m + "=" + v for m, v in antes.items() if v and m not in puestos]
    if faltan:
        out += ["", "[Default Applications]"] + faltan
    tmp = MIMEAPPS + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f: f.write("\n".join(out).rstrip("\n") + "\n")
    os.replace(tmp, MIMEAPPS)
    print("ok")


def corto(a): return {"id": a["id"], "nombre": a["nombre"], "icono": a["icono"]} if a else None


def consulta(mime):
    try:
        return subprocess.run(["xdg-mime", "query", "default", mime], capture_output=True, text=True, timeout=5).stdout.strip()
    except Exception:
        return ""


def predeterminadas():
    todas = apps()
    out = []
    for cid, t, mimes in CATEGORIAS:
        actual = consulta(mimes[0])
        opciones = [a for a in todas.values() if not a["oculta"] and any(m in a["mimes"] for m in mimes[:2])]
        if actual and actual in todas and all(o["id"] != actual for o in opciones):
            opciones.append(todas[actual])
        opciones.sort(key=lambda a: a["nombre"].lower())
        out.append({"id": cid, "t": t, "actual": corto(todas.get(actual)) if actual else None,
                    "actualId": actual, "lineas": lineas_propias(mimes), "opciones": [corto(a) for a in opciones]})
    return out


def poner(cid, ide):
    cat = next((c for c in CATEGORIAS if c[0] == cid), None)
    todas = apps()
    if not cat: sys.exit("Categoría desconocida: " + cid)
    if ide not in todas: sys.exit("No existe la aplicación: " + ide)
    r = subprocess.run(["xdg-mime", "default", ide] + cat[2], capture_output=True, text=True)
    if r.returncode != 0: sys.exit("xdg-mime falló: " + (r.stderr.strip() or str(r.returncode)))
    if cid == "navegador":
        subprocess.run(["xdg-settings", "set", "default-web-browser", ide], capture_output=True)
    print("ok")


# ---------- Apps al inicio ----------
def aplica(e):
    solo = [x.lower() for x in e.get("OnlyShowIn", "").split(";") if x]
    no = [x.lower() for x in e.get("NotShowIn", "").split(";") if x]
    if solo and not (set(solo) & ESCRITORIO): return False
    if no and (set(no) & ESCRITORIO): return False
    return True


def entradas_inicio():
    """id → {sistema: ruta|None, propio: ruta|None}"""
    r = {}
    sistema = [os.path.join(d, "autostart") for d in os.environ.get("XDG_CONFIG_DIRS", "/etc/xdg").split(":")]
    for d in reversed(sistema):
        if os.path.isdir(d):
            for a in os.listdir(d):
                if a.endswith(".desktop"): r.setdefault(a, {})["sistema"] = os.path.join(d, a)
    if os.path.isdir(AUTOSTART):
        for a in os.listdir(AUTOSTART):
            if a.endswith(".desktop"): r.setdefault(a, {})["propio"] = os.path.join(AUTOSTART, a)
    return r


def inicio():
    out = []
    for ide, rutas in sorted(entradas_inicio().items()):
        base = leer_desktop(rutas.get("sistema") or rutas.get("propio"))
        efectiva = leer_desktop(rutas["propio"]) if rutas.get("propio") else base
        if base is None or efectiva is None: continue
        if not aplica(efectiva): continue          # p. ej. OnlyShowIn=KDE: aquí no arranca
        activo = not verdad(efectiva.get("Hidden", "")) and efectiva.get("X-GNOME-Autostart-enabled", "true").lower() != "false"
        out.append({"id": ide, "nombre": nombre_es(base) or ide, "icono": base.get("Icon", ""),
                    "comentario": base.get("Comment[es]") or base.get("Comment", ""),
                    "activo": activo, "sistema": bool(rutas.get("sistema")), "propio": bool(rutas.get("propio"))})
    return out


def escribir_hidden(origen, destino, oculto):
    texto = open(origen, encoding="utf-8").read()
    texto = re.sub(r"(?m)^(Hidden|X-GNOME-Autostart-enabled)=.*\n?", "", texto)
    if oculto:
        texto = re.sub(r"(?m)^\[Desktop Entry\]\s*$", "[Desktop Entry]\nHidden=true", texto, count=1)
    os.makedirs(AUTOSTART, exist_ok=True)
    tmp = destino + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f: f.write(texto)
    os.replace(tmp, destino)


def inicio_activar(ide, si):
    e = entradas_inicio().get(ide)
    if not e: sys.exit("No está en las apps al inicio: " + ide)
    destino = os.path.join(AUTOSTART, ide)
    if e.get("sistema"):
        if si:
            if e.get("propio"): os.remove(e["propio"])   # sin copia propia vale la del sistema (encendida)
        else:
            escribir_hidden(e["sistema"], destino, True)
    else:
        escribir_hidden(e["propio"], destino, not si)
    print("ok")


def inicio_anadir(ide):
    todas = apps()
    if ide not in todas: sys.exit("No existe la aplicación: " + ide)
    destino = os.path.join(AUTOSTART, ide)
    if os.path.exists(destino) or ide in entradas_inicio(): sys.exit("Ya está en las apps al inicio")
    os.makedirs(AUTOSTART, exist_ok=True)
    escribir_hidden(todas[ide]["ruta"], destino, False)
    print("ok")


def inicio_quitar(ide):
    e = entradas_inicio().get(ide)
    if not e or not e.get("propio"): sys.exit("No hay una copia propia de " + ide)
    if e.get("sistema"): sys.exit("Es del sistema: solo se puede apagar")
    os.remove(e["propio"])
    print("ok")


def inicio_poner(ide, estado):
    e = entradas_inicio().get(ide)
    if estado == "ninguno":
        if e and e.get("propio") and not e.get("sistema"): os.remove(e["propio"])
        elif e and e.get("sistema"): sys.exit("Es del sistema: no se puede quitar")
        print("ok"); return
    if not e:
        inicio_anadir(ide)
        if estado == "apagado": inicio_activar(ide, False)
        return
    inicio_activar(ide, estado == "activo")


def main():
    a = sys.argv[1:]
    if not a: sys.exit(__doc__)
    c = a[0]
    if c == "predeterminadas": json.dump(predeterminadas(), sys.stdout, ensure_ascii=False)
    elif c == "poner" and len(a) == 3: poner(a[1], a[2])
    elif c == "restaurar" and len(a) == 3: restaurar(a[1], a[2])
    elif c == "inicio": json.dump(inicio(), sys.stdout, ensure_ascii=False)
    elif c == "inicio-activar" and len(a) == 3 and a[2] in ("si", "no"): inicio_activar(a[1], a[2] == "si")
    elif c == "inicio-anadir" and len(a) == 2: inicio_anadir(a[1])
    elif c == "inicio-quitar" and len(a) == 2: inicio_quitar(a[1])
    elif c == "inicio-poner" and len(a) == 3 and a[2] in ("activo", "apagado", "ninguno"): inicio_poner(a[1], a[2])
    else: sys.exit(__doc__)


if __name__ == "__main__":
    main()
