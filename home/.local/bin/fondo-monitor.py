#!/usr/bin/env python3
"""Fondo de cada monitor y de qué monitor salen los colores del escritorio.

  fondo-monitor.py lista                       JSON: monitores conectados con su fondo (lo leen fondo y galería)
  fondo-monitor.py poner <conector> <archivo>  fondo propio de ese monitor (imagen, vídeo o GIF)
  fondo-monitor.py poner <conector> -          "Igual que el escritorio": vuelve al fondo principal
  fondo-monitor.py colores <conector|->        los colores salen del fondo de ese monitor (- = del principal)
  fondo-monitor.py imagen-colores              imagen para matugen si no es la del principal (si no, nada)

El monitor principal (niri.principal de Ajustes, si no la pantalla del portátil, si no el primero) no tiene fondo
propio: su fondo es el de Escritorio (wallpaper.sh), el mismo sitio. Los demás se guardan por "Marca Modelo Serie"
(como Ajustes → Pantalla; sin marca ni modelo, por conector), así al volver a conectarlo recupera su fondo.
Archivo: ~/.config/quickshell/fondo/por-monitor.json = {"monitores": {id: {ruta, fija, vertical, conector}}, "colores": id}
"vertical" = orientación del monitor al ponerlo: si se gira, muestra el principal hasta girarlo otra vez.
Login y bloqueo siguen usando el fondo principal; los colores (matugen) salen del monitor elegido.
"""
import fcntl, json, os, re, subprocess, sys, tempfile

HOME = os.path.expanduser("~")
ARCHIVO = os.path.join(HOME, ".config/quickshell/fondo/por-monitor.json")
AJUSTES = os.path.join(HOME, ".config/quickshell/ajustes/ajustes.json")
BIN = os.path.join(HOME, ".local/bin")
SIN_TRADUCIR = dict(os.environ, LC_ALL="C.UTF-8")
RE_CONECTOR = re.compile(r"^[A-Za-z0-9._-]{1,40}$")


def leer(ruta, defecto):
    try:
        with open(ruta, encoding="utf-8") as f:
            d = json.load(f)
        return d if isinstance(d, type(defecto)) else defecto
    except Exception:
        return defecto


def estado():
    d = leer(ARCHIVO, {})
    if "monitores" not in d:                     # formato del primer día: {conector: {ruta, fija, vertical}}
        d = {"monitores": {k: dict(v, conector=k) for k, v in d.items() if isinstance(v, dict) and v.get("ruta")}}
    if not isinstance(d.get("monitores"), dict):
        d["monitores"] = {}
    if not isinstance(d.get("colores"), str):
        d["colores"] = ""
    return d


def guardar(d):
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(ARCHIVO), prefix=".por-monitor.")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(d, f, ensure_ascii=False, indent=1)
    os.chmod(tmp, 0o644)
    os.replace(tmp, ARCHIVO)


def dato(t):
    return t if t and t != "Unknown" else ""


def salidas():
    try:
        r = subprocess.run(["niri", "msg", "-j", "outputs"], capture_output=True, text=True, timeout=5, env=SIN_TRADUCIR)
        d = json.loads(r.stdout)
    except Exception:
        return []
    elegida = str(leer(AJUSTES, {}).get("niri.principal") or "")
    l = []
    for nombre, o in sorted(d.items()):
        lg = o.get("logical")
        if not lg:                                   # apagada
            continue
        marca, modelo = dato(o.get("make")), dato(o.get("model"))
        ident = "%s %s %s" % (marca, modelo, o.get("serial") or "Unknown") if marca and modelo else nombre
        esc = float(lg.get("scale") or 1)
        l.append({
            "conector": nombre, "id": ident,
            "nombre": "Portátil" if nombre.startswith("eDP") else (modelo or ("Monitor virtual" if nombre.startswith("Virtual") else nombre)),
            "ancho": round(lg["width"] * esc), "alto": round(lg["height"] * esc),
            "vertical": lg["height"] > lg["width"], "principal": False,
            "coincide": bool(elegida) and (elegida == nombre or (modelo and modelo in elegida)),
        })
    # El mismo orden que Principal.qml: el de Ajustes, la pantalla del portátil, la primera
    p = next((m for m in l if m["coincide"]), None) or next((m for m in l if m["conector"].startswith("eDP")), None) or (l[0] if l else None)
    for m in l:
        m["principal"] = m is p
        del m["coincide"]
    return l


def propio_de(m, d):
    """El fondo propio que muestra ahora este monitor, o None (igual que el escritorio)."""
    if m["principal"]:
        return None
    p = d["monitores"].get(m["id"])
    if not p or not os.path.exists(p.get("ruta", "")):
        return None
    if "vertical" in p and p["vertical"] != m["vertical"]:
        return None
    return p


def de_colores(l, d):
    """Monitor del que salen los colores: el elegido si está conectado y tiene fondo propio; si no, el principal."""
    m = next((m for m in l if m["id"] == d["colores"]), None)
    return m if m and propio_de(m, d) else next((m for m in l if m["principal"]), None)


def imagen_colores(l, d):
    m = de_colores(l, d)
    p = propio_de(m, d) if m else None
    return (p.get("fija") or p["ruta"]) if p else ""


def lista():
    d, l = estado(), salidas()
    c = de_colores(l, d)
    l.sort(key=lambda m: (not m["principal"], m["conector"]))     # el principal primero
    for m in l:
        p = propio_de(m, d)
        m["propio"] = {"ruta": p["ruta"], "fija": p.get("fija", "")} if p else None
        g = d["monitores"].get(m["id"]) if not m["principal"] else None
        # El que tiene guardado aunque ahora no se vea (girado): el módulo fondo compara la orientación en vivo
        m["guardado"] = {"ruta": g["ruta"], "fija": g.get("fija", ""), "vertical": g.get("vertical")} \
            if g and os.path.exists(g.get("ruta", "")) else None
        m["colores"] = c is not None and m["id"] == c["id"]
    print(json.dumps({"monitores": l, "colores": c["conector"] if c else "", "eleccionColores": d["colores"]}, ensure_ascii=False))


def recolorear(antes, l, d):
    """Si cambió la imagen de la que salen los colores, matugen otra vez (aparte: recarga Quickshell)."""
    ahora = imagen_colores(l, d)
    if ahora != antes:
        subprocess.Popen([os.path.join(BIN, "colores-aplicar.sh")], start_new_session=True,
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main():
    a = sys.argv[1:]
    if a == ["lista"]:
        return lista()
    if a == ["imagen-colores"]:
        print(imagen_colores(salidas(), estado()))
        return
    if not a or a[0] not in ("poner", "colores") or len(a) != (3 if a[0] == "poner" else 2):
        print(__doc__.strip().split("\n\n")[0], file=sys.stderr)
        sys.exit(2)
    conector = a[1]
    if conector != "-" and not RE_CONECTOR.match(conector):
        sys.exit("conector no válido")
    l = salidas()
    m = next((m for m in l if m["conector"] == conector), None)
    if conector != "-" and not m:
        sys.exit("ese monitor no está conectado: " + conector)

    if a[0] == "poner":
        ruta = a[2]
        if m["principal"]:
            sys.exit("es el monitor principal: su fondo es el de Escritorio (wallpaper.sh)")
        fija = ""
        if ruta != "-":
            if not os.path.isfile(ruta):
                sys.exit("no existe: " + ruta)
            ruta = os.path.realpath(ruta)
            fija = subprocess.run([os.path.join(BIN, "fondo-fotograma.sh"), ruta], capture_output=True, text=True,
                                  check=True, env=SIN_TRADUCIR).stdout.strip()

    with open(ARCHIVO + ".lock", "w") as cerrojo:
        fcntl.flock(cerrojo, fcntl.LOCK_EX)
        d = estado()
        antes = imagen_colores(l, d)
        if a[0] == "poner":
            if ruta == "-":
                d["monitores"].pop(m["id"], None)
                if d["colores"] == m["id"]:          # sin fondo propio, sus colores serían los del principal
                    d["colores"] = ""
            else:
                d["monitores"][m["id"]] = {"ruta": ruta, "fija": fija, "vertical": m["vertical"], "conector": conector}
        else:
            d["colores"] = "" if conector == "-" or m["principal"] else m["id"]
        guardar(d)
    recolorear(antes, l, d)


if __name__ == "__main__":
    main()
