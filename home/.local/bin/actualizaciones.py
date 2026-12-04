#!/usr/bin/env python3
# actualizaciones.py — actualizaciones del sistema para la barra (hola → panel de estado → Actualizaciones).
#
#   actualizaciones.py revisar [--sin-noticias]   busca actualizaciones (pacman, AUR si hay yay/paru, firmware,
#                                                 noticias de Arch) y las guarda en ~/.cache/actualizaciones/revision.json
#   actualizaciones.py estado                     JSON con la revisión, el trabajo en curso y si hay que reiniciar
#   actualizaciones.py iniciar sistema|firmware [--simular[=ok|cancelar|error]]
#                                                 lanza la actualización en un proceso aparte (sobrevive a cerrar el
#                                                 panel y a reiniciar la barra) y vuelve enseguida
#   actualizaciones.py olvidar-reinicio           quita el aviso de reiniciar (para pruebas)
#
# La actualización: pkexec (contraseña en el diálogo del módulo permisos) → systemd-inhibit (no se suspende,
# apaga ni duerme con la tapa mientras dura) → pacman -Syu --noconfirm. Todo va a un registro en
# ~/.local/state/actualizaciones/registros/ (se guardan los 10 últimos). Si cambia el kernel, nvidia o systemd,
# avisa al terminar que hay que reiniciar (y lo recuerda hasta el siguiente arranque).
# El AUR se cuenta (yay -Qua / paru -Qua) pero no se actualiza aquí: se hace aparte con el propio helper.
#
# Regla del escritorio: todo comando cuya salida se lee va con LC_ALL=C.UTF-8 (el sistema está en español).
import fcntl, json, os, re, shutil, subprocess, sys, time
import xml.etree.ElementTree as ET
from email.utils import parsedate_to_datetime
from datetime import datetime, timezone

HOME = os.path.expanduser("~")
RUN = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "actualizaciones")
CACHE = os.path.join(HOME, ".cache/actualizaciones")
REVISION = os.path.join(CACHE, "revision.json")
ESTADO_DIR = os.path.join(HOME, ".local/state/actualizaciones")
REGISTROS = os.path.join(ESTADO_DIR, "registros")
REINICIO = os.path.join(ESTADO_DIR, "reiniciar.json")
TRABAJO = os.path.join(RUN, "trabajo.json")
SIN_TRADUCIR = dict(os.environ, LC_ALL="C.UTF-8")
NOTICIAS_URL = "https://archlinux.org/feeds/news/"
GUARDAR_REGISTROS = 10


# ---------- utilidades ----------
def escribir_json(ruta, d):
    os.makedirs(os.path.dirname(ruta), exist_ok=True)
    tmp = ruta + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(d, f, ensure_ascii=False)
    os.replace(tmp, ruta)


def leer_json(ruta, defecto=None):
    try:
        with open(ruta, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return defecto


def correr(args, timeout=120):
    try:
        return subprocess.run(args, capture_output=True, text=True, env=SIN_TRADUCIR, timeout=timeout)
    except (OSError, subprocess.SubprocessError) as e:
        return subprocess.CompletedProcess(args, 1, "", str(e))


def boot_id():
    try:
        with open("/proc/sys/kernel/random/boot_id") as f:
            return f.read().strip()
    except OSError:
        return ""


def avisar(titulo, texto, urgente=False):
    # Destino: la página del panel (Avisos.qml entiende la pista x-hola-destino)
    args = ["notify-send", "-a", "Actualizaciones", "-i", "system-software-update",
            "-h", "string:x-hola-destino:pagina:actualizaciones"]
    if urgente:
        args += ["-u", "critical"]
    try:
        subprocess.run(args + ["--", titulo, texto], timeout=10)
    except (OSError, subprocess.SubprocessError):
        pass


def trabajando():
    """True si hay una actualización en marcha (su proceso tiene el cerrojo)."""
    os.makedirs(RUN, exist_ok=True)
    with open(os.path.join(RUN, "trabajo.lock"), "a") as f:
        try:
            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
            fcntl.flock(f, fcntl.LOCK_UN)
            return False
        except OSError:
            return True


# Paquetes que piden reiniciar: el kernel (no linux-firmware, linux-headers ni linux-api-headers), nvidia y systemd
KERNELS = {"linux", "linux-lts", "linux-zen", "linux-hardened", "linux-rt", "linux-rt-lts"}


def pide_reinicio(nombre):
    return nombre in KERNELS or nombre.startswith("nvidia") or nombre.startswith("systemd")


# ---------- revisar ----------
def ultima_actualizacion():
    """Fecha (UTC) de la última actualización completa, según /var/log/pacman.log."""
    # Cuenta solo las que llegaron a terminar: un "pacman -Syu" cancelado en la pregunta no vale
    ultima, empezada = None, None
    try:
        with open("/var/log/pacman.log", encoding="utf-8", errors="replace") as f:
            for linea in f:
                if "starting full system upgrade" in linea:
                    empezada = linea
                elif "[ALPM] transaction completed" in linea and empezada:
                    ultima, empezada = empezada, None
    except OSError:
        return None
    m = re.match(r"\[(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})([+-]\d{4})\]", ultima or "")
    if not m:
        return None
    try:
        return datetime.strptime(m.group(1) + m.group(2), "%Y-%m-%dT%H:%M:%S%z").astimezone(timezone.utc)
    except ValueError:
        return None


def noticias(desde):
    """Noticias de archlinux.org posteriores a la última actualización (suelen pedir intervención manual)."""
    r = correr(["curl", "-sS", "--fail", "--max-time", "12", NOTICIAS_URL], timeout=20)
    if r.returncode != 0:
        return None
    try:
        raiz = ET.fromstring(r.stdout)
    except ET.ParseError:
        return None
    lista = []
    for item in raiz.iter("item"):
        try:
            fecha = parsedate_to_datetime(item.findtext("pubDate") or "")
        except (TypeError, ValueError):
            continue
        if desde and fecha <= desde:
            continue
        lista.append({"titulo": (item.findtext("title") or "").strip(),
                      "enlace": (item.findtext("link") or "").strip(),
                      "fecha": fecha.astimezone().strftime("%Y-%m-%d")})
    return lista[:5]


def revisar(con_noticias=True):
    if trabajando():
        return leer_json(REVISION, {})
    os.makedirs(RUN, exist_ok=True)
    cerrojo = open(os.path.join(RUN, "revisar.lock"), "a")
    try:
        fcntl.flock(cerrojo, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return leer_json(REVISION, {})     # ya hay otra revisión en marcha

    d = {"fecha": int(time.time()), "error": ""}
    # pacman: checkupdates usa una copia de la base de datos (no bloquea pacman). 0 = hay, 2 = no hay, otro = error
    r = correr(["checkupdates"], timeout=180)
    paquetes = []
    if r.returncode in (0, 2):
        for linea in r.stdout.splitlines():
            m = re.match(r"^(\S+) (\S+) -> (\S+)$", linea.strip())
            if m:
                paquetes.append({"n": m.group(1), "de": m.group(2), "a": m.group(3)})
    else:
        err = (r.stderr.strip().splitlines() or [""])[-1]
        d["error"] = "No se pudo consultar los repositorios. ¿Hay internet?" + (" (" + err + ")" if err else "")
    d["pacman"] = paquetes
    d["reiniciaran"] = [p["n"] for p in paquetes if pide_reinicio(p["n"])]

    # AUR: solo se cuenta. Sin yay/paru, se dice cuántos paquetes vienen de fuera de los repositorios.
    fuera = [x for x in correr(["pacman", "-Qmq"]).stdout.split() if x]
    aur = {"helper": "", "lista": [], "fuera": len(fuera)}
    for h in ("yay", "paru"):
        if shutil.which(h):
            aur["helper"] = h
            ra = correr([h, "-Qua"], timeout=120)
            for linea in ra.stdout.splitlines():
                m = re.match(r"^(\S+) (\S+) -> (\S+)", linea.strip())
                if m:
                    aur["lista"].append({"n": m.group(1), "de": m.group(2), "a": m.group(3)})
            break
    d["aur"] = aur

    # Firmware (fwupd): la lista ya la refresca fwupd-refresh.timer
    firmware = []
    if shutil.which("fwupdmgr"):
        rf = correr(["fwupdmgr", "get-updates", "--json"], timeout=60)
        try:
            for dev in json.loads(rf.stdout or "{}").get("Devices", []):
                rel = (dev.get("Releases") or [{}])[0]
                firmware.append({"n": dev.get("Name", "?"), "de": dev.get("Version", ""), "a": rel.get("Version", "")})
        except (ValueError, AttributeError):
            pass
    d["firmware"] = firmware

    # Noticias de Arch desde la última actualización (si falla la red, se conservan las de antes)
    ultima = ultima_actualizacion()
    d["ultima"] = ultima.astimezone().strftime("%Y-%m-%d %H:%M") if ultima else ""
    previa = leer_json(REVISION, {}) or {}
    n = noticias(ultima) if con_noticias else None
    d["noticias"] = n if n is not None else previa.get("noticias", [])

    escribir_json(REVISION, d)
    return d


# ---------- estado ----------
def estado():
    rev = leer_json(REVISION, {}) or {}
    trab = leer_json(TRABAJO, {}) or {}
    if trab.get("estado") in ("clave", "corriendo") and not trabajando():
        # El proceso murió sin terminar (p. ej. se cerró la sesión): se muestra como fallo
        trab["estado"] = "fallo"
        trab["mensaje"] = "La actualización se interrumpió. Revisa el registro antes de volver a intentarlo."
    rei = leer_json(REINICIO, {}) or {}
    if rei.get("boot") != boot_id():
        rei = {}                       # ya se reinició
    print(json.dumps({"revision": rev, "trabajo": trab, "reiniciar": rei.get("paquetes", []),
                      "reinicioSimulado": bool(rei.get("simulado"))}, ensure_ascii=False))


# ---------- el trabajo (proceso aparte) ----------
FASES = [
    (":: Synchronizing package databases", "Descargando la lista de paquetes", 2),
    (":: Starting full system upgrade", "Calculando qué actualizar", 5),
    (":: Retrieving packages", "Descargando paquetes", 6),
    ("checking keyring", "Comprobando las firmas", 42),
    ("checking package integrity", "Comprobando los paquetes", 43),
    ("loading package files", "Comprobando los paquetes", 44),
    ("checking for file conflicts", "Comprobando conflictos", 44),
    ("checking available disk space", "Comprobando el espacio libre", 45),
    (":: Processing package changes", "Instalando", 45),
    (":: Running pre-transaction hooks", "Preparando la instalación", 45),
    (":: Running post-transaction hooks", "Últimos ajustes", 95),
]
VERBOS = {"upgrading": "Actualizando", "installing": "Instalando", "reinstalling": "Reinstalando",
          "removing": "Quitando", "downgrading": "Volviendo a la versión anterior de"}
ERRORES = [
    (r"unable to lock database", "Otro programa está usando pacman. Espera a que termine e inténtalo otra vez."),
    (r"failed to synchronize|failed retrieving file|failed to retrieve some files|could not resolve host",
     "No se pudieron descargar los paquetes. Revisa la conexión a internet."),
    (r"conflicting files|exists in filesystem", "Hay archivos en conflicto: hace falta resolverlo a mano (mira el registro)."),
    (r"could not satisfy dependencies|unable to satisfy dependency|breaks dependency",
     "Hay dependencias que no se pueden resolver: hace falta resolverlo a mano (mira el registro)."),
    (r"invalid or corrupted package|signature .* is (unknown trust|invalid)|PGP signature",
     "Un paquete no pasó la comprobación de firmas. Suele arreglarse actualizando primero archlinux-keyring."),
    (r"not enough free disk space|No space left", "No hay espacio libre suficiente en el disco."),
]


def traducir_error(lineas):
    texto = "\n".join(lineas)
    for patron, msg in ERRORES:
        if re.search(patron, texto, re.I):
            return msg
    err = [l for l in lineas if l.lower().startswith("error:")]
    return "pacman se detuvo con un error" + (": " + err[-1][6:].strip() if err else ".")


def versiones():
    v = {}
    for linea in correr(["pacman", "-Q"]).stdout.splitlines():
        p = linea.split()
        if len(p) == 2:
            v[p[0]] = p[1]
    return v


def nuevo_registro(tipo):
    os.makedirs(REGISTROS, exist_ok=True)
    viejos = sorted(f for f in os.listdir(REGISTROS) if f.endswith(".log"))
    for f in viejos[:-(GUARDAR_REGISTROS - 1)] if len(viejos) >= GUARDAR_REGISTROS else []:
        try:
            os.remove(os.path.join(REGISTROS, f))
        except OSError:
            pass
    return os.path.join(REGISTROS, time.strftime("%Y-%m-%d-%H%M%S-") + tipo + ".log")


def trabajo(tipo, simular):
    os.makedirs(RUN, exist_ok=True)
    cerrojo = open(os.path.join(RUN, "trabajo.lock"), "a")
    try:
        fcntl.flock(cerrojo, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return 0                                    # ya hay una en marcha: no se lanza otra

    registro = nuevo_registro(tipo)
    est = {"estado": "clave", "tipo": tipo, "inicio": int(time.time()), "fin": 0, "fase": "Esperando la contraseña",
           "progreso": 0, "hecho": 0, "total": 0, "paquete": "", "ultimas": [], "mensaje": "", "registro": registro,
           "simulado": bool(simular)}
    escribir_json(TRABAJO, est)

    def fallo(msg):
        est.update(estado="fallo", mensaje=msg, fin=int(time.time()))
        escribir_json(TRABAJO, est)

    if tipo == "sistema" and not simular and os.path.exists("/var/lib/pacman/db.lck"):
        fallo("Otro programa está usando pacman (existe /var/lib/pacman/db.lck). Espera a que termine.")
        return 1

    antes = versiones()
    yo = os.path.abspath(__file__)
    if simular:
        cmd = [sys.executable, "-I", yo, "_falso", tipo, simular]
    elif tipo == "sistema":
        # Root: systemd-inhibit puede bloquear siempre; LC_ALL para leer la salida en inglés
        cmd = ["pkexec", "/usr/bin/systemd-inhibit", "--what=shutdown:sleep:idle:handle-lid-switch",
               "--who=Actualizaciones", "--why=Actualizando el sistema", "--mode=block",
               "/usr/bin/env", "LC_ALL=C.UTF-8", "/usr/bin/pacman", "-Syu", "--noconfirm", "--noprogressbar",
               "--color", "never"]
    else:
        # fwupd pide su propia contraseña por polkit; no reinicia solo
        cmd = ["systemd-inhibit", "--what=shutdown:sleep:idle:handle-lid-switch", "--who=Actualizaciones",
               "--why=Actualizando el firmware", "--mode=block",
               "fwupdmgr", "update", "--assume-yes", "--no-reboot-check"]

    ultimo_guardado = 0.0
    ultimas = []
    pidio_reinicio_fw = False
    with open(registro, "w", encoding="utf-8") as log:
        log.write("# %s · %s\n# %s\n" % (time.strftime("%F %T"), tipo, " ".join(cmd)))
        log.flush()
        try:
            p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                                 bufsize=1, env=SIN_TRADUCIR, errors="replace")
        except OSError as e:
            fallo("No se pudo empezar: %s" % e)
            return 1
        for linea in p.stdout:
            log.write(linea)
            log.flush()
            l = linea.rstrip("\n")
            s = l.strip()
            if not s:
                continue
            if est["estado"] == "clave":
                est["estado"] = "corriendo"
                est["fase"] = "Empezando"
            ultimas = (ultimas + [s])[-6:]
            est["ultimas"] = ultimas
            for marca, fase, pct in FASES:
                if s.startswith(marca) or s.startswith(":: " + marca):
                    est["fase"], est["progreso"], est["hecho"], est["paquete"] = fase, max(est["progreso"], pct), 0, ""
            m = re.match(r"^Packages \((\d+)\)", s)
            if m:
                est["total"] = int(m.group(1))
            if re.search(r"there is nothing to do", s):
                est["mensaje"] = "No había nada que actualizar."
            # Descargas (sin terminal, pacman escribe " paquete downloading...")
            m = re.match(r"^(\S+) downloading\.\.\.$", s)
            if m and est["total"]:
                est["hecho"] += 1
                est["paquete"] = m.group(1)
                est["progreso"] = max(est["progreso"], 6 + int(36 * min(1, est["hecho"] / est["total"])))
            # Instalación y ganchos: "( 3/334) upgrading mesa"
            m = re.match(r"^\(\s*(\d+)/\s*(\d+)\)\s+(.*)$", s)
            if m:
                n, tot, resto = int(m.group(1)), int(m.group(2)), m.group(3)
                partes = resto.split()
                if partes and partes[0] in VERBOS and len(partes) > 1:
                    est["hecho"], est["total"] = n, tot
                    est["paquete"] = VERBOS[partes[0]] + " " + partes[1]
                    est["progreso"] = max(est["progreso"], 45 + int(50 * n / max(1, tot)))
                elif est["fase"] == "Últimos ajustes":
                    # Los ganchos (initramfs, módulos…): solo el paso, sin su nombre en inglés
                    est["paquete"] = "Paso %d de %d" % (n, tot)
                    est["progreso"] = max(est["progreso"], 95 + int(5 * n / max(1, tot)))
            if tipo == "firmware" and re.search(r"reboot|restart", s, re.I):
                pidio_reinicio_fw = True
            ahora = time.monotonic()
            if ahora - ultimo_guardado > 0.3:
                escribir_json(TRABAJO, est)
                ultimo_guardado = ahora
        rc = p.wait()
        log.write("# fin: código %d · %s\n" % (rc, time.strftime("%F %T")))

    # Qué cambió de verdad (también si falló a medias)
    despues = versiones() if not simular else falso_despues(antes, simular)
    cambiados = sorted(n for n in despues if antes.get(n) != despues[n])
    reiniciar = [n for n in cambiados if pide_reinicio(n)]
    if not simular and tipo == "sistema" and not os.path.isdir("/usr/lib/modules/" + os.uname().release):
        if "linux" not in reiniciar:
            reiniciar.append("linux")          # el kernel que corre ya no está instalado
    if pidio_reinicio_fw:
        reiniciar.append("firmware")
    if reiniciar:
        previo = leer_json(REINICIO, {}) or {}
        lista = previo.get("paquetes", []) if previo.get("boot") == boot_id() else []
        escribir_json(REINICIO, {"boot": boot_id(), "paquetes": sorted(set(lista + reiniciar)),
                                 "simulado": bool(simular)})

    prueba = "(prueba) " if simular else ""
    est["fin"] = int(time.time())
    est["cambiados"] = len(cambiados)
    if rc == 0:
        est["estado"], est["progreso"], est["fase"], est["paquete"] = "terminado", 100, "Terminado", ""
        if not est["mensaje"]:
            est["mensaje"] = ("Se actualizaron %d paquetes." % len(cambiados)) if tipo == "sistema" else "Firmware actualizado."
        if tipo == "firmware" and rc == 0 and "nothing to do" in " ".join(ultimas).lower():
            est["mensaje"] = "El firmware ya estaba al día."
    elif rc in (126, 127) and not cambiados:      # pkexec: contraseña cancelada o rechazada
        est["estado"], est["mensaje"] = "cancelado", "No se escribió la contraseña: no se actualizó nada."
    elif tipo == "firmware" and rc == 2:
        est["estado"], est["progreso"], est["mensaje"] = "terminado", 100, "El firmware ya estaba al día."
    else:
        est["estado"] = "fallo"
        try:
            with open(registro, encoding="utf-8", errors="replace") as f:
                cola = f.read().splitlines()[-40:]
        except OSError:
            cola = ultimas
        est["mensaje"] = traducir_error(cola)
        if cambiados:
            est["mensaje"] += " Se llegaron a actualizar %d paquetes: no apagues sin revisarlo." % len(cambiados)
    escribir_json(TRABAJO, est)

    if est["estado"] == "terminado" and reiniciar:
        avisar(prueba + "Actualización terminada: reinicia",
               "Se actualizó %s. Reinicia el equipo para empezar a usarlo." % ", ".join(reiniciar), urgente=True)
    elif est["estado"] == "terminado":
        avisar(prueba + "Sistema al día", est["mensaje"])
    elif est["estado"] == "fallo":
        avisar(prueba + "La actualización no terminó", est["mensaje"]
               + (" Reinicia cuando lo hayas revisado: se actualizó %s." % ", ".join(reiniciar) if reiniciar else ""),
               urgente=True)
    if not simular:
        revisar()
    return 0


def lanzar(tipo, simular):
    """Arranca el trabajo en su propia sesión, sin heredar nada de la barra, y vuelve enseguida."""
    os.makedirs(RUN, exist_ok=True)
    if trabajando():
        print("ya hay una actualización en marcha", file=sys.stderr)
        return 1
    args = [sys.executable, "-I", os.path.abspath(__file__), "_trabajo", tipo] + ([simular] if simular else [])
    subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                     start_new_session=True, close_fds=True, cwd=HOME)
    return 0


# ---------- simulación (para probar la interfaz sin tocar el sistema) ----------
FALSOS = [("linux", "7.2.14.arch1-1", "7.3.6.arch1-2"), ("nvidia-open", "615.78.08-4", "620.73.04-3"),
          ("systemd", "262.1-1", "262.2-1"), ("mesa", "1:26.2.6-1", "1:26.3.1-3"),
          ("bluez", "5.87-2", "5.88-1"), ("btop", "1.4.7-1", "1.4.8-1")]


def falso_despues(antes, modo):
    d = dict(antes)
    if modo in ("ok", "error"):
        for n, _, a in (FALSOS if modo == "ok" else FALSOS[:2]):
            d[n] = a
    return d


def falso(tipo, modo):
    p = lambda t, pausa=0.25: (print(t, flush=True), time.sleep(pausa))
    time.sleep(2.5)                            # «escribiendo la contraseña»
    if modo == "cancelar":
        sys.exit(126)
    p(":: Synchronizing package databases...", 0.8)
    p(" core downloading...")
    p(" extra downloading...")
    p(":: Starting full system upgrade...", 0.8)
    p("resolving dependencies...")
    p("")
    p("Packages (%d) %s" % (len(FALSOS), "  ".join("%s-%s" % (n, a) for n, _, a in FALSOS)))
    p("Total Download Size:   512.00 MiB")
    p(":: Proceed with installation? [Y/n] ")
    p(":: Retrieving packages...")
    for n, _, a in FALSOS:
        p(" %s-%s-x86_64 downloading..." % (n, a), 0.9)
    p("checking keyring...")
    p("checking package integrity...")
    p("loading package files...")
    p("checking for file conflicts...")
    p("checking available disk space...")
    p(":: Processing package changes...")
    for i, (n, _, _) in enumerate(FALSOS, 1):
        if modo == "error" and i == 3:
            p("error: failed to commit transaction (conflicting files)")
            p("systemd: /usr/lib/ejemplo exists in filesystem")
            p("Errors occurred, no packages were upgraded.")
            sys.exit(1)
        p("(%d/%d) upgrading %s" % (i, len(FALSOS), n), 1.2)
    p(":: Running post-transaction hooks...")
    for i, h in enumerate(["Arming ConditionNeedsUpdate...", "Updating module dependencies...",
                           "Updating linux initcpios..."], 1):
        p("(%d/3) %s" % (i, h), 0.9)
    sys.exit(0)


# ---------- main ----------
def main(a):
    if not a:
        sys.exit("uso: actualizaciones.py revisar|estado|iniciar sistema|firmware [--simular[=ok|cancelar|error]]|olvidar-reinicio")
    orden = a[0]
    if orden == "revisar":
        d = revisar(con_noticias="--sin-noticias" not in a)
        print(json.dumps({"pacman": len(d.get("pacman", [])), "error": d.get("error", "")}, ensure_ascii=False))
        return 0
    if orden == "estado":
        estado()
        return 0
    if orden == "iniciar" and len(a) >= 2 and a[1] in ("sistema", "firmware"):
        simular = ""
        for x in a[2:]:
            if x.startswith("--simular"):
                simular = x.split("=", 1)[1] if "=" in x else "ok"
        if simular and simular not in ("ok", "cancelar", "error"):
            sys.exit("--simular=ok|cancelar|error")
        return lanzar(a[1], simular)
    if orden == "_trabajo" and len(a) >= 2:
        return trabajo(a[1], a[2] if len(a) > 2 else "")
    if orden == "_falso" and len(a) == 3:
        falso(a[1], a[2])
        return 0
    if orden == "olvidar-reinicio":
        try:
            os.remove(REINICIO)
        except FileNotFoundError:
            pass
        return 0
    sys.exit("orden desconocida: " + orden)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
