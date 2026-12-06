#!/usr/bin/env python3
# wallhaven.py — fondos de wallhaven.cc para la galería (pestaña Wallhaven).
# Por defecto, sin cuenta: SOLO FOTOS APTAS PARA TODOS (purity=100 y se descarta lo que no diga "sfw").
# Contenido +18 (pedido por el usuario el 2026-12-04): solo con su clave de API guardada
# (~/.config/wallhaven/clave, 600, nunca en el repo ni en argumentos: entra por stdin) y con
# "adultos": true en la búsqueda (purity=011: sketchy + nsfw). Sin clave, esa búsqueda se niega.
# Solo se puede ver en grande o descargar un id que salió en una búsqueda de este script.
#
#   wallhaven.py clave            lee la clave por stdin, la comprueba con Wallhaven y la guarda
#   wallhaven.py quitar-clave     la borra
#   wallhaven.py estado           {"clave": true|false}
#
#   wallhaven.py buscar '<json>'  {q, categorias "110", orden toplist|date_added|random|relevance|views|favorites|hot|top
#                                  (top: periodo 1d|1w|1M),
#                                  minimo "1920x1080"|"", pagina, semilla, adultos, formato escritorio|celular}
#                                 escritorio = solo horizontales; celular = solo verticales (van a otra carpeta)
#                                 Una línea JSON por evento: resultados, mini (miniatura lista), fin, error
#   wallhaven.py lista '<json>'   {tipo favoritos|descargados, adultos, formato}: mismo formato que buscar
#   wallhaven.py fav <id> si|no   guarda o quita un favorito (solo sus datos: no descarga la imagen)
#   wallhaven.py etiquetas <id>   etiquetas del fondo (personaje, anime, persona, tema…) para buscar más
#   wallhaven.py previa <id>      imagen completa a la caché de la sesión (vista nítida y descarga rápida)
#   wallhaven.py descargar <id>   a ~/Pictures/wallpapers/wallhaven/wallhaven-<id>.<ext>
#   wallhaven.py limpiar          borra la caché de la sesión
#
# Caché en $XDG_RUNTIME_DIR/wallhaven (memoria: se borra al cerrar sesión). Límite propio de 40
# consultas por minuto (Wallhaven permite 45). Los motivos de error ya van en español.
import json, math, os, re, sys, tempfile, time, glob, shutil, subprocess
import urllib.request, urllib.parse, urllib.error
from concurrent.futures import ThreadPoolExecutor

API = "https://wallhaven.cc/api/v1/search"
PURITY = "100"                    # sin "adultos": solo SFW
PURITY_ADULTOS = "011"            # con "adultos" y clave: sketchy + nsfw
ARCHIVO_CLAVE = os.path.join(os.path.expanduser("~"), ".config", "wallhaven", "clave")
RE_CLAVE = re.compile(r"^[A-Za-z0-9]{16,64}$")
AGENTE = "escritorio-galeria/1.0"
RUN = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "wallhaven")
MINIS = os.path.join(RUN, "miniaturas")
COMPLETAS = os.path.join(RUN, "completas")
CONOCIDOS = os.path.join(RUN, "conocidos.json")   # id -> {ruta, tipo, tam} de resultados SFW
LLAMADAS = os.path.join(RUN, "llamadas.json")
# WALLHAVEN_DESTINO solo para pruebas
DESTINO = os.environ.get("WALLHAVEN_DESTINO") or os.path.join(os.path.expanduser("~"), "Pictures", "wallpapers", "wallhaven")
# Fondos de celular (verticales): aparte, para no mezclarlos con los del escritorio
DESTINO_CELULAR = os.environ.get("WALLHAVEN_DESTINO_CELULAR") or os.path.join(os.path.expanduser("~"), "Pictures", "wallpapers", "celular")
# Fondos para los otros monitores (grupo Monitores de la galería)
DESTINO_MONITORES = os.environ.get("WALLHAVEN_DESTINO_MONITORES") or os.path.join(os.path.expanduser("~"), "Pictures", "wallpapers", "monitores")
# Cada fondo pertenece a un grupo por su carpeta (no por su forma): la galería dice cuál al descargar
CARPETAS = {"escritorio": DESTINO, "monitores": DESTINO_MONITORES, "celular": DESTINO_CELULAR}
# Favoritos y datos de lo descargado: privados (600), fuera del repo
ESTADO = os.environ.get("WALLHAVEN_ESTADO") or os.path.join(os.path.expanduser("~"), ".local", "state", "galeria")
FAVS = os.path.join(ESTADO, "wallhaven-favoritos.json")
DESCARGAS = os.path.join(ESTADO, "wallhaven-descargas.json")
MINIS_LOCALES = os.path.join(RUN, "locales")
MAX_LLAMADAS = 40
MAX_TAM = 60 * 1024 * 1024
MAX_COMPLETAS = 300 * 1024 * 1024
ORDENES = {"toplist", "date_added", "random", "relevance", "views", "favorites", "hot", "top"}
# «Top» con periodo (toplist + topRange); «toplist» a secas = Destacados, 1 año
PERIODOS = {"1d", "1w", "1M"}
RE_ID = re.compile(r"^[a-z0-9]{4,12}$")
HOSTS = {"w.wallhaven.cc", "th.wallhaven.cc"}


def salir(d, codigo=0):
    print(json.dumps(d, ensure_ascii=False), flush=True)
    sys.exit(codigo)


def leer_json(ruta, defecto):
    try:
        with open(ruta, encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return defecto


def escribir_json(ruta, d):
    os.makedirs(os.path.dirname(ruta), exist_ok=True)
    tmp = ruta + ".tmp%d" % os.getpid()
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(d, f)
    os.replace(tmp, ruta)


def escribir_privado(ruta, d):
    os.makedirs(os.path.dirname(ruta), mode=0o700, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(ruta))       # nace con permisos 600
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(d, f)
    os.replace(tmp, ruta)


# ---------- +18: la contraseña del equipo vale 2 h ----------
# Marca en $XDG_RUNTIME_DIR (memoria: se borra al cerrar sesión o reiniciar). Deja de valer antes si el equipo
# se suspende (CLOCK_BOOTTIME avanza dormido y CLOCK_MONOTONIC no) o si la pantalla de bloqueo anota un
# bloqueo o una suspensión por inactividad después de ponerla.
DESBLOQUEO = os.path.join(RUN, "desbloqueo.json")
DURA_18 = 2 * 3600
REGISTRO_BLOQUEO = os.path.join(os.path.expanduser("~"), ".cache", "bloqueo", "registro.log")


def _dormido():
    return time.clock_gettime(time.CLOCK_BOOTTIME) - time.clock_gettime(time.CLOCK_MONOTONIC)


def _inactividad_desde(t0):
    try:
        with open(REGISTRO_BLOQUEO, encoding="utf-8", errors="replace") as f:
            lineas = f.readlines()[-200:]
    except OSError:
        return False
    for l in lineas:
        if "inactividad: bloquear" not in l and "inactividad: suspender" not in l:
            continue
        try:
            t = time.mktime(time.strptime(l[:19], "%Y-%m-%dT%H:%M:%S")) - time.timezone
        except ValueError:
            continue
        if t >= t0:
            return True
    return False


def desbloqueo(orden):
    if orden == "marcar":
        escribir_privado(DESBLOQUEO, {"desde": time.time(), "dormido": _dormido()})
        salir({"vigente": True, "quedan": DURA_18})
    if orden == "quitar":
        try:
            os.unlink(DESBLOQUEO)
        except FileNotFoundError:
            pass
        salir({"vigente": False})
    d = leer_json(DESBLOQUEO, None)
    vigente, quedan = False, 0
    if isinstance(d, dict):
        try:
            desde, dormido = float(d["desde"]), float(d["dormido"])
            quedan = int(desde + DURA_18 - time.time())
            vigente = (0 < quedan <= DURA_18 and _dormido() - dormido < 5 and not _inactividad_desde(desde))
        except (KeyError, TypeError, ValueError):
            vigente = False
    if not vigente:
        try:
            os.unlink(DESBLOQUEO)
        except FileNotFoundError:
            pass
        quedan = 0
    salir({"vigente": vigente, "quedan": max(0, quedan)})


def motivo_de(e):
    if isinstance(e, urllib.error.HTTPError):
        if e.code == 429:
            return "Wallhaven pide esperar un poco (demasiadas consultas). Prueba en un minuto."
        if e.code in (401, 403):
            return "Wallhaven no permite ver ese fondo."
        if e.code == 404:
            return "Ese fondo ya no existe en Wallhaven."
        if e.code >= 500:
            return "Wallhaven no responde ahora (error %d). Prueba más tarde." % e.code
        return "Wallhaven respondió con un error (%d)." % e.code
    if isinstance(e, (TimeoutError,)) or "timed out" in str(e):
        return "Wallhaven tarda demasiado en responder. Revisa tu conexión."
    if isinstance(e, urllib.error.URLError):
        return "No hay conexión con Wallhaven. Revisa el Wi-Fi."
    return "No se pudo hablar con Wallhaven."


def contar_llamada():
    """Límite propio por minuto. Devuelve los segundos a esperar (0 = adelante)."""
    ahora = time.time()
    l = [t for t in leer_json(LLAMADAS, []) if isinstance(t, (int, float)) and ahora - t < 60]
    if len(l) >= MAX_LLAMADAS:
        return int(60 - (ahora - min(l))) + 1
    l.append(ahora)
    escribir_json(LLAMADAS, l)
    return 0


def leer_clave():
    try:
        with open(ARCHIVO_CLAVE, encoding="utf-8") as f:
            c = f.read().strip()
        return c if RE_CLAVE.match(c) else ""
    except OSError:
        return ""


def abrir(url, timeout=20, clave=""):
    p = urllib.parse.urlsplit(url)
    if p.scheme != "https" or (p.hostname not in HOSTS and p.hostname != "wallhaven.cc"):
        raise ValueError("dirección no permitida")
    cab = {"User-Agent": AGENTE}
    if clave:
        cab["X-API-Key"] = clave        # en la cabecera, no en la dirección
    req = urllib.request.Request(url, headers=cab)
    return urllib.request.urlopen(req, timeout=timeout)


def es_imagen(cabeza):
    return cabeza.startswith(b"\xff\xd8\xff") or cabeza.startswith(b"\x89PNG\r\n\x1a\n")


def bajar(url, destino, maximo=MAX_TAM, clave=""):
    """Descarga a un temporal en la misma carpeta y lo cambia de golpe. Solo JPG/PNG."""
    carpeta = os.path.dirname(destino)
    os.makedirs(carpeta, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".wallhaven-", suffix=".part", dir=carpeta)
    try:
        with os.fdopen(fd, "wb") as f, abrir(url, timeout=30, clave=clave) as r:
            total, primero = 0, True
            while True:
                b = r.read(65536)
                if not b:
                    break
                if primero and not es_imagen(b[:8]):
                    raise ValueError("no es una imagen")
                primero = False
                total += len(b)
                if total > maximo:
                    raise ValueError("demasiado grande")
                f.write(b)
            if total == 0:
                raise ValueError("vacía")
        os.chmod(tmp, 0o644)
        os.replace(tmp, destino)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def limpiar_viejos():
    # Temporales de descargas cortadas (más de una hora)
    for p in glob.glob(os.path.join(DESTINO, ".wallhaven-*.part")) + glob.glob(os.path.join(DESTINO_CELULAR, ".wallhaven-*.part")) + glob.glob(os.path.join(DESTINO_MONITORES, ".wallhaven-*.part")) + glob.glob(os.path.join(COMPLETAS, ".wallhaven-*.part")):
        try:
            if time.time() - os.path.getmtime(p) > 3600:
                os.unlink(p)
        except OSError:
            pass
    # Miniaturas: las 800 más recientes
    m = sorted(glob.glob(os.path.join(MINIS, "*.jpg")), key=lambda p: os.path.getmtime(p), reverse=True)
    for p in m[800:]:
        try:
            os.unlink(p)
        except OSError:
            pass
    # Imágenes completas de la sesión: como mucho 300 MB
    c = sorted(glob.glob(os.path.join(COMPLETAS, "wallhaven-*")), key=lambda p: os.path.getmtime(p), reverse=True)
    suma = 0
    for p in c:
        try:
            suma += os.path.getsize(p)
            if suma > MAX_COMPLETAS:
                os.unlink(p)
        except OSError:
            pass


# Proporciones que entiende Wallhaven (ancho/alto); "monitor" usa las parecidas a la del monitor elegido
RATIOS = {"16x9": 16/9, "16x10": 1.6, "21x9": 21/9, "32x9": 32/9, "48x9": 48/9, "4x3": 4/3, "5x4": 1.25, "3x2": 1.5,
          "1x1": 1.0, "9x16": 9/16, "10x16": 0.625, "9x18": 0.5}
TOLERANCIA = math.log(1.25)       # hasta un 25 % de diferencia (16:9 sirve en 16:10, no en 4:3); igual que la galería


def proporcion_de(o):
    """Proporción del monitor (formato "monitor"), o 0."""
    try:
        p = float(o.get("proporcion") or 0)
    except (TypeError, ValueError):
        return 0
    return p if o.get("formato") == "monitor" and 0.2 <= p <= 6 else 0


def encaja(ancho, alto, formato, prop):
    if not ancho or not alto:
        return False
    if prop:
        return abs(math.log((ancho / alto) / prop)) < TOLERANCIA
    if formato == "celular":
        return alto > ancho
    return ancho >= 1.55 * alto          # escritorio: panorámicos (16:10 = 1,6)


# ---------- buscar ----------
RE_HUELLA = re.compile(r"[0-9a-f]{16}")
PARECIDO = 5          # bits distintos (de 64) para contar dos miniaturas como la misma foto


def huella_visual(ruta):
    """dHash de 64 bits de una miniatura (9×8 en gris, cada píxel contra el de su derecha), o None.
    Sin PIL (otro equipo) no se filtra por imagen: solo por id."""
    if not ruta:
        return None
    try:
        from PIL import Image
        with Image.open(ruta) as im:
            g = im.convert("L").resize((9, 8), Image.LANCZOS)
            p = g.tobytes()          # modo L: un byte por píxel
    except Exception:
        return None
    h = 0
    for f in range(8):
        for c in range(8):
            h = (h << 1) | (1 if p[f * 9 + c] > p[f * 9 + c + 1] else 0)
    return h


def pares_miniatura(ancho, alto):
    """Qué miniaturas bajar. "small" (3:2) y "large" (16:9) vienen recortadas al centro; "original" conserva la
    forma (unos 300 px en el lado largo, pesa lo mismo). La galería recorta ella misma con la forma del monitor o
    del formato elegido (como quedaría de fondo), así que la de la cuadrícula es siempre "original". Para la vista
    grande, "large" (432 px) solo si la imagen ya es 16:9: si no, el recorte mentiría."""
    casi_16_9 = alto > 0 and abs(math.log((ancho / alto) / (16 / 9))) < 0.03
    return (("mini", "original"), ("grande", "large" if casi_16_9 else "original"))


def buscar(arg):
    try:
        o = json.loads(arg)
    except Exception:
        salir({"tipo": "error", "motivo": "Búsqueda no válida."}, 2)
    cats = str(o.get("categorias", "110"))
    if not re.fullmatch(r"[01]{3}", cats) or cats == "000":
        cats = "110"
    orden = o.get("orden", "date_added")          # «Todos»: sin periodo, los más nuevos primero
    if orden not in ORDENES:
        orden = "date_added"
    q = str(o.get("q", "")).strip()[:100]
    if orden == "relevance" and not q:
        orden = "date_added"
    pagina = o.get("pagina", 1)
    pagina = pagina if isinstance(pagina, int) and 1 <= pagina <= 500 else 1
    adultos = o.get("adultos") is True
    clave = leer_clave() if adultos else ""
    if adultos and not clave:
        salir({"tipo": "error", "motivo": "Para +18 falta tu clave de Wallhaven (botón Cuenta)."})
    periodo = o.get("periodo") if o.get("periodo") in PERIODOS else "1w"
    params = {"purity": PURITY_ADULTOS if adultos else PURITY, "categories": cats,
              "sorting": "toplist" if orden == "top" else orden, "order": "desc", "page": str(pagina)}
    # Escritorio: solo horizontales (los de celular salían recortados). Celular: solo verticales.
    # Monitor: las proporciones parecidas a la de ese monitor
    celular = o.get("formato") == "celular"
    prop = proporcion_de(o)
    formato = "celular" if celular else "escritorio"
    # "landscape" de Wallhaven incluye 4:3 o 5:4, que en la pantalla parecen de celular: solo panorámicos
    if prop:
        cerca = [k for k, v in RATIOS.items() if abs(math.log(v / prop)) < TOLERANCIA]
        params["ratios"] = ",".join(cerca) or ("portrait" if prop < 1 else "landscape")
    else:
        params["ratios"] = "portrait" if celular else "16x9,16x10,21x9,32x9,48x9"
    if q:
        params["q"] = q
    if orden == "toplist":
        params["topRange"] = "1y"
    elif orden == "top":
        params["topRange"] = periodo
    minimo = str(o.get("minimo", ""))
    if re.fullmatch(r"\d{3,5}x\d{3,5}", minimo):
        if celular:                      # la pantalla del celular, de pie
            a_, b_ = minimo.split("x")
            minimo = "%sx%s" % (min(int(a_), int(b_)), max(int(a_), int(b_)))
        params["atleast"] = minimo
    semilla = str(o.get("semilla", ""))
    if orden == "random" and re.fullmatch(r"[A-Za-z0-9]{6}", semilla):
        params["seed"] = semilla

    espera = contar_llamada()
    if espera:
        salir({"tipo": "error", "motivo": "Demasiadas búsquedas seguidas. Espera %d s." % espera})
    try:
        with abrir(API + "?" + urllib.parse.urlencode(params), clave=clave) as r:
            d = json.load(r)
    except urllib.error.HTTPError as e:
        if adultos and e.code == 401:
            salir({"tipo": "error", "motivo": "Wallhaven no acepta tu clave. Revísala en el botón Cuenta."})
        salir({"tipo": "error", "motivo": motivo_de(e)})
    except Exception as e:
        salir({"tipo": "error", "motivo": motivo_de(e)})

    validas = ("sketchy", "nsfw") if adultos else ("sfw",)
    conocidos = leer_json(CONOCIDOS, {})
    items = []
    for w in d.get("data", []):
        try:
            if w.get("purity") not in validas:   # sin "adultos": nada que no sea apto para todos
                continue
            i = w["id"]
            if not RE_ID.match(i):
                continue
            if not encaja(int(w["dimension_x"]), int(w["dimension_y"]), formato, prop):   # por si acaso
                continue
            ruta = w["path"]
            if urllib.parse.urlsplit(ruta).hostname != "w.wallhaven.cc":
                continue
            items.append({
                "id": i, "ancho": int(w["dimension_x"]), "alto": int(w["dimension_y"]),
                "tam": int(w.get("file_size") or 0), "tipo": w.get("file_type", ""),
                "categoria": w.get("category", ""), "colores": w.get("colors", [])[:5],
                "favoritos": int(w.get("favorites") or 0), "pureza": w.get("purity"),
                "mini": "", "grande": "",
            })
            conocidos[i] = {"pureza": w.get("purity"), "ruta": ruta, "tipo": w.get("file_type", ""), "tam": int(w.get("file_size") or 0),
                            "small": w["thumbs"]["small"], "large": w["thumbs"]["large"],
                            "original": w["thumbs"]["original"],
                            "ancho": int(w["dimension_x"]), "alto": int(w["dimension_y"])}
        except (KeyError, TypeError, ValueError):
            continue
    if len(conocidos) > 3000:
        conocidos = dict(list(conocidos.items())[-3000:])
    escribir_json(CONOCIDOS, conocidos)
    meta = d.get("meta", {}) or {}

    # Miniaturas primero (en paralelo): con ellas se quitan las copias de una misma foto (otra subida, a veces en
    # otra resolución: otro id, otras medidas y otros bytes), también las de páginas ya mostradas ("huellas")
    os.makedirs(MINIS, exist_ok=True)

    def una(it):
        i = it["id"]
        out = {}
        pares = pares_miniatura(it["ancho"], it["alto"])
        for clave, tam in pares:
            destino = os.path.join(MINIS, "%s-%s.jpg" % (i, tam))
            try:
                if not os.path.exists(destino):
                    bajar(conocidos[i][tam], destino, 5 * 1024 * 1024, clave)
                out[clave] = destino
            except Exception:
                pass
        return i, out

    with ThreadPoolExecutor(max_workers=8) as ex:
        minis = dict(ex.map(una, items))
    vistas = [int(h, 16) for h in o.get("huellas", []) if isinstance(h, str) and RE_HUELLA.fullmatch(h)][:3000]
    quedan = []
    for it in items:
        h = huella_visual(minis.get(it["id"], {}).get("mini"))
        if h is not None:
            if any(bin(h ^ v).count("1") <= PARECIDO for v in vistas):
                continue
            vistas.append(h)
            it["huella"] = "%016x" % h
        quedan.append(it)
    print(json.dumps({"tipo": "resultados", "pagina": int(meta.get("current_page") or pagina),
                      "ultima": int(meta.get("last_page") or pagina), "total": int(meta.get("total") or 0),
                      "semilla": meta.get("seed") or "", "orden": orden, "items": quedan,
                      "repetidos": len(items) - len(quedan)},
                     ensure_ascii=False), flush=True)
    for it in quedan:
        out = minis.get(it["id"])
        if out:
            print(json.dumps(dict({"tipo": "mini", "id": it["id"]}, **out)), flush=True)
    limpiar_viejos()
    print(json.dumps({"tipo": "fin"}), flush=True)


# ---------- previa y descargar ----------
def extension(tipo, ruta):
    if tipo == "image/png" or ruta.lower().endswith(".png"):
        return "png"
    return "jpg"


def clave_para(c):
    return leer_clave() if c.get("pureza") in ("sketchy", "nsfw") else ""


def destino_de(c):
    return DESTINO_CELULAR if c.get("alto", 0) > c.get("ancho", 0) else DESTINO


def ya_descargado(nombre):
    """Ruta del archivo si ya está en alguno de los tres grupos, o ""."""
    for carpeta in CARPETAS.values():
        r = os.path.join(carpeta, nombre)
        if os.path.exists(r):
            return r
    return ""


def dato(i):
    if not RE_ID.match(i or ""):
        salir({"ok": False, "motivo": "Fondo no válido."}, 2)
    c = leer_json(CONOCIDOS, {}).get(i) or leer_json(FAVS, {}).get(i) or leer_json(DESCARGAS, {}).get(i)
    if not c:
        salir({"ok": False, "motivo": "Ese fondo no salió en una búsqueda: búscalo otra vez."}, 2)
    return c


def previa(i):
    c = dato(i)
    nombre = "wallhaven-%s.%s" % (i, extension(c["tipo"], c["ruta"]))
    final = ya_descargado(nombre)
    if final:
        salir({"ok": True, "ruta": final})
    destino = os.path.join(COMPLETAS, nombre)
    if not os.path.exists(destino):
        try:
            bajar(c["ruta"], destino, clave=clave_para(c))
        except Exception as e:
            salir({"ok": False, "motivo": motivo_de(e) if not isinstance(e, ValueError) else "La imagen no es válida."})
        limpiar_viejos()
    salir({"ok": True, "ruta": destino})


def descargar(i, grupo=None):
    c = dato(i)
    nombre = "wallhaven-%s.%s" % (i, extension(c["tipo"], c["ruta"]))
    ya = ya_descargado(nombre)          # ya está en algún grupo: no se duplica (se cambia con «Mover a…»)
    if ya:
        salir({"ok": True, "ruta": ya, "ya": True, "celular": os.path.dirname(ya) == DESTINO_CELULAR})
    carpeta = CARPETAS.get(grupo) or destino_de(c)
    final = os.path.join(carpeta, nombre)
    os.makedirs(carpeta, exist_ok=True)
    # Espacio libre: el tamaño del archivo y 100 MB de margen
    st = os.statvfs(carpeta)
    if st.f_bavail * st.f_frsize < (c.get("tam") or 0) + 100 * 1024 * 1024:
        salir({"ok": False, "motivo": "No queda espacio en el disco."})
    cache = os.path.join(COMPLETAS, nombre)
    try:
        if os.path.exists(cache):
            fd, tmp = tempfile.mkstemp(prefix=".wallhaven-", suffix=".part", dir=carpeta)
            os.close(fd)
            try:
                shutil.copyfile(cache, tmp)
                os.chmod(tmp, 0o644)
                os.replace(tmp, final)
            except BaseException:
                try:
                    os.unlink(tmp)
                except OSError:
                    pass
                raise
        else:
            bajar(c["ruta"], final, clave=clave_para(c))
    except ValueError:
        salir({"ok": False, "motivo": "Lo descargado no es una imagen válida."})
    except OSError as e:
        if isinstance(e, urllib.error.URLError) or "timed out" in str(e):
            salir({"ok": False, "motivo": motivo_de(e)})
        salir({"ok": False, "motivo": "No se pudo guardar en tu carpeta de fondos."})
    except Exception as e:
        salir({"ok": False, "motivo": motivo_de(e)})
    # Sus datos, para la vista "Descargados" (pureza incluida: lo +18 solo se ve con la contraseña)
    try:
        dd = leer_json(DESCARGAS, {})
        dd[i] = c
        escribir_privado(DESCARGAS, dd)
    except OSError:
        pass
    limpiar_viejos()
    salir({"ok": True, "ruta": final, "ya": False, "celular": carpeta == DESTINO_CELULAR})


# ---------- favoritos y descargados ----------
def fav(i, si):
    if not RE_ID.match(i or ""):
        salir({"ok": False, "motivo": "Fondo no válido."}, 2)
    f = leer_json(FAVS, {})
    if si:
        c = f.get(i) or leer_json(CONOCIDOS, {}).get(i) or leer_json(DESCARGAS, {}).get(i)
        if not c:
            salir({"ok": False, "motivo": "Ese fondo no salió en una búsqueda: búscalo otra vez."})
        f.pop(i, None)
        f[i] = c                    # el último, al final (se muestran del más nuevo al más viejo)
    else:
        f.pop(i, None)
    escribir_privado(FAVS, f)
    salir({"ok": True, "favorito": si})


def meta_api(i):
    """Datos de un fondo descargado antes de guardar sus datos (una consulta a Wallhaven)."""
    if contar_llamada():
        return None
    clave = leer_clave()
    try:
        with abrir("https://wallhaven.cc/api/v1/w/" + i, clave=clave) as r:
            w = json.load(r)["data"]
        return {"pureza": w.get("purity"), "ruta": w["path"], "tipo": w.get("file_type", ""),
                "tam": int(w.get("file_size") or 0), "small": w["thumbs"]["small"], "large": w["thumbs"]["large"],
                "original": w["thumbs"]["original"], "ancho": int(w["dimension_x"]), "alto": int(w["dimension_y"]),
                "categoria": w.get("category", "")}
    except Exception:
        return None


def miniatura_local(archivo, i):
    """Miniatura de un fondo ya descargado, hecha aquí (sin red)."""
    os.makedirs(MINIS_LOCALES, exist_ok=True)
    destino = os.path.join(MINIS_LOCALES, "%s-%d.jpg" % (i, int(os.path.getmtime(archivo))))
    if not os.path.exists(destino):
        tmp = destino + ".tmp.jpg"
        r = subprocess.run(["magick", archivo + "[0]", "-thumbnail", "640x640>", "-quality", "85", tmp],
                           capture_output=True, timeout=60, env=dict(os.environ, LC_ALL="C.UTF-8"))
        if r.returncode != 0 or not os.path.exists(tmp):
            return ""
        os.replace(tmp, destino)
    return destino


def lista(arg):
    try:
        o = json.loads(arg)
    except Exception:
        salir({"tipo": "error", "motivo": "Lista no válida."}, 2)
    tipo = o.get("tipo")
    celular = o.get("formato") == "celular"
    grupo = o.get("grupo") if o.get("grupo") in CARPETAS else ""
    prop = proporcion_de(o)
    # +18 solo con la clave guardada y la contraseña del equipo ya puesta (la galería solo manda "adultos" así)
    adultos = o.get("adultos") is True and leer_clave() != ""
    conocidos = leer_json(CONOCIDOS, {})
    entradas = []                   # (id, datos, archivo local o "")
    if tipo == "favoritos":
        for i, c in reversed(list(leer_json(FAVS, {}).items())):
            entradas.append((i, c, ""))
    elif tipo == "descargados":
        dd = leer_json(DESCARGAS, {})
        cambio = False
        archivos = []
        for carpeta in ([CARPETAS[grupo]] if grupo else (DESTINO, DESTINO_CELULAR)):
            for a in glob.glob(os.path.join(carpeta, "wallhaven-*.*")):
                m = re.search(r"wallhaven-([a-z0-9]+)\.(jpg|png)$", a)
                if m:
                    archivos.append((os.path.getmtime(a), m.group(1), a))
        for _, i, a in sorted(archivos, reverse=True):          # lo más reciente primero
            c = dd.get(i) or conocidos.get(i)
            if not c or not c.get("ancho") or not c.get("pureza"):    # sin datos o datos viejos incompletos
                c = meta_api(i) or c
                if not c or not c.get("ancho"):
                    c = dict(c or {})
                    c.setdefault("pureza", "desconocida")
                    c.setdefault("tam", os.path.getsize(a))
                    c.setdefault("tipo", "image/png" if a.endswith(".png") else "image/jpeg")
                    try:
                        r = subprocess.run(["magick", "identify", "-ping", "-format", "%w %h", a + "[0]"],
                                           capture_output=True, text=True, timeout=15, env=dict(os.environ, LC_ALL="C.UTF-8"))
                        c["ancho"], c["alto"] = map(int, r.stdout.split()[:2])
                    except Exception:
                        pass
                else:
                    dd[i] = c
                    cambio = True
            entradas.append((i, c, a))
        if cambio:
            escribir_privado(DESCARGAS, dd)
    else:
        salir({"tipo": "error", "motivo": "Lista no válida."}, 2)

    items = []
    for i, c, a in entradas:
        if not RE_ID.match(i):
            continue
        pureza = c.get("pureza") or "desconocida"
        if pureza != "sfw" and not adultos:        # lo +18 (o sin saber) solo con +18 desbloqueado
            continue
        an, al = int(c.get("ancho") or 0), int(c.get("alto") or 0)
        # Descargados de Escritorio o Celular: todos los de su carpeta (el grupo manda, no la forma)
        if a and grupo in ("escritorio", "celular"):
            pass
        elif an and al and not (encaja(an, al, "", prop) if prop else (al > an) == celular):
            continue
        elif not an and not grupo and (prop < 1 if prop else celular) != a.startswith(DESTINO_CELULAR + os.sep):
            continue
        items.append({"id": i, "ancho": an, "alto": al, "tam": int(c.get("tam") or 0), "tipo": c.get("tipo", ""),
                      "categoria": c.get("categoria", ""), "colores": [], "favoritos": 0, "pureza": pureza,
                      "mini": "", "grande": "", "archivo": a})
        if c.get("ruta") and i not in conocidos:
            conocidos[i] = c        # para poder verlo en grande, descargarlo o marcarlo
    escribir_json(CONOCIDOS, conocidos)
    print(json.dumps({"tipo": "resultados", "pagina": 1, "ultima": 1, "total": len(items), "semilla": "",
                      "orden": tipo, "items": items}, ensure_ascii=False), flush=True)

    def una(it):
        i, out = it["id"], {}
        if it["archivo"]:
            m = miniatura_local(it["archivo"], i)
            if m:
                out = {"mini": m, "grande": m}
            return i, out
        c = conocidos.get(i, {})
        clave = clave_para(c)
        pares = pares_miniatura(it["ancho"], it["alto"])
        os.makedirs(MINIS, exist_ok=True)
        for k, tam in pares:
            destino = os.path.join(MINIS, "%s-%s.jpg" % (i, tam))
            try:
                if not os.path.exists(destino):
                    bajar(c[tam], destino, 5 * 1024 * 1024, clave)
                out[k] = destino
            except Exception:
                pass
        return i, out

    with ThreadPoolExecutor(max_workers=6) as ex:
        for i, out in ex.map(una, items):
            if out:
                print(json.dumps(dict({"tipo": "mini", "id": i}, **out)), flush=True)
    print(json.dumps({"tipo": "fin"}), flush=True)


# ---------- etiquetas ----------
def etiquetas(i):
    c = dato(i)
    cache = os.path.join(RUN, "etiquetas", i + ".json")
    d = leer_json(cache, None)
    if d is None:
        if contar_llamada():
            salir({"ok": False, "motivo": "Demasiadas consultas seguidas: las etiquetas salen en un momento."})
        try:
            with abrir("https://wallhaven.cc/api/v1/w/" + i, clave=clave_para(c)) as r:
                w = json.load(r)["data"]
        except Exception as e:
            salir({"ok": False, "motivo": motivo_de(e)})
        d = []
        for t in w.get("tags", []) or []:
            try:
                d.append({"id": int(t["id"]), "nombre": str(t["name"])[:60], "categoria": str(t.get("category") or "")[:40]})
            except (KeyError, TypeError, ValueError):
                continue
        escribir_json(cache, d)
    salir({"ok": True, "id": i, "etiquetas": d})


def guardar_clave():
    c = sys.stdin.readline().strip()
    if not RE_CLAVE.match(c):
        salir({"ok": False, "motivo": "Eso no parece una clave de Wallhaven (letras y números, sin espacios)."})
    espera = contar_llamada()
    if espera:
        salir({"ok": False, "motivo": "Demasiadas consultas seguidas. Espera %d s." % espera})
    # Una búsqueda +18 mínima: con una clave mala Wallhaven responde 401
    try:
        with abrir(API + "?" + urllib.parse.urlencode({"purity": PURITY_ADULTOS, "page": "1"}), clave=c) as r:
            r.read()
    except urllib.error.HTTPError as e:
        if e.code == 401:
            salir({"ok": False, "motivo": "Wallhaven no acepta esa clave."})
        salir({"ok": False, "motivo": motivo_de(e)})
    except Exception as e:
        salir({"ok": False, "motivo": motivo_de(e)})
    carpeta = os.path.dirname(ARCHIVO_CLAVE)
    os.makedirs(carpeta, mode=0o700, exist_ok=True)
    os.chmod(carpeta, 0o700)
    fd, tmp = tempfile.mkstemp(dir=carpeta)          # nace con permisos 600
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(c + "\n")
    os.replace(tmp, ARCHIVO_CLAVE)
    salir({"ok": True})


def main():
    a = sys.argv[1:]
    if not a:
        print(__doc__ or "uso: wallhaven.py buscar|previa|descargar|limpiar", file=sys.stderr)
        sys.exit(2)
    if a[0] == "buscar" and len(a) == 2:
        buscar(a[1])
    elif a[0] == "previa" and len(a) == 2:
        previa(a[1])
    elif a[0] == "descargar" and (len(a) == 2 or (len(a) == 3 and a[2] in CARPETAS)):
        descargar(a[1], a[2] if len(a) == 3 else None)
    elif a[0] == "lista" and len(a) == 2:
        lista(a[1])
    elif a[0] == "fav" and len(a) == 3 and a[2] in ("si", "no"):
        fav(a[1], a[2] == "si")
    elif a[0] == "etiquetas" and len(a) == 2:
        etiquetas(a[1])
    elif a[0] == "clave":
        guardar_clave()
    elif a[0] == "quitar-clave":
        try:
            os.unlink(ARCHIVO_CLAVE)
        except FileNotFoundError:
            pass
        salir({"ok": True})
    elif a[0] == "desbloqueo" and len(a) == 2 and a[1] in ("marcar", "estado", "quitar"):
        desbloqueo(a[1])
    elif a[0] == "estado":
        salir({"clave": leer_clave() != ""})
    elif a[0] == "limpiar":
        shutil.rmtree(RUN, ignore_errors=True)
        salir({"ok": True})
    else:
        print("uso: wallhaven.py buscar '<json>' | previa <id> | descargar <id> | limpiar", file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    main()
