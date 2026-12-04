#!/usr/bin/env python3
# almacenamiento.py — discos y memorias USB para la barra (hola → panel → Sistema, avisos al conectar).
# Habla con UDisks2 por D-Bus (sin udiskie ni contraseña: montar, desbloquear y expulsar en tu sesión
# activa lo permite polkit). Nunca toca los discos internos (HintSystem) ni los ocultos (HintIgnore).
#
#   almacenamiento.py lista                 JSON: espacio del sistema y dispositivos externos
#   almacenamiento.py vigilar               una línea JSON por evento (lista, montado, noMontado, cifrado,
#                                           quitadoSinExpulsar); monta solo lo que se conecta (una vez por
#                                           dispositivo y sesión: recargar la barra no lo repite)
#   almacenamiento.py montar <bloque>       monta un volumen y dice dónde
#   almacenamiento.py expulsar <drive>      desmonta todo, cierra lo cifrado y lo apaga (o expulsa el disco)
#   almacenamiento.py desbloquear <bloque>  contraseña por stdin (nunca como argumento), luego lo monta
#   almacenamiento.py simular conectar [normal|ocupado|cifrado] | quitar | limpiar
#                                           un USB de mentira, para probar la interfaz sin hardware
#
# La salida de cada orden es JSON ({"ok":…, "motivo":…}); los motivos ya van en español.
import json, os, re, sys, time

import gi
gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib

UD = "org.freedesktop.UDisks2"
RAIZ = "/org/freedesktop/UDisks2"
RUN = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "almacenamiento")
VISTOS = os.path.join(RUN, "vistos.json")          # volúmenes ya tratados en esta sesión
EXPULSADOS = os.path.join(RUN, "expulsados.json")  # drives expulsados a propósito (no avisar al quitarlos)
FALSOS = os.path.join(RUN, "falsos.json")          # USB de prueba (simular)
SIN_INTERACCION = {"auth.no_user_interaction": GLib.Variant("b", True)}


# ---------- utilidades ----------
def escribir_json(ruta, d):
    os.makedirs(os.path.dirname(ruta), exist_ok=True)
    tmp = ruta + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(d, f, ensure_ascii=False)
    os.replace(tmp, ruta)


def leer_json(ruta, defecto):
    try:
        with open(ruta, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return defecto


def salir(d, codigo=0):
    print(json.dumps(d, ensure_ascii=False), flush=True)
    sys.exit(codigo)


def texto_ay(v):
    """Los aay/ay de UDisks (rutas) vienen como listas de bytes terminadas en 0."""
    if not v:
        return ""
    return bytes(b for b in v if b).decode("utf-8", "replace")


def bus():
    return Gio.bus_get_sync(Gio.BusType.SYSTEM, None)


def objetos(c):
    r = c.call_sync(UD, RAIZ, "org.freedesktop.DBus.ObjectManager", "GetManagedObjects", None,
                    GLib.VariantType("(a{oa{sa{sv}}})"), Gio.DBusCallFlags.NONE, 10000, None)
    return r.unpack()[0]


def llamar(c, ruta, iface, metodo, args, tipo_ret="()", timeout=60000):
    r = c.call_sync(UD, ruta, iface, metodo, args, GLib.VariantType(tipo_ret), Gio.DBusCallFlags.NONE, timeout, None)
    return r.unpack()


def motivo_error(e, montaje=""):
    """Traduce los errores de UDisks a una frase para el panel."""
    m = str(getattr(e, "message", e))
    if re.search(r"DeviceBusy|target is busy|busy", m, re.I):
        usan = quien_usa(montaje) if montaje else []
        if usan:
            return "Lo está usando " + y_lista(usan) + ". Ciérralo y vuelve a intentarlo.", usan
        return "Algún programa lo está usando. Cierra las ventanas que tengan archivos suyos abiertos.", []
    if re.search(r"NotAuthorized|not authorized|Not authorized", m):
        return "El sistema no da permiso para esto sin contraseña.", []
    if re.search(r"Failed to activate|Error unlocking|wrong passphrase|No key available|incorrect", m, re.I):
        return "La contraseña no es correcta.", []
    if re.search(r"AlreadyMounted|already mounted", m, re.I):
        return "Ya estaba montado.", []
    if re.search(r"NotMounted|not mounted", m, re.I):
        return "No estaba montado.", []
    if re.search(r"wrong fs type|unknown filesystem|bad superblock|not supported", m, re.I):
        return "No se reconoce el sistema de archivos (puede que esté dañado o necesite formatearse).", []
    if re.search(r"No such|does not exist|UnknownObject|ServiceUnknown", m, re.I):
        return "El dispositivo ya no está conectado.", []
    if re.search(r"Timeout|timed out", m, re.I):
        return "El dispositivo no responde.", []
    detalle = re.sub(r"^GDBus\.Error:[\w.]+:\s*", "", m)
    return "No se pudo: " + detalle, []


def y_lista(l):
    return l[0] if len(l) == 1 else ", ".join(l[:-1]) + " y " + l[-1]


NOMBRES_APP = {"dolphin": "Dolphin", "firefox": "Firefox", "zen": "Zen", "zen-bin": "Zen", "haruna": "Haruna",
               "gwenview": "Gwenview", "okular": "Okular", "gimp": "GIMP", "alacritty": "una terminal",
               "bash": "una terminal", "zsh": "una terminal", "fish": "una terminal", "libreoffice": "LibreOffice",
               "soffice.bin": "LibreOffice", "vlc": "VLC", "mpv": "mpv", "code": "VS Code", "kate": "Kate"}


def quien_usa(montaje):
    """Programas tuyos con archivos abiertos o la carpeta actual dentro del montaje (sin root solo se ven los tuyos)."""
    if not montaje:
        return []
    pre = montaje.rstrip("/") + "/"
    nombres = []
    for pid in os.listdir("/proc"):
        if not pid.isdigit() or int(pid) == os.getpid():
            continue
        base = "/proc/" + pid
        try:
            rutas = [os.readlink(base + "/cwd")]
            for fd in os.listdir(base + "/fd"):
                try:
                    rutas.append(os.readlink(base + "/fd/" + fd))
                except OSError:
                    pass
        except OSError:
            continue
        if any(r == montaje or r.startswith(pre) for r in rutas):
            try:
                with open(base + "/comm") as f:
                    comm = f.read().strip()
            except OSError:
                continue
            n = NOMBRES_APP.get(comm.lower(), comm)
            if n not in nombres:
                nombres.append(n)
    return nombres[:4]


def espacio(montaje):
    try:
        st = os.statvfs(montaje)
    except OSError:
        return 0, 0
    total = st.f_blocks * st.f_frsize
    return total, total - st.f_bavail * st.f_frsize


def tamano_texto(b):
    # Como lo anuncian los fabricantes (GB de 1000): una memoria "de 16 GB" se llama así
    for u, f in (("TB", 1e12), ("GB", 1e9), ("MB", 1e6)):
        if b >= f:
            v = b / f
            return ("%.0f" % v if v >= 10 else ("%.1f" % v).replace(".", ",")) + " " + u
    return "%d KB" % (b // 1000)


# ---------- la lista ----------
def sistema():
    vistos, l = set(), []
    for montaje, nombre in (("/", "Sistema"), (os.path.expanduser("~"), "Carpeta personal")):
        try:
            dev = os.stat(montaje).st_dev
        except OSError:
            continue
        if dev in vistos:
            continue
        vistos.add(dev)
        total, usado = espacio(montaje)
        if total:
            l.append({"montaje": montaje, "nombre": nombre, "total": total, "usado": usado})
    return l


def externos(objs):
    """Dispositivos que no son del sistema, agrupados por drive, con sus volúmenes."""
    drives = {}
    # Lo descifrado apunta a su contenedor: contenedor → bloque descifrado
    descifrado = {}
    for ruta, ifs in objs.items():
        b = ifs.get(UD + ".Block")
        if b and b.get("CryptoBackingDevice", "/") != "/":
            descifrado[b["CryptoBackingDevice"]] = ruta
    for ruta, ifs in objs.items():
        b = ifs.get(UD + ".Block")
        if not b or b.get("HintSystem", True) or b.get("HintIgnore", False):
            continue
        if b.get("CryptoBackingDevice", "/") != "/":
            continue                      # se muestra dentro de su contenedor cifrado
        drive = b.get("Drive", "/")
        if drive == "/" or drive not in objs:
            continue
        fs = ifs.get(UD + ".Filesystem")
        cif = ifs.get(UD + ".Encrypted")
        if not fs and not cif:
            continue                      # tabla de particiones, swap, partición vacía
        vol = {"bloque": ruta, "dev": texto_ay(b.get("PreferredDevice") or b.get("Device")),
               "etiqueta": b.get("IdLabel", ""), "fs": b.get("IdType", ""), "tamano": b.get("Size", 0),
               "uuid": b.get("IdUUID", ""), "auto": b.get("HintAuto", True), "montaje": "", "total": 0, "usado": 0,
               "cifrado": bool(cif), "bloqueado": False, "soloLectura": bool(b.get("ReadOnly", False))}
        if cif:
            claro = descifrado.get(ruta)
            vol["bloqueado"] = claro is None
            if claro:
                cb = objs[claro].get(UD + ".Block", {})
                fs = objs[claro].get(UD + ".Filesystem")
                vol["claro"] = claro
                vol["etiqueta"] = cb.get("IdLabel", "") or vol["etiqueta"]
                vol["fs"] = cb.get("IdType", "")
        if fs:
            mps = [texto_ay(m) for m in fs.get("MountPoints", [])]
            if mps:
                vol["montaje"] = mps[0]
                vol["total"], vol["usado"] = espacio(mps[0])
        d = objs[drive].get(UD + ".Drive", {})
        if drive not in drives:
            modelo = " ".join(x for x in (d.get("Vendor", "").strip(), d.get("Model", "").strip()) if x)
            drives[drive] = {"drive": drive, "modelo": modelo, "tamano": d.get("Size", 0),
                             "bus": d.get("ConnectionBus", ""), "extraible": bool(d.get("Removable") or d.get("MediaRemovable")),
                             "puedeApagar": bool(d.get("CanPowerOff")), "expulsable": bool(d.get("Ejectable")),
                             "optico": any(m.startswith("optical") for m in d.get("MediaCompatibility", [])),
                             "volumenes": []}
        drives[drive]["volumenes"].append(vol)
    l = []
    for d in drives.values():
        d["volumenes"].sort(key=lambda v: v["dev"])
        etiquetas = [v["etiqueta"] for v in d["volumenes"] if v["etiqueta"]]
        tam = d["tamano"] or sum(v["tamano"] for v in d["volumenes"])
        tipo = "Disco óptico" if d["optico"] else "Memoria USB" if d["bus"] == "usb" and d["extraible"] \
            else "Disco externo" if d["bus"] == "usb" else "Tarjeta de memoria" if d["bus"] in ("sdio", "mmc") \
            else "Disco"
        d["tipo"] = tipo
        d["nombre"] = etiquetas[0] if len(etiquetas) == 1 else (d["modelo"] or tipo)
        d["detalle"] = tipo + (" · " + d["modelo"] if d["modelo"] and d["modelo"] != d["nombre"] else "") \
            + (" · " + tamano_texto(tam) if tam else "")
        d["montado"] = any(v["montaje"] for v in d["volumenes"])
        l.append(d)
    l.sort(key=lambda d: d["drive"])
    return l


def lista(c=None):
    try:
        ext = externos(objetos(c or bus()))
        error = ""
    except GLib.Error as e:
        ext, error = [], "No se pudo leer la lista de discos (" + motivo_error(e)[0] + ")"
    ext += falsos_lista()
    return {"sistema": sistema(), "externos": ext, "error": error}


# ---------- acciones ----------
def montar_bloque(c, ruta):
    return llamar(c, ruta, UD + ".Filesystem", "Mount", GLib.Variant("(a{sv})", (SIN_INTERACCION,)), "(s)")[0]


def montar(ruta):
    if ruta.startswith("falso:"):
        return falso_montar(ruta)
    c = bus()
    try:
        m = montar_bloque(c, ruta)
        return {"ok": True, "montaje": m}
    except GLib.Error as e:
        return {"ok": False, "motivo": motivo_error(e)[0]}


def desbloquear(ruta, clave):
    if ruta.startswith("falso:"):
        return falso_desbloquear(ruta, clave)
    c = bus()
    try:
        claro = llamar(c, ruta, UD + ".Encrypted", "Unlock",
                       GLib.Variant("(sa{sv})", (clave, SIN_INTERACCION)), "(o)")[0]
    except GLib.Error as e:
        return {"ok": False, "motivo": motivo_error(e)[0]}
    try:
        return {"ok": True, "montaje": montar_bloque(c, claro)}
    except GLib.Error as e:
        return {"ok": True, "montaje": "", "motivo": "Desbloqueado, pero no se pudo montar: " + motivo_error(e)[0]}


def expulsar(drive):
    if drive.startswith("falso:"):
        return falso_expulsar(drive)
    c = bus()
    try:
        objs = objetos(c)
    except GLib.Error as e:
        return {"ok": False, "motivo": motivo_error(e)[0]}
    d = next((x for x in externos(objs) if x["drive"] == drive), None)
    if not d:
        return {"ok": False, "motivo": "El dispositivo ya no está conectado."}
    opc = GLib.Variant("(a{sv})", (SIN_INTERACCION,))
    # 1) desmontar (lo descifrado primero) y cerrar lo cifrado
    for v in d["volumenes"]:
        fs_ruta = v.get("claro") or v["bloque"]
        if v["montaje"]:
            try:
                llamar(c, fs_ruta, UD + ".Filesystem", "Unmount", opc)
            except GLib.Error as e:
                motivo, usan = motivo_error(e, v["montaje"])
                return {"ok": False, "motivo": motivo, "usando": usan}
        if v["cifrado"] and not v["bloqueado"]:
            try:
                llamar(c, v["bloque"], UD + ".Encrypted", "Lock", opc)
            except GLib.Error as e:
                return {"ok": False, "motivo": motivo_error(e)[0]}
    marcar_expulsado(drive)
    # 2) apagarlo (lo más seguro para USB) o expulsar el medio; si no se puede, ya está desmontado
    try:
        if d["puedeApagar"]:
            llamar(c, drive, UD + ".Drive", "PowerOff", opc)
        elif d["expulsable"]:
            llamar(c, drive, UD + ".Drive", "Eject", opc)
    except GLib.Error as e:
        return {"ok": True, "aviso": "Desmontado. No se pudo apagar (" + motivo_error(e)[0] + "), pero ya puedes desconectarlo."}
    return {"ok": True}


def marcar_expulsado(drive):
    ex = {k: v for k, v in leer_json(EXPULSADOS, {}).items() if time.time() - v < 300}
    ex[drive] = time.time()
    escribir_json(EXPULSADOS, ex)


# ---------- USB de mentira (para probar sin hardware) ----------
# falsos.json: [{"drive": "falso:1", "modo": normal|ocupado|cifrado, "montaje": "", "bloqueado": bool}]
def falsos_lista():
    l = []
    for f in leer_json(FALSOS, []):
        tam = 16_000_000_000
        mont = f.get("montaje", "")
        total, usado = espacio(mont) if mont else (0, 0)
        vol = {"bloque": "falso:" + f["drive"][6:] + ":1", "dev": "/dev/prueba1", "etiqueta": "PRUEBA",
               "fs": "vfat", "tamano": tam, "uuid": "falso-" + f["drive"][6:], "auto": True, "montaje": mont,
               "total": tam if mont else 0, "usado": 5_300_000_000 if mont else 0,
               "cifrado": f["modo"] == "cifrado", "bloqueado": f.get("bloqueado", False), "soloLectura": False}
        l.append({"drive": f["drive"], "modelo": "Memoria de prueba", "tamano": tam, "bus": "usb", "extraible": True,
                  "puedeApagar": True, "expulsable": False, "optico": False, "volumenes": [vol],
                  "tipo": "Memoria USB", "nombre": "PRUEBA", "detalle": "Memoria USB (prueba) · 16 GB",
                  "montado": bool(mont), "falso": True})
    return l


def falsos_cambiar(fn):
    fs = leer_json(FALSOS, [])
    fn(fs)
    if fs:
        escribir_json(FALSOS, fs)
    else:
        try:
            os.remove(FALSOS)
        except FileNotFoundError:
            pass


def falso_carpeta(n):
    d = os.path.join(RUN, "prueba-montaje-" + n)
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, "LEEME-prueba.txt"), "w") as f:
        f.write("Memoria USB de prueba (almacenamiento.py simular). No es un dispositivo real.\n")
    return d


def falso_montar(bloque):
    n = bloque.split(":")[1]
    fs = leer_json(FALSOS, [])
    f = next((x for x in fs if x["drive"] == "falso:" + n), None)
    if not f:
        return {"ok": False, "motivo": "El dispositivo ya no está conectado."}
    if f.get("bloqueado"):
        return {"ok": False, "motivo": "Está cifrado: primero escribe su contraseña."}
    d = falso_carpeta(n)
    falsos_cambiar(lambda l: [x.update(montaje=d) for x in l if x["drive"] == f["drive"]])
    return {"ok": True, "montaje": d}


def falso_desbloquear(bloque, clave):
    time.sleep(1)
    if clave != "prueba":
        return {"ok": False, "motivo": "La contraseña no es correcta."}
    n = bloque.split(":")[1]
    falsos_cambiar(lambda l: [x.update(bloqueado=False) for x in l if x["drive"] == "falso:" + n])
    return falso_montar(bloque)


def falso_expulsar(drive):
    time.sleep(1.2)
    f = next((x for x in leer_json(FALSOS, []) if x["drive"] == drive), None)
    if not f:
        return {"ok": False, "motivo": "El dispositivo ya no está conectado."}
    if f["modo"] == "ocupado" and not f.get("yaAvisado"):
        # La primera vez falla como si Dolphin lo tuviera abierto; la segunda deja expulsar
        falsos_cambiar(lambda l: [x.update(yaAvisado=True) for x in l if x["drive"] == drive])
        return {"ok": False, "motivo": "Lo está usando Dolphin. Ciérralo y vuelve a intentarlo.", "usando": ["Dolphin"]}
    marcar_expulsado(drive)
    falsos_cambiar(lambda l: l.__setitem__(slice(None), [x for x in l if x["drive"] != drive]))
    return {"ok": True}


def simular(args):
    if not args:
        sys.exit("simular conectar [normal|ocupado|cifrado] | quitar | limpiar")
    if args[0] == "conectar":
        modo = args[1] if len(args) > 1 else "normal"
        if modo not in ("normal", "ocupado", "cifrado"):
            sys.exit("modo: normal|ocupado|cifrado")
        fs = leer_json(FALSOS, [])
        n = str(max([int(x["drive"][6:]) for x in fs] + [0]) + 1)
        falsos_cambiar(lambda l: l.append({"drive": "falso:" + n, "modo": modo, "montaje": "",
                                            "bloqueado": modo == "cifrado"}))
        return {"ok": True, "drive": "falso:" + n}
    if args[0] == "quitar":            # desenchufar sin expulsar (el último)
        falsos_cambiar(lambda l: l.pop() if l else None)
        return {"ok": True}
    if args[0] == "limpiar":
        falsos_cambiar(lambda l: l.clear())
        for x in os.listdir(RUN) if os.path.isdir(RUN) else []:
            if x.startswith("prueba-montaje-"):
                d = os.path.join(RUN, x)
                for f in os.listdir(d):
                    os.remove(os.path.join(d, f))
                os.rmdir(d)
        return {"ok": True}
    sys.exit("simular conectar [normal|ocupado|cifrado] | quitar | limpiar")


# ---------- vigilar ----------
class Vigia:
    def __init__(self):
        self.c = bus()
        self.previa = None
        self.pendiente = 0
        self.falsos_mtime = None
        os.makedirs(RUN, exist_ok=True)
        self.c.signal_subscribe(UD, None, None, None, None, Gio.DBusSignalFlags.NONE, self.senal)
        GLib.timeout_add(1000, self.mirar_falsos)
        self.revisar()

    def senal(self, *a):
        if self.pendiente:
            GLib.source_remove(self.pendiente)
        self.pendiente = GLib.timeout_add(400, self.revisar)

    def mirar_falsos(self):
        try:
            m = os.stat(FALSOS).st_mtime
        except OSError:
            m = None
        if m != self.falsos_mtime:
            self.falsos_mtime = m
            self.senal()
        return True

    def emitir(self, d):
        print(json.dumps(d, ensure_ascii=False), flush=True)

    def revisar(self):
        self.pendiente = 0
        datos = lista(self.c)
        # Lo nuevo de esta sesión: montarlo (una sola vez por volumen; lo vuelve a hacer si se reconecta)
        vistos = set(leer_json(VISTOS, []))
        presentes = set()
        montados_ahora = []
        for d in datos["externos"]:
            for v in d["volumenes"]:
                clave = v["bloque"] + "|" + v["uuid"]
                presentes.add(clave)
                if clave in vistos:
                    continue
                vistos.add(clave)
                if v["montaje"] or not v["auto"]:
                    continue
                if v["cifrado"] and v["bloqueado"]:
                    self.emitir({"tipo": "cifrado", "drive": d["drive"], "bloque": v["bloque"], "nombre": d["nombre"],
                                 "detalle": d["detalle"]})
                    continue
                r = montar(v.get("claro") or v["bloque"])
                if r.get("ok"):
                    montados_ahora.append((d, r["montaje"]))
                else:
                    self.emitir({"tipo": "noMontado", "drive": d["drive"], "nombre": d["nombre"],
                                 "motivo": r.get("motivo", "")})
        escribir_json(VISTOS, sorted(vistos & presentes))
        if montados_ahora:
            datos = lista(self.c)          # con los montajes nuevos
            for d, m in montados_ahora:
                self.emitir({"tipo": "montado", "drive": d["drive"], "nombre": d["nombre"], "detalle": d["detalle"],
                             "montaje": m})
        # Quitado sin expulsar: estaba montado en la lista anterior, ya no está y nadie lo expulsó
        if self.previa is not None:
            ahora = {d["drive"] for d in datos["externos"]}
            ex = leer_json(EXPULSADOS, {})
            for d in self.previa["externos"]:
                if d["drive"] not in ahora and d["montado"] and time.time() - ex.get(d["drive"], 0) > 60:
                    self.emitir({"tipo": "quitadoSinExpulsar", "drive": d["drive"], "nombre": d["nombre"]})
        self.previa = datos
        self.emitir({"tipo": "lista", "datos": datos})
        return False


def vigilar():
    Vigia()
    GLib.MainLoop().run()


# ---------- main ----------
def main(a):
    if not a:
        sys.exit(__doc__ if __doc__ else "uso: almacenamiento.py lista|vigilar|montar|expulsar|desbloquear|simular")
    o = a[0]
    if o == "lista":
        salir(lista())
    if o == "vigilar":
        vigilar()
        return 0
    if o == "montar" and len(a) == 2:
        r = montar(a[1])
        salir(r, 0 if r["ok"] else 1)
    if o == "expulsar" and len(a) == 2:
        r = expulsar(a[1])
        salir(r, 0 if r["ok"] else 1)
    if o == "desbloquear" and len(a) == 2:
        clave = sys.stdin.readline().rstrip("\n")
        r = desbloquear(a[1], clave)
        del clave
        salir(r, 0 if r["ok"] else 1)
    if o == "simular":
        salir(simular(a[1:]))
    sys.exit("orden desconocida: " + o)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
