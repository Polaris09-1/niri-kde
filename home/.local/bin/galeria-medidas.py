#!/usr/bin/env python3
# galeria-medidas.py <archivo>… — ancho y alto de cada fondo (imagen, GIF o vídeo), en JSON {ruta: [ancho, alto]}.
# La galería lo usa para separar los fondos de escritorio (horizontales) de los de celular (verticales).
# Caché en ~/.cache/galeria/medidas.json por ruta + fecha de modificación: la segunda vez es instantáneo.
# Vídeos con ffprobe (tiene en cuenta la rotación de los grabados con el celular); imágenes con magick -ping.
import json, os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

CACHE = os.path.join(os.path.expanduser("~"), ".cache", "galeria", "medidas.json")
VIDEO = (".mp4", ".webm", ".mkv", ".mov")
SIN_TRADUCIR = dict(os.environ, LC_ALL="C.UTF-8")


def medir(ruta):
    try:
        if ruta.lower().endswith(VIDEO):
            r = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
                                "stream=width,height:stream_side_data=rotation", "-of", "json", ruta],
                               capture_output=True, text=True, timeout=15, env=SIN_TRADUCIR)
            s = json.loads(r.stdout)["streams"][0]
            w, h = int(s["width"]), int(s["height"])
            rot = 0
            for d in s.get("side_data_list", []) or []:
                if "rotation" in d:
                    rot = int(d["rotation"])
            if abs(rot) % 180 == 90:
                w, h = h, w
            return [w, h]
        r = subprocess.run(["magick", "identify", "-ping", "-format", "%w %h\n", ruta + "[0]"],
                           capture_output=True, text=True, timeout=15, env=SIN_TRADUCIR)
        w, h = r.stdout.split("\n")[0].split()
        return [int(w), int(h)]
    except Exception:
        return None


def main():
    rutas = [r for r in sys.argv[1:] if os.path.isfile(r)]
    try:
        with open(CACHE, encoding="utf-8") as f:
            cache = json.load(f)
    except Exception:
        cache = {}
    salida, faltan = {}, []
    for r in rutas:
        c = cache.get(r)
        m = os.path.getmtime(r)
        if c and c.get("m") == m:
            salida[r] = c["d"]
        else:
            faltan.append((r, m))
    if faltan:
        with ThreadPoolExecutor(max_workers=4) as ex:
            for (r, m), d in zip(faltan, ex.map(lambda x: medir(x[0]), faltan)):
                if d:
                    salida[r] = d
                    cache[r] = {"m": m, "d": d}
        # Fuera lo que ya no existe
        cache = {k: v for k, v in cache.items() if os.path.exists(k)}
        os.makedirs(os.path.dirname(CACHE), exist_ok=True)
        tmp = CACHE + ".tmp%d" % os.getpid()
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(cache, f)
        os.replace(tmp, CACHE)
    print(json.dumps(salida))


if __name__ == "__main__":
    main()
