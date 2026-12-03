#!/usr/bin/env python3
# teclado-rgb.py — luz del teclado RGB de los portátiles ASUS (asus-wmi, una sola zona) con los colores del escritorio.
#
#   teclado-rgb.py aplicar ['<json>']   pone el color según Ajustes (sin json: lee ajustes.json)
#   teclado-rgb.py info                 JSON: si hay teclado RGB, si hay permiso, brillo, colores
#   teclado-rgb.py brillo <0-3>         brillo por UPower (no necesita permiso especial)
#   teclado-rgb.py color-de <#hex>      el color que saldría en el teclado al seguir ese color del fondo
#   teclado-rgb.py regla                la regla udev para tu usuario (Ajustes: «… regla | sudo tee /etc/udev/rules.d/…»)
#
# Claves de ajustes.json (valores de fábrica también en Catalogo.qml):
#   teclado.luz.modo       "fondo" (color principal de matugen) | "fijo" | "apagada"
#   teclado.luz.color      "#rrggbb" para el modo fijo
#   teclado.luz.efecto     "fijo" | "respirar"
#   teclado.luz.velocidad  0 lenta | 1 normal | 2 rápida (solo al respirar)
#
# Escribe en /sys/class/leds/asus::kbd_backlight/kbd_rgb_mode, que es de root: la regla udev
# 90-teclado-rgb.rules hace dueño al usuario. Siempre con cmd 0 (no guarda en la BIOS: no gasta su memoria);
# el color dura hasta reiniciar y aguanta la suspensión (probado el 2026-12-03). Lo vuelve a poner
# aplicar-colores-apps.sh, que corre al iniciar sesión (wallpaper.sh) y en cada cambio de colores.
# Registro: $XDG_RUNTIME_DIR/teclado-rgb.log
import colorsys, fcntl, json, os, re, subprocess, sys, time

LED = "/sys/class/leds/asus::kbd_backlight"
MODO_RGB = LED + "/kbd_rgb_mode"
HOME = os.path.expanduser("~")
AJUSTES = HOME + "/.config/quickshell/ajustes/ajustes.json"
COLORES = HOME + "/.config/quickshell/hola/Colors.qml"
RUN = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"
LOG = RUN + "/teclado-rgb.log"
ULTIMO = RUN + "/teclado-rgb.ultimo"            # lo último escrito en esta sesión (para no repetirlo)
ESTADO = HOME + "/.local/state/teclado-rgb/estado.json"   # brillo de antes de apagar

FABRICA = {"teclado.luz.modo": "fondo", "teclado.luz.color": "#ff5ad2",
           "teclado.luz.efecto": "fijo", "teclado.luz.velocidad": 1}
UPOWER = ["gdbus", "call", "--system", "--dest", "org.freedesktop.UPower",
          "--object-path", "/org/freedesktop/UPower/KbdBacklight", "--method"]


def log(texto):
    try:
        with open(LOG, "a", encoding="utf-8") as f:
            f.write(time.strftime("%F %T ") + texto + "\n")
    except OSError:
        pass


def hex_a_rgb(h):
    m = re.fullmatch(r"#?([0-9a-fA-F]{6})", str(h).strip())
    if not m:
        return None
    v = m.group(1)
    return tuple(int(v[i:i + 2], 16) for i in (0, 2, 4))


def rgb_a_hex(c):
    return "#%02x%02x%02x" % c


def para_led(c):
    """Color del fondo → color que se ve bien en el LED: mismo tono, saturación mínima 0,65 y brillo máximo.
    Los LED no muestran tonos pastel ni oscuros (#ecb6de se vería casi blanco). Casi gris → blanco.
    La misma cuenta está en SeccionEntrada.qml (vista previa)."""
    h, s, v = colorsys.rgb_to_hsv(*(x / 255 for x in c))
    if s < 0.08:
        return (255, 255, 255)
    r, g, b = colorsys.hsv_to_rgb(h, max(s, 0.65), 1.0)
    return tuple(max(0, min(255, round(x * 255))) for x in (r, g, b))


def primary():
    try:
        with open(COLORES, encoding="utf-8") as f:
            m = re.search(r'property color primary:\s*"(#[0-9a-fA-F]{6})"', f.read())
        return hex_a_rgb(m.group(1)) if m else None
    except OSError:
        return None


def leer_ajustes(arg=None):
    d = {}
    try:
        if arg is not None:
            d = json.loads(arg)
        else:
            with open(AJUSTES, encoding="utf-8") as f:
                d = json.load(f)
    except (OSError, ValueError):
        d = {}
    if not isinstance(d, dict):
        d = {}
    return {k: d.get(k, v) for k, v in FABRICA.items()}


def brillo_actual():
    try:
        r = subprocess.run(UPOWER + ["org.freedesktop.UPower.KbdBacklight.GetBrightness"],
                           capture_output=True, text=True, timeout=3)
        m = re.search(r"\((-?\d+),\)", r.stdout)
        return int(m.group(1)) if m else None
    except (OSError, subprocess.SubprocessError):
        return None


def brillo_max():
    try:
        r = subprocess.run(UPOWER + ["org.freedesktop.UPower.KbdBacklight.GetMaxBrightness"],
                           capture_output=True, text=True, timeout=3)
        m = re.search(r"\((-?\d+),\)", r.stdout)
        return int(m.group(1)) if m else None
    except (OSError, subprocess.SubprocessError):
        return None


def poner_brillo(n):
    mx = brillo_max()
    if mx is None:
        log("brillo: UPower no responde")
        return False
    n = max(0, min(mx, int(n)))
    r = subprocess.run(UPOWER + ["org.freedesktop.UPower.KbdBacklight.SetBrightness", str(n)],
                       capture_output=True, text=True, timeout=3)
    if r.returncode != 0:
        log("brillo: " + (r.stderr.strip() or "error"))
        return False
    return True


def leer_estado():
    try:
        with open(ESTADO, encoding="utf-8") as f:
            d = json.load(f)
        return d if isinstance(d, dict) else {}
    except (OSError, ValueError):
        return {}


def guardar_estado(d):
    os.makedirs(os.path.dirname(ESTADO), exist_ok=True)
    tmp = ESTADO + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(d, f)
    os.replace(tmp, ESTADO)


def color_elegido(a):
    """(r, g, b) que debe llevar el teclado, o None si no se puede saber."""
    if a["teclado.luz.modo"] == "fijo":
        return hex_a_rgb(a["teclado.luz.color"]) or hex_a_rgb(FABRICA["teclado.luz.color"])
    p = primary()
    return para_led(p) if p else None


def aplicar(arg=None):
    a = leer_ajustes(arg)
    modo = a["teclado.luz.modo"]
    if modo not in ("fondo", "fijo", "apagada"):
        modo = "fondo"
    est = leer_estado()

    # Apagada = brillo 0 (guarda el de antes). Al salir de apagada, lo devuelve.
    if modo == "apagada":
        if est.get("modo") != "apagada":
            b = brillo_actual()
            if b:
                est["brillo"] = b
            poner_brillo(0)
        est["modo"] = "apagada"
        guardar_estado(est)
        log("apagada")
        return 0
    if est.get("modo") == "apagada":
        poner_brillo(est.get("brillo") or 2)
    est["modo"] = modo
    guardar_estado(est)

    if not os.path.exists(MODO_RGB):
        log("este equipo no tiene " + MODO_RGB)
        return 0
    if not os.access(MODO_RGB, os.W_OK):
        log("sin permiso para " + MODO_RGB + " (falta la regla udev 90-teclado-rgb.rules)")
        return 0
    c = color_elegido(a)
    if c is None:
        log("no pude leer el color principal de " + COLORES)
        return 1
    efecto = 1 if a["teclado.luz.efecto"] == "respirar" else 0
    try:
        vel = int(a["teclado.luz.velocidad"])
    except (TypeError, ValueError):
        vel = 1
    vel = vel if vel in (0, 1, 2) else 1
    # cmd 0 = solo ahora (1 guardaría en la BIOS). r, g, b entre 0 y 255: el kernel no los comprueba.
    linea = "0 %d %d %d %d %d\n" % (efecto, c[0], c[1], c[2], vel)
    try:
        with open(ULTIMO, encoding="utf-8") as f:
            if f.read() == linea:
                return 0
    except OSError:
        pass
    try:
        with open(MODO_RGB, "w") as f:
            f.write(linea)
    except OSError as e:
        log("no pude escribir: %s" % e)
        return 1
    with open(ULTIMO, "w", encoding="utf-8") as f:
        f.write(linea)
    log("%s %s %s%s" % (modo, rgb_a_hex(c), "respirar" if efecto else "fijo",
                        " vel %d" % vel if efecto else ""))
    return 0


# Igual que udev/90-teclado-rgb.rules.in del repo (la que instala install.sh): si cambias una, cambia la otra.
REGLA = """# Ajustes → Teclado → Luz del teclado (niri-kde): deja que @USUARIO@ cambie el color del teclado RGB de los
# portátiles ASUS (driver asus-wmi) sin contraseña. Solo cambia el dueño de kbd_rgb_mode (escritura, 0200);
# el brillo ya lo da UPower sin esta regla. Quitarla: sudo rm /etc/udev/rules.d/90-teclado-rgb.rules
ACTION=="add|change", SUBSYSTEM=="leds", KERNEL=="asus::kbd_backlight", TEST=="kbd_rgb_mode", RUN+="/usr/bin/chown @USUARIO@ /sys%p/kbd_rgb_mode"
"""


def regla():
    import pwd
    usuario = pwd.getpwuid(os.getuid()).pw_name
    if not re.fullmatch(r"[a-z_][a-z0-9_-]*\$?", usuario):
        print("nombre de usuario raro, no genero la regla: " + usuario, file=sys.stderr)
        return 1
    sys.stdout.write(REGLA.replace("@USUARIO@", usuario))
    return 0


def info():
    p = primary()
    d = {
        "rgb": os.path.exists(MODO_RGB),
        "permiso": os.access(MODO_RGB, os.W_OK),
        "brillo": brillo_actual(),
        "max": brillo_max(),
        "fondo": rgb_a_hex(p) if p else None,
        "colorFondo": rgb_a_hex(para_led(p)) if p else None,
    }
    print(json.dumps(d))
    return 0


def main(argv):
    if len(argv) < 2:
        print(__doc__ if __doc__ else "uso: teclado-rgb.py aplicar|info|brillo|color-de", file=sys.stderr)
        return 2
    orden = argv[1]
    if orden == "info":
        return info()
    if orden == "regla":
        return regla()
    if orden == "color-de" and len(argv) == 3:
        c = hex_a_rgb(argv[2])
        if not c:
            return 2
        print(rgb_a_hex(para_led(c)))
        return 0
    # Las que cambian algo, de una en una (Ajustes y matugen pueden coincidir)
    with open(RUN + "/teclado-rgb.lock", "w") as cerrojo:
        fcntl.flock(cerrojo, fcntl.LOCK_EX)
        if orden == "aplicar":
            return aplicar(argv[2] if len(argv) > 2 else None)
        if orden == "brillo" and len(argv) == 3 and argv[2].isdigit():
            return 0 if poner_brillo(int(argv[2])) else 1
    print("uso: teclado-rgb.py aplicar ['<json>'] | info | brillo <n> | color-de <#hex> | regla", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
