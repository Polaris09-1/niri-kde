#!/usr/bin/env python3
"""motionbgs.py — fondos en movimiento de MotionBGS (motionbgs.com) para la galería (pestaña «En movimiento»).

MotionBGS no tiene API: se leen sus páginas públicas (robots.txt solo cierra /ajax y /admin) con un límite propio
de consultas. Solo https y solo el host motionbgs.com. Apto para todos (la web no tiene contenido +18).

  motionbgs.py buscar '<json>'   {q, ruta, pagina, formato escritorio|celular}
        Líneas JSON: {"tipo":"resultados",…} y luego una {"tipo":"mini",…} por miniatura bajada; {"tipo":"fin"}.
        Celular: la sección /mobile/ (la web no busca entre los de celular: q se ignora).
  motionbgs.py previa <id>       vídeo corto de muestra (960×540 o 304×540) + etiquetas + calidades
  motionbgs.py descargar <id>    ~/Pictures/wallpapers/motionbgs/motionbgs-<slug>.mp4 (celular: …/celular/)
  motionbgs.py fav <id> si|no    favorito sin descargar (solo sus datos)
  motionbgs.py lista '<json>'    {tipo favoritos|descargados, formato}: mismo formato que buscar
  motionbgs.py limpiar           borra la caché temporal

id: "<slug>" (escritorio) o "m.<slug>" (celular).
"""
import json, os, re, sys, tempfile, time, glob, shutil, subprocess, html
import urllib.request, urllib.parse, urllib.error
from concurrent.futures import ThreadPoolExecutor

BASE = "https://motionbgs.com"
HOST = "motionbgs.com"
UA = "Mozilla/5.0 (X11; Linux x86_64) escritorio-galeria/1.0"
RUN = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "motionbgs")
MINIS = os.path.join(RUN, "miniaturas")
PREVIAS = os.path.join(RUN, "previas")
DETALLES = os.path.join(RUN, "detalles")
CONOCIDOS = os.path.join(RUN, "conocidos.json")
LLAMADAS = os.path.join(RUN, "llamadas.json")
HOME = os.path.expanduser("~")
DESTINO = os.environ.get("MOTIONBGS_DESTINO") or os.path.join(HOME, "Pictures", "wallpapers", "motionbgs")
DESTINO_CEL = os.environ.get("MOTIONBGS_DESTINO_CELULAR") or os.path.join(HOME, "Pictures", "wallpapers", "celular")
DESTINO_MON = os.environ.get("MOTIONBGS_DESTINO_MONITORES") or os.path.join(HOME, "Pictures", "wallpapers", "monitores")
# Cada fondo pertenece a un grupo por su carpeta (no por su forma): la galería dice cuál al descargar
CARPETAS = {"escritorio": DESTINO, "monitores": DESTINO_MON, "celular": DESTINO_CEL}
ESTADO = os.environ.get("MOTIONBGS_ESTADO") or os.path.join(HOME, ".local", "state", "galeria")
FAVS = os.path.join(ESTADO, "motionbgs-favoritos.json")
DESCARGAS = os.path.join(ESTADO, "motionbgs-descargas.json")
MAX_CONSULTAS = 30            # páginas por minuto (las miniaturas no cuentan)
MAX_PREVIA = 40 * 1024 * 1024
MAX_VIDEO = 500 * 1024 * 1024
LIBRE_MIN = 300 * 1024 * 1024
RE_ID = re.compile(r"^(m\.)?([a-z0-9][a-z0-9-]{0,150})$")
RE_RUTA = re.compile(r"^/(tag:[a-z0-9-]{1,80}/|4k/|mobile/|)$")
SIN_TRADUCIR = dict(os.environ, LC_ALL="C.UTF-8")


def salir(d, codigo=0):
    print(json.dumps(d, ensure_ascii=False), flush=True)
    sys.exit(codigo)


def leer_json(ruta, defecto):
    try:
        with open(ruta, encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return defecto


def escribir_json(ruta, d, privado=False):
    os.makedirs(os.path.dirname(ruta), mode=0o700, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(ruta))       # nace con permisos 600
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(d, f)
    os.replace(tmp, ruta)


def partir_id(i):
    m = RE_ID.match(i or "")
    if not m:
        salir({"ok": False, "motivo": "Identificador no válido."})
    return bool(m.group(1)), m.group(2)


def contar_llamada():
    """True si ya se pasó del límite por minuto."""
    ahora = time.time()
    l = [t for t in leer_json(LLAMADAS, []) if isinstance(t, (int, float)) and ahora - t < 60]
    if len(l) >= MAX_CONSULTAS:
        return True
    l.append(ahora)
    escribir_json(LLAMADAS, l)
    return False


class SoloMismoHost(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        u = urllib.parse.urlparse(newurl)
        if u.scheme != "https" or u.hostname != HOST:
            raise urllib.error.URLError("redirección fuera de motionbgs.com")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


ABRIDOR = urllib.request.build_opener(SoloMismoHost)


def abrir(ruta, timeout=20):
    url = ruta if ruta.startswith("https://") else BASE + ruta
    u = urllib.parse.urlparse(url)
    if u.scheme != "https" or u.hostname != HOST:
        raise urllib.error.URLError("host no permitido")
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept-Language": "en"})
    return ABRIDOR.open(req, timeout=timeout)


def pagina_html(ruta):
    if contar_llamada():
        raise RuntimeError("Demasiadas consultas seguidas: espera un minuto.")
    with abrir(ruta) as r:
        final = urllib.parse.urlparse(r.geturl()).path
        return r.read(3 * 1024 * 1024).decode("utf-8", "replace"), final


def motivo_de(e):
    if isinstance(e, RuntimeError):
        return str(e)
    if isinstance(e, urllib.error.HTTPError):
        if e.code == 404:
            return "Eso ya no existe en MotionBGS."
        if e.code == 429:
            return "MotionBGS pide esperar un poco. Prueba en un minuto."
        if e.code >= 500:
            return "MotionBGS no responde ahora mismo. Prueba más tarde."
        return "MotionBGS respondió con un error (%d)." % e.code
    if isinstance(e, (urllib.error.URLError, TimeoutError, OSError)):
        return "Sin conexión con MotionBGS. Revisa internet."
    return "No se pudo leer MotionBGS."


def limpio(t):
    return re.sub(r"\s+", " ", html.unescape(t or "")).strip()[:120]


# ---------- listas ----------
RE_PC = re.compile(r'<a title="[^"]*" href=/([a-z0-9][a-z0-9-]*)>\s*<figure>.*?src=(/i/c/\d+x\d+/media/\d+/[^ >]+?\.jpg)[ >]'
                   r'.*?<span class=ttl>([^<]*)</span>\s*(?:<span class=frm>([^<]*)</span>)?', re.S)
RE_CEL = re.compile(r'<a title="[^"]*" href=/mobile/([a-z0-9][a-z0-9-]*)>\s*<figure>.*?src=(/i/c/\d+x\d+/media/\d+/[^ >]+?\.jpg)[ >]'
                    r'.*?<span class=ttl>([^<]*)</span>', re.S)


def items_de(s, movil):
    out, vistos = [], set()
    if movil:
        for slug, mini, tit in RE_CEL.findall(s):
            i = "m." + slug
            if i in vistos:
                continue
            vistos.add(i)
            out.append({"id": i, "titulo": limpio(tit), "calidad": "", "movil": True,
                        "mini_url": re.sub(r"^/i/c/\d+x\d+/", "/i/c/235x418/", mini),
                        "grande_url": re.sub(r"^/i/c/\d+x\d+/", "/i/c/304x540/", mini)})
    else:
        for slug, mini, tit, frm in RE_PC.findall(s):
            if slug in vistos:
                continue
            vistos.add(slug)
            out.append({"id": slug, "titulo": limpio(tit), "calidad": limpio(frm), "movil": False,
                        "mini_url": re.sub(r"^/i/c/\d+x\d+/", "/i/c/364x205/", mini),
                        "grande_url": re.sub(r"^/i/c/\d+x\d+/", "/i/c/960x540/", mini)})
    return out


def bajar_imagen(url, ruta):
    if os.path.exists(ruta) and os.path.getsize(ruta) > 0:
        return ruta
    try:
        with abrir(url, timeout=15) as r:
            if not (r.headers.get("Content-Type") or "").startswith("image/"):
                return ""
            datos = r.read(4 * 1024 * 1024)
        os.makedirs(os.path.dirname(ruta), exist_ok=True)
        tmp = ruta + ".tmp%d" % os.getpid()
        with open(tmp, "wb") as f:
            f.write(datos)
        os.replace(tmp, ruta)
        return ruta
    except Exception:
        return ""


def anotar_conocidos(items):
    c = leer_json(CONOCIDOS, {})
    for it in items:
        viejo = c.get(it["id"], {})
        viejo.update({k: v for k, v in it.items() if v not in ("", None)})
        c[it["id"]] = viejo
    escribir_json(CONOCIDOS, c)


def mandar_minis(items):
    def una(it):
        archivo = it["id"].replace(".", "_")
        mini = bajar_imagen(it["mini_url"], os.path.join(MINIS, archivo + ".jpg"))
        grande = bajar_imagen(it["grande_url"], os.path.join(MINIS, archivo + "-g.jpg"))
        return it["id"], mini, grande
    with ThreadPoolExecutor(max_workers=6) as ex:
        for i, mini, grande in ex.map(una, items):
            print(json.dumps({"tipo": "mini", "id": i, "mini": mini, "grande": grande or mini}), flush=True)


def buscar(arg):
    try:
        o = json.loads(arg)
    except ValueError:
        o = {}
    movil = o.get("formato") == "celular"
    try:
        pag = max(1, min(500, int(o.get("pagina") or 1)))
    except (TypeError, ValueError):
        pag = 1
    q = str(o.get("q") or "").strip()[:100]
    ruta = str(o.get("ruta") or "")
    try:
        if movil:
            ruta = "/mobile/"
        elif ruta and not RE_RUTA.match(ruta):
            ruta = ""
        if not ruta and q and not movil:
            # La búsqueda de la web: si coincide con una etiqueta salta a ella (que sí tiene páginas)
            s, final = pagina_html("/search?" + urllib.parse.urlencode({"q": q}))
            ruta = final if RE_RUTA.match(final) else ""
            if not ruta:
                items = items_de(s, False)
                print(json.dumps({"tipo": "resultados", "pagina": 1, "ultima": 1, "total": len(items),
                                  "ruta": "", "items": items}), flush=True)
                anotar_conocidos(items)
                mandar_minis(items)
                print(json.dumps({"tipo": "fin"}), flush=True)
                return
            if pag == 1:
                hay_mas = "rel=next" in s
                items = items_de(s, False)
                salida_lista(items, pag, hay_mas, ruta)
                return
        if not ruta:
            ruta = "/"
        s, _ = pagina_html(ruta if pag == 1 else "%s%d/" % (ruta, pag))
        items = items_de(s, movil)
        # La portada no anuncia rel=next pero sí tiene /2/, /3/…
        hay_mas = "rel=next" in s or (ruta == "/" and len(items) > 0)
        salida_lista(items, pag, hay_mas, ruta)
    except Exception as e:
        print(json.dumps({"tipo": "error", "motivo": motivo_de(e)}, ensure_ascii=False), flush=True)


def salida_lista(items, pag, hay_mas, ruta):
    print(json.dumps({"tipo": "resultados", "pagina": pag, "ultima": pag + 1 if hay_mas and items else pag,
                      "total": len(items), "ruta": ruta, "items": items}), flush=True)
    anotar_conocidos(items)
    mandar_minis(items)
    print(json.dumps({"tipo": "fin"}), flush=True)


# ---------- detalle: vídeo de muestra, etiquetas, calidades ----------
def detalle(i):
    movil, slug = partir_id(i)
    cache = os.path.join(DETALLES, i.replace(".", "_") + ".json")
    d = leer_json(cache, None)
    if d:
        return d
    s, _ = pagina_html(("/mobile/" if movil else "/") + slug)
    m = re.search(r"<source src=(/media/\d+/[^ >]+?\.mp4) type=video/mp4>", s)
    tit = re.search(r"<h1><span>([^<]*)</span>", s)
    etq = []
    bloque = re.search(r'<ul class="subtags[^"]*">(.*?)</ul>', s, re.S)
    if bloque:
        for t, n in re.findall(r"<a href=/tag:([a-z0-9-]+)/>.*?<span>([^<]+)</span>", bloque.group(1), re.S):
            etq.append({"slug": t, "nombre": limpio(n)})
    cal = []
    for q, num, peso, w, h in re.findall(r'href=/dl/([a-z0-9]+)/(\d+) rel=nofollow.*?\(([\d.]+)\s*Mb\).*?(\d{3,5})x(\d{3,5}) mp4', s, re.S):
        cal.append({"q": q, "num": num, "mb": float(peso), "ancho": int(w), "alto": int(h)})
    if not cal:
        for q, num in re.findall(r"href=/dl/([a-z0-9]+)/(\d+)", s):
            cal.append({"q": q, "num": num, "mb": 0, "ancho": 0, "alto": 0})
    d = {"id": i, "video_url": m.group(1) if m else "", "titulo": limpio(tit.group(1)) if tit else slug,
         "etiquetas": etq, "calidades": cal}
    escribir_json(cache, d)
    return d


def previa(i):
    partir_id(i)
    try:
        d = detalle(i)
    except Exception as e:
        salir({"ok": False, "motivo": motivo_de(e)})
    video = ""
    if d.get("video_url"):
        ruta = os.path.join(PREVIAS, i.replace(".", "_") + ".mp4")
        if not (os.path.exists(ruta) and os.path.getsize(ruta) > 0):
            try:
                bajar_video(d["video_url"], ruta, MAX_PREVIA)
            except Exception:
                ruta = ""
        video = ruta
    salir({"ok": True, "id": i, "video": video, "titulo": d.get("titulo", ""),
           "etiquetas": d.get("etiquetas", []), "calidades": d.get("calidades", [])})


def bajar_video(url, destino, maximo):
    """Baja a un .part en la misma carpeta y lo renombra; solo mp4 de verdad."""
    os.makedirs(os.path.dirname(destino), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(destino), prefix=".motionbgs-", suffix=".part")
    try:
        with abrir(url, timeout=60) as r, os.fdopen(fd, "wb") as f:
            tipo = (r.headers.get("Content-Type") or "").split(";")[0].strip()
            if tipo != "video/mp4":
                raise RuntimeError("MotionBGS no entregó un vídeo.")
            largo = int(r.headers.get("Content-Length") or 0)
            if largo > maximo:
                raise RuntimeError("El vídeo es demasiado grande.")
            total = 0
            primero = True
            while True:
                b = r.read(1024 * 1024)
                if not b:
                    break
                if primero:
                    if b[4:8] != b"ftyp":
                        raise RuntimeError("MotionBGS no entregó un vídeo.")
                    primero = False
                total += len(b)
                if total > maximo:
                    raise RuntimeError("El vídeo es demasiado grande.")
                f.write(b)
        if total == 0:
            raise RuntimeError("La descarga llegó vacía.")
        os.chmod(tmp, 0o644)
        os.replace(tmp, destino)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def destino_de(i, grupo=None):
    movil, slug = partir_id(i)
    carpeta = CARPETAS.get(grupo) or (DESTINO_CEL if movil else DESTINO)
    return os.path.join(carpeta, "motionbgs-%s.mp4" % slug), movil


def descargar(i, grupo=None):
    movil, slug = partir_id(i)
    # Ya está en algún grupo: no se duplica (se cambia con «Mover a…»)
    for carpeta in CARPETAS.values():
        ya = os.path.join(carpeta, "motionbgs-%s.mp4" % slug)
        if os.path.exists(ya):
            salir({"ok": True, "ruta": ya, "celular": carpeta == DESTINO_CEL, "ya": True})
    destino, _ = destino_de(i, grupo)
    try:
        d = detalle(i)
    except Exception as e:
        salir({"ok": False, "motivo": motivo_de(e)})
    cal = d.get("calidades") or []
    if not cal:
        salir({"ok": False, "motivo": "Ese fondo no tiene descarga en MotionBGS."})
    # La pantalla es 1920×1080: HD basta (4K solo si no hay otra); en celular, la que haya
    orden = ["mhd", "hd", "m4k", "4k"] if movil else ["hd", "4k"]
    cal.sort(key=lambda c: orden.index(c["q"]) if c["q"] in orden else 99)
    elegida = cal[0]
    os.makedirs(os.path.dirname(destino), exist_ok=True)
    if shutil.disk_usage(os.path.dirname(destino)).free < LIBRE_MIN + elegida.get("mb", 0) * 1048576:
        salir({"ok": False, "motivo": "No hay espacio libre suficiente en el disco."})
    try:
        bajar_video("/dl/%s/%s/" % (elegida["q"], elegida["num"]), destino, MAX_VIDEO)
    except Exception as e:
        salir({"ok": False, "motivo": motivo_de(e)})
    c = leer_json(CONOCIDOS, {}).get(i, {})
    reg = leer_json(DESCARGAS, {})
    reg[i] = {"id": i, "titulo": d.get("titulo") or c.get("titulo", slug), "movil": movil,
              "mini_url": c.get("mini_url", ""), "grande_url": c.get("grande_url", ""),
              "calidad": elegida["q"].upper().lstrip("M"), "ancho": elegida.get("ancho", 0),
              "alto": elegida.get("alto", 0), "cuando": time.time()}
    escribir_json(DESCARGAS, reg)
    salir({"ok": True, "ruta": destino, "celular": movil})


# ---------- favoritos y descargados ----------
def fav(i, si):
    partir_id(i)
    f = leer_json(FAVS, {})
    if si:
        c = leer_json(CONOCIDOS, {}).get(i)
        if not c:
            salir({"ok": False, "motivo": "Ese fondo no salió en una búsqueda: búscalo otra vez."})
        f[i] = dict(c, cuando=time.time())
    else:
        f.pop(i, None)
    escribir_json(FAVS, f)
    salir({"ok": True})


def lista(arg):
    try:
        o = json.loads(arg)
    except ValueError:
        o = {}
    movil = o.get("formato") == "celular"
    items = []
    if o.get("tipo") == "favoritos":
        for i, d in sorted(leer_json(FAVS, {}).items(), key=lambda x: -float(x[1].get("cuando", 0))):
            if RE_ID.match(i) and bool(d.get("movil")) == movil:
                items.append({k: d.get(k, "") for k in ("id", "titulo", "calidad", "mini_url", "grande_url")}
                             | {"movil": movil})
    else:
        reg = leer_json(DESCARGAS, {})
        grupo = o.get("grupo")
        carpeta = CARPETAS[grupo] if grupo in CARPETAS else (DESTINO_CEL if movil else DESTINO)
        archivos = sorted(glob.glob(os.path.join(carpeta, "motionbgs-*.mp4")), key=os.path.getmtime, reverse=True)
        for ruta in archivos:
            slug = os.path.basename(ruta)[len("motionbgs-"):-4]
            i = ("m." if movil else "") + slug
            if not RE_ID.match(i):
                continue
            d = reg.get(i, {})
            items.append({"id": i, "titulo": d.get("titulo") or slug.replace("-", " ").title(),
                          "calidad": d.get("calidad", ""), "movil": movil, "archivo": ruta,
                          "mini_url": d.get("mini_url", ""), "grande_url": d.get("grande_url", "")})
    print(json.dumps({"tipo": "resultados", "pagina": 1, "ultima": 1, "total": len(items), "ruta": "",
                      "items": items}, ensure_ascii=False), flush=True)
    anotar_conocidos([{k: v for k, v in it.items() if k != "archivo"} for it in items])

    def una(it):
        archivo = it["id"].replace(".", "_")
        mini = bajar_imagen(it["mini_url"], os.path.join(MINIS, archivo + ".jpg")) if it.get("mini_url") else ""
        grande = bajar_imagen(it["grande_url"], os.path.join(MINIS, archivo + "-g.jpg")) if it.get("grande_url") else ""
        if not mini and it.get("archivo"):
            # Sin datos de la web: un fotograma del propio vídeo
            mini = os.path.join(MINIS, archivo + "-local.jpg")
            if not os.path.exists(mini):
                os.makedirs(MINIS, exist_ok=True)
                subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", "1", "-i", it["archivo"], "-frames:v", "1",
                                "-vf", "scale=640:-2", mini], capture_output=True, timeout=20, env=SIN_TRADUCIR)
            if not os.path.exists(mini):
                mini = ""
        return it["id"], mini, grande or mini
    with ThreadPoolExecutor(max_workers=6) as ex:
        for i, mini, grande in ex.map(una, items):
            print(json.dumps({"tipo": "mini", "id": i, "mini": mini, "grande": grande}), flush=True)
    print(json.dumps({"tipo": "fin"}), flush=True)


def main():
    a = sys.argv[1:]
    if a and a[0] == "buscar" and len(a) == 2:
        buscar(a[1])
    elif a and a[0] == "previa" and len(a) == 2:
        previa(a[1])
    elif a and a[0] == "descargar" and (len(a) == 2 or (len(a) == 3 and a[2] in CARPETAS)):
        descargar(a[1], a[2] if len(a) == 3 else None)
    elif a and a[0] == "fav" and len(a) == 3 and a[2] in ("si", "no"):
        fav(a[1], a[2] == "si")
    elif a and a[0] == "lista" and len(a) == 2:
        lista(a[1])
    elif a and a[0] == "limpiar":
        shutil.rmtree(RUN, ignore_errors=True)
        salir({"ok": True})
    else:
        print(__doc__, file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    try:
        main()
    except BrokenPipeError:
        pass
