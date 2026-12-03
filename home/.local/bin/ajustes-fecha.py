#!/usr/bin/env python3
"""Ajustes → Fecha, hora e idioma. Zona y hora pasan por systemd (timedated): la contraseña la pide el agente polkit del
escritorio (módulo "permisos"), salvo zona y hora automática si está la regla 49-ajustes-fecha.rules. Aquí no hay sudo.

El idioma es POR USUARIO: ~/.config/locale.conf (formato de /etc/locale.conf), sin polkit. Lo leen environment.d
(enlace 50-idioma.conf), /etc/profile.d/locale.sh (consolas) e idioma-sesion.sh, que corre justo antes de niri
(niri.service.d/idioma.conf) porque niri-session copia antes el entorno del login, con el idioma del sistema.

  estado                       JSON: zona, hora automática, idioma y formatos (los del usuario o, sin archivo, los del
                               sistema; y los de la sesión en curso)
  zonas                        JSON: [{id, ciudad, region, desfase}] de `timedatectl list-timezones`
  zona <Region/Ciudad>         timedatectl set-timezone (la valida contra la lista)
  ntp si|no                    timedatectl set-ntp
  hora "AAAA-MM-DD HH:MM"      timedatectl set-time (solo con la hora automática apagada)
  idioma <idioma> <formatos>   p. ej. es_EC.UTF-8 es_EC.UTF-8 → escribe ~/.config/locale.conf, sin contraseña.
                               Solo si falta generar alguno: UN pkexec que activa en /etc/locale.gen los de la app
                               (PREPARAR) más los pedidos y corre locale-gen; así solo pasa una vez.
                               Vale desde el próximo inicio de sesión.
  idioma-sistema               Borra el idioma del usuario: vuelve el de /etc/locale.conf (sin contraseña).
  idioma-simular <dir> <idioma> <formatos>   Lo mismo sobre <dir> (etc/locale.gen y home/), sin root ni locale-gen.

Con un idioma o formato que no sea inglés, LC_NUMERIC queda en C.UTF-8: los números siguen con punto decimal, para que
los scripts (printf, awk, bc) no fallen con la coma.
"""
import datetime
import json
import os
import re
import subprocess
import sys

SOPORTADOS = "/usr/share/i18n/SUPPORTED"
HOME = os.path.expanduser("~")
USUARIO = os.path.join(HOME, ".config/locale.conf")
ENLACE = os.path.join(HOME, ".config/environment.d/50-idioma.conf")
# Los idiomas de los chips de SeccionFecha.qml: se generan todos la primera vez que haga falta generar alguno
PREPARAR = ["es_EC.UTF-8", "es_ES.UTF-8", "es_MX.UTF-8", "en_US.UTF-8", "en_GB.UTF-8", "pt_BR.UTF-8"]


# Los comandos se ejecutan sin traducir: este archivo (y Ajustes) leen su salida y sus errores en inglés.
# Con el sistema en español timedatectl diría "Acceso denegado" y no se reconocería. Lo que ve el usuario
# lo traduce errores_es(). Solo para los hijos: el idioma de este proceso no cambia.
SIN_TRADUCIR = dict(os.environ, LC_ALL="C.UTF-8")


def correr(args, **kw):
    return subprocess.run(args, capture_output=True, text=True, env=SIN_TRADUCIR, **kw)


# Errores de timedatectl en español. Los de permiso se dejan tal cual: Ajustes los reconoce
# ("access denied", "not authorized"…) y dice "no se escribió la contraseña".
def errores_es(t):
    if re.search(r"access denied|not authorized|authentication|dismissed", t, re.I):
        return t
    if re.search(r"automatic time synchronization is enabled", t, re.I):
        return "Apaga primero la hora automática."
    if re.search(r"invalid or not installed time zone", t, re.I):
        return "Esa zona horaria no está instalada."
    if re.search(r"ntp not supported", t, re.I):
        return "Este equipo no tiene el servicio de hora automática (systemd-timesyncd)."
    m = re.search(r"failed to [^:]+:\s*(.+)", t, re.I)
    return "El sistema no aceptó el cambio (%s)." % (m.group(1).strip() if m else t.strip() or "sin detalle")


def sistema(args):
    """Ejecuta un timedatectl que cambia algo; si falla, su error en español por stderr (Ajustes lee la última línea)."""
    r = subprocess.run(args, capture_output=True, text=True, env=SIN_TRADUCIR)
    if r.returncode != 0:
        print(errores_es((r.stderr or r.stdout).strip().splitlines()[-1] if (r.stderr or r.stdout).strip() else ""),
              file=sys.stderr)
    return r.returncode


def timedate():
    r = correr(["timedatectl", "show"])
    d = {}
    for linea in r.stdout.splitlines():
        if "=" in linea:
            k, v = linea.split("=", 1)
            d[k] = v
    return d


def locale_conf(ruta="/etc/locale.conf"):
    d = {}
    try:
        with open(ruta, encoding="utf-8") as f:
            for linea in f:
                m = re.match(r'^\s*([A-Z_]+)=("?)([^"\n]*)\2\s*$', linea)
                if m:
                    d[m.group(1)] = m.group(3)
    except OSError:
        pass
    return d


def generados():
    r = correr(["locale", "-a"])
    # locale -a da "es_EC.utf8"; lo comparamos como "es_EC.UTF-8"
    return sorted({re.sub(r"\.utf8$", ".UTF-8", x.strip()) for x in r.stdout.splitlines() if x.strip()})


def soportados():
    try:
        with open(SOPORTADOS, encoding="utf-8") as f:
            return {l.split()[0] for l in f if l.strip().endswith(" UTF-8")}
    except OSError:
        return set()


def sin_clave(accion):
    # Solo pregunta a polkit (sin --allow-user-interaction no pide nada ni cambia nada)
    try:
        return correr(["pkcheck", "--action-id", accion, "--process", str(os.getpid())], timeout=5).returncode == 0
    except (OSError, subprocess.SubprocessError):
        return False


def desfase(segundos):
    signo = "+" if segundos >= 0 else "−"
    s = abs(int(segundos))
    return "UTC%s%02d:%02d" % (signo, s // 3600, (s % 3600) // 60)


def estado():
    t = timedate()
    usuario = locale_conf(USUARIO)
    sistema = locale_conf()
    conf = usuario if usuario.get("LANG") else sistema
    ahora = datetime.datetime.now().astimezone()
    print(json.dumps({
        "zona": t.get("Timezone", ""),
        "desfase": desfase(ahora.utcoffset().total_seconds()),
        "ntp": t.get("NTP") == "yes",
        "sincronizado": t.get("NTPSynchronized") == "yes",
        "puedeNtp": t.get("CanNTP") == "yes",
        "rtcLocal": t.get("LocalRTC") == "yes",
        "idioma": conf.get("LANG", ""),
        "formatos": conf.get("LC_TIME", conf.get("LANG", "")),
        "sesionIdioma": os.environ.get("LANG", ""),
        "sesionFormatos": os.environ.get("LC_TIME", os.environ.get("LANG", "")),
        "porUsuario": bool(usuario.get("LANG")),
        "zonaSinClave": sin_clave("org.freedesktop.timedate1.set-timezone"),
        "ntpSinClave": sin_clave("org.freedesktop.timedate1.set-ntp"),
        "sistemaIdioma": sistema.get("LANG", ""),
        "generados": generados(),
    }, ensure_ascii=False))


def lista_zonas():
    r = correr(["timedatectl", "list-timezones"])
    return [z.strip() for z in r.stdout.splitlines() if z.strip()]


def zonas():
    from zoneinfo import ZoneInfo
    ahora = datetime.datetime.now(datetime.timezone.utc)
    l = []
    for z in lista_zonas():
        try:
            off = ahora.astimezone(ZoneInfo(z)).utcoffset().total_seconds()
        except Exception:
            continue
        partes = z.split("/")
        l.append({"id": z, "ciudad": partes[-1].replace("_", " "), "region": "/".join(partes[:-1]),
                  "desfase": desfase(off), "seg": int(off)})
    print(json.dumps(l, ensure_ascii=False))


def ingles(loc):
    return loc.startswith("en_") or loc.startswith("C.")


# Lo que corre como root dentro de pkexec: SOLO activa los locales en /etc/locale.gen y corre locale-gen (el idioma
# elegido ya no lo escribe root). Recibe los locales ya validados como argumentos, nunca dentro del texto del script.
# RAIZ y SIMULAR solo los usa idioma-simular.
SCRIPT_ROOT = r'''
set -eu
raiz=${RAIZ:-}
gen="$raiz/etc/locale.gen"
for loc in "$@"; do
    re=$(printf '%s' "$loc" | sed 's/[.]/[.]/g')
    if ! grep -qE "^$re UTF-8[[:space:]]*$" "$gen"; then
        # Descomentar la línea si existe ("#es_EC.UTF-8 UTF-8" o "# es_EC.UTF-8 UTF-8"); si no, añadirla
        if grep -qE "^#[[:space:]]*$re UTF-8[[:space:]]*$" "$gen"; then
            sed -i -E "s/^#[[:space:]]*($re UTF-8)[[:space:]]*$/\1/" "$gen"
        else
            printf '%s UTF-8\n' "$loc" >> "$gen"
        fi
    fi
done
if [ -n "${SIMULAR:-}" ]; then echo "locale-gen"; else locale-gen; fi
'''


def asignaciones(idioma, formatos):
    a = ["LANG=" + idioma]
    for k in ("LC_TIME", "LC_MONETARY", "LC_PAPER", "LC_MEASUREMENT"):
        a.append(k + "=" + formatos)
    # Siempre explícito: si no, mandaría el LC_NUMERIC de /etc/locale.conf
    a.append("LC_NUMERIC=" + (formatos if ingles(idioma) and ingles(formatos) else "C.UTF-8"))
    return a


def escribir_usuario(a, ruta=USUARIO, enlace=ENLACE):
    os.makedirs(os.path.dirname(ruta), exist_ok=True)
    tmp = ruta + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write("# Idioma de este usuario. Lo escribe Ajustes → Fecha, hora e idioma (ajustes-fecha.py).\n"
                "# Vale al volver a iniciar sesión. Sin este archivo se usa el del sistema (/etc/locale.conf).\n")
        f.write("\n".join(a) + "\n")
    os.replace(tmp, ruta)
    # environment.d lee el mismo archivo (enlace relativo: ../locale.conf)
    os.makedirs(os.path.dirname(enlace), exist_ok=True)
    if not os.path.islink(enlace):
        if os.path.exists(enlace):
            sys.exit("%s ya existe y no es el enlace de Ajustes: no lo toco." % enlace)
        os.symlink(os.path.relpath(ruta, os.path.dirname(enlace)), enlace)


def idioma(idioma_, formatos, simular_en=None):
    sop = soportados()
    for loc in (idioma_, formatos):
        if loc not in sop:
            sys.exit("No existe el idioma «%s»." % loc)
    a = asignaciones(idioma_, formatos)
    pedidos = list(dict.fromkeys([idioma_, formatos]))
    hay = generados()
    if simular_en:
        hay = []        # simula que falta todo
    if any(l not in hay for l in pedidos):
        lista = list(dict.fromkeys(PREPARAR + pedidos))
        lista = [l for l in lista if l in sop]
        if simular_en:
            env = dict(os.environ, RAIZ=simular_en, SIMULAR="1")
            r = subprocess.run(["sh", "-c", SCRIPT_ROOT, "sh"] + lista, env=env)
        else:
            r = subprocess.run(["pkexec", "/bin/sh", "-c", SCRIPT_ROOT, "sh"] + lista, env=SIN_TRADUCIR)
        if r.returncode != 0:
            sys.exit(r.returncode)
        if not simular_en:
            hay = generados()
            if any(l not in hay for l in pedidos):
                sys.exit("No se pudo preparar el idioma.")
    if simular_en:
        escribir_usuario(a, os.path.join(simular_en, "home/.config/locale.conf"),
                         os.path.join(simular_en, "home/.config/environment.d/50-idioma.conf"))
    else:
        escribir_usuario(a)


def idioma_sistema():
    for ruta in (ENLACE, USUARIO):
        if ruta == ENLACE and not os.path.islink(ruta):
            continue
        try:
            os.remove(ruta)
        except FileNotFoundError:
            pass


def main():
    a = sys.argv[1:]
    if not a:
        sys.exit(__doc__)
    if a[0] == "estado":
        estado()
    elif a[0] == "zonas":
        zonas()
    elif a[0] == "zona" and len(a) == 2:
        if a[1] not in lista_zonas():
            sys.exit("Zona horaria desconocida: %s" % a[1])
        sys.exit(sistema(["timedatectl", "set-timezone", a[1]]))
    elif a[0] == "ntp" and len(a) == 2 and a[1] in ("si", "no"):
        sys.exit(sistema(["timedatectl", "set-ntp", "true" if a[1] == "si" else "false"]))
    elif a[0] == "hora" and len(a) == 2:
        if not re.fullmatch(r"\d{4}-\d{2}-\d{2} \d{2}:\d{2}(:\d{2})?", a[1]):
            sys.exit("Escribe la fecha como AAAA-MM-DD HH:MM")
        try:
            datetime.datetime.strptime(a[1][:16], "%Y-%m-%d %H:%M")
        except ValueError:
            sys.exit("Esa fecha no existe.")
        if timedate().get("NTP") == "yes":
            sys.exit("Apaga primero la hora automática.")
        sys.exit(sistema(["timedatectl", "set-time", a[1]]))
    elif a[0] == "idioma" and len(a) == 3:
        idioma(a[1], a[2])
    elif a[0] == "idioma-sistema" and len(a) == 1:
        idioma_sistema()
    elif a[0] == "idioma-simular" and len(a) == 4:
        idioma(a[2], a[3], simular_en=a[1])
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
