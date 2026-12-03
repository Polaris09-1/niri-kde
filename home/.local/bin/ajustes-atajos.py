#!/usr/bin/env python3
"""ajustes-atajos.py — lista los atajos de niri en JSON para la app de Ajustes (sección Atajos).

Lee ~/.config/niri/config.kdl y sus "include" en el orden en que niri los carga (un include se lee donde
aparece). Para cada bloque `binds` devuelve sus atajos; si una tecla se repite, manda el último (niri hace lo
mismo entre archivos). No cambia nada: los atajos propios los escribe la app en ajustes.kdl.

Salida: [{"tecla", "accion", "args", "titulo", "bloqueado", "archivo", "orden"}], solo los que valen al final.
"titulo" = hotkey-overlay-title (null = oculto en la ayuda de niri; "" = sin título).
"""
import json
import os
import sys

BASE = os.path.expanduser("~/.config/niri")


def quitar_comentarios(t):
    """Quita // y /* */ fuera de cadenas, y los nodos anulados con /- de una sola línea."""
    out, i, n = [], 0, len(t)
    en_cadena = False
    while i < n:
        c = t[i]
        if en_cadena:
            out.append(c)
            if c == "\\" and i + 1 < n:
                out.append(t[i + 1]); i += 2; continue
            if c == '"':
                en_cadena = False
            i += 1; continue
        if c == "r" and t.startswith('r#"', i):          # cadena cruda r#"…"#
            j = t.find('"#', i + 3)
            j = n if j < 0 else j + 2
            out.append(t[i:j]); i = j; continue
        if c == '"':
            en_cadena = True; out.append(c); i += 1; continue
        if t.startswith("//", i):
            j = t.find("\n", i)
            i = n if j < 0 else j; continue
        if t.startswith("/*", i):
            j = t.find("*/", i + 2)
            i = n if j < 0 else j + 2; continue
        out.append(c); i += 1
    return "".join(out)


def cerrar(t, i):
    """t[i] == '{': índice del '}' que lo cierra (respeta cadenas)."""
    prof, n, en_cadena = 0, len(t), False
    while i < n:
        c = t[i]
        if en_cadena:
            if c == "\\": i += 2; continue
            if c == '"': en_cadena = False
        elif c == '"': en_cadena = True
        elif c == "{": prof += 1
        elif c == "}":
            prof -= 1
            if prof == 0: return i
        i += 1
    return n - 1


def fichas(s):
    """Parte 'a "b c" d=e' respetando comillas (con escapes)."""
    r, i, n = [], 0, len(s)
    while i < n:
        if s[i].isspace(): i += 1; continue
        j, cur, en_cadena = i, [], False
        while j < n and (en_cadena or not s[j].isspace()):
            c = s[j]
            if en_cadena:
                if c == "\\" and j + 1 < n:
                    sig = s[j + 1]
                    cur.append({"n": "\n", "t": "\t"}.get(sig, sig)); j += 2; continue
                if c == '"': en_cadena = False; j += 1; continue
                cur.append(c)
            elif c == '"':
                en_cadena = True
            else:
                cur.append(c)
            j += 1
        r.append("".join(cur)); i = j
    return r


def nodos(t):
    """Nodos de nivel superior de un texto KDL sin comentarios: [(cabecera, cuerpo o None)]."""
    r, i, n = [], 0, len(t)
    while i < n:
        while i < n and (t[i].isspace() or t[i] == ";"): i += 1
        if i >= n: break
        j, en_cadena = i, False
        while j < n:
            c = t[j]
            if en_cadena:
                if c == "\\": j += 2; continue
                if c == '"': en_cadena = False
            elif c == '"': en_cadena = True
            elif c in "{\n;": break
            j += 1
        cab = t[i:j].strip()
        if j < n and t[j] == "{":
            k = cerrar(t, j)
            r.append((cab, t[j + 1:k])); i = k + 1
        else:
            r.append((cab, None)); i = j + 1
    return r


def leer(ruta, salida, visto):
    ruta = os.path.realpath(ruta)
    if ruta in visto or not os.path.isfile(ruta): return
    visto.add(ruta)
    t = quitar_comentarios(open(ruta, encoding="utf-8").read())
    nombre = os.path.basename(ruta)
    for cab, cuerpo in nodos(t):
        if cab.startswith("/-"): continue
        f = fichas(cab)
        if not f: continue
        if f[0] == "include":
            dest = [x for x in f[1:] if "=" not in x]
            if dest:
                d = os.path.expanduser(dest[0])
                leer(d if os.path.isabs(d) else os.path.join(os.path.dirname(ruta), d), salida, visto)
        elif f[0] == "binds" and cuerpo is not None:
            for bcab, bcuerpo in nodos(cuerpo):
                if bcab.startswith("/-") or bcuerpo is None: continue
                bf = fichas(bcab)
                if not bf: continue
                props = dict(x.split("=", 1) for x in bf[1:] if "=" in x)
                acciones = [fichas(a) for a in partir(bcuerpo)]
                acciones = [a for a in acciones if a]
                if not acciones: continue
                titulo = props.get("hotkey-overlay-title")
                salida.append({
                    "tecla": bf[0],
                    "accion": acciones[0][0],
                    "args": acciones[0][1:],
                    "titulo": None if titulo == "null" else (titulo or ""),
                    "bloqueado": props.get("allow-when-locked") == "true",
                    "archivo": nombre,
                })


def partir(cuerpo):
    """Acciones de un atajo separadas por ';' fuera de cadenas."""
    r, cur, en_cadena, i = [], [], False, 0
    while i < len(cuerpo):
        c = cuerpo[i]
        if en_cadena:
            cur.append(c)
            if c == "\\" and i + 1 < len(cuerpo): cur.append(cuerpo[i + 1]); i += 2; continue
            if c == '"': en_cadena = False
        elif c == '"': en_cadena = True; cur.append(c)
        elif c in ";\n":
            if "".join(cur).strip(): r.append("".join(cur).strip())
            cur = []
        else: cur.append(c)
        i += 1
    if "".join(cur).strip(): r.append("".join(cur).strip())
    return r


def normal(tecla):
    """Clave de comparación: modificadores sin orden ni mayúsculas, Mod = Super."""
    partes = tecla.split("+")
    mods = sorted({"super" if p.lower() in ("mod", "super", "win") else p.lower() for p in partes[:-1]})
    return "+".join(mods + [partes[-1].lower()])


def main():
    todos = []
    leer(os.path.join(BASE, "config.kdl"), todos, set())
    final = {}
    for i, b in enumerate(todos):
        b["orden"] = i
        k = normal(b["tecla"])
        if k in final: b["reemplaza"] = final[k]["archivo"]
        final[k] = b
    lista = sorted(final.values(), key=lambda b: b["orden"])
    for b in lista: b["clave"] = normal(b["tecla"])
    json.dump(lista, sys.stdout, ensure_ascii=False)


if __name__ == "__main__":
    main()
