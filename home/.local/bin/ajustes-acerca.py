#!/usr/bin/env python3
"""Ajustes → Acerca de: datos del equipo en JSON (solo lectura, no cambia nada).
Sin números de serie ni identificadores de la máquina. El nombre del equipo sí sale (es el que ve la red)."""
import json
import os
import platform
import re
import shutil
import subprocess
import time


def leer(ruta):
    try:
        with open(ruta, encoding="utf-8", errors="replace") as f:
            return f.read().strip()
    except OSError:
        return ""


def correr(args):
    try:
        return subprocess.run(args, capture_output=True, text=True, timeout=5).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def gb(bytes_):
    return round(bytes_ / 1024 ** 3, 1)


def modelo():
    fam = leer("/sys/class/dmi/id/product_family")
    nombre = leer("/sys/class/dmi/id/product_name")
    # "ASUS TUF Gaming A15 FA507NU_FA507NU" → "ASUS TUF Gaming A15 (FA507NU)"
    m = re.match(r"^(.*?)\s+(\S+?)_\2$", nombre)
    if m:
        return "%s (%s)" % (m.group(1), m.group(2))
    return nombre or fam or "Equipo"


def procesador():
    for l in leer("/proc/cpuinfo").splitlines():
        if l.startswith("model name"):
            return re.sub(r"\s+", " ", l.split(":", 1)[1]).strip()
    return platform.processor()


def graficas():
    l = []
    base = "/sys/bus/pci/devices"
    lspci = {}
    for linea in correr(["lspci", "-mm"]).splitlines():
        p = re.findall(r'"([^"]*)"', linea)
        ranura = linea.split()[0] if linea else ""
        if len(p) >= 3 and re.search(r"VGA|3D|Display", p[0]):
            lspci[ranura] = (p[1], p[2])
    for ranura, (marca, disp) in lspci.items():
        # El nombre comercial va entre corchetes: "AD107M [GeForce RTX 4050 Max-Q / Mobile]"
        m = re.search(r"\[([^\]]+)\]", disp)
        nombre = m.group(1) if m else disp
        marca = "NVIDIA" if "NVIDIA" in marca else "AMD" if ("AMD" in marca or "ATI" in marca) else "Intel" if "Intel" in marca else marca
        enlace = os.path.join(base, "0000:" + ranura, "driver")
        driver = os.path.basename(os.readlink(enlace)) if os.path.islink(enlace) else ""
        l.append({"nombre": marca + " " + nombre, "driver": driver or "sin driver"})
    return l


def memoria():
    m = re.search(r"MemTotal:\s+(\d+)", leer("/proc/meminfo"))
    return gb(int(m.group(1)) * 1024) if m else 0


def disco():
    try:
        u = shutil.disk_usage("/")
        return {"total": gb(u.total), "usado": gb(u.used), "libre": gb(u.free)}
    except OSError:
        return None


def encendido():
    try:
        s = int(float(leer("/proc/uptime").split()[0]))
    except (ValueError, IndexError):
        return ""
    d, s = divmod(s, 86400)
    h, s = divmod(s, 3600)
    m = s // 60
    partes = []
    if d:
        partes.append("%d día%s" % (d, "" if d == 1 else "s"))
    if h:
        partes.append("%d h" % h)
    if not d:
        partes.append("%d min" % m)
    return " ".join(partes)


def sistema():
    d = {}
    for l in leer("/etc/os-release").splitlines():
        if "=" in l:
            k, v = l.split("=", 1)
            d[k] = v.strip('"')
    return d.get("PRETTY_NAME", "Linux")


def version(args, patron):
    m = re.search(patron, correr(args))
    return m.group(1) if m else ""


def paquetes():
    n = len([x for x in correr(["pacman", "-Qq"]).splitlines() if x])
    f = len([x for x in correr(["flatpak", "list", "--app", "--columns=application"]).splitlines() if x]) if shutil.which("flatpak") else 0
    return {"pacman": n, "flatpak": f}


def bateria():
    for b in sorted(os.listdir("/sys/class/power_supply")) if os.path.isdir("/sys/class/power_supply") else []:
        p = "/sys/class/power_supply/" + b
        if leer(p + "/type") == "Battery":
            lleno = leer(p + "/energy_full") or leer(p + "/charge_full")
            diseno = leer(p + "/energy_full_design") or leer(p + "/charge_full_design")
            try:
                return {"salud": round(100 * int(lleno) / int(diseno)), "ciclos": int(leer(p + "/cycle_count") or -1)}
            except (ValueError, ZeroDivisionError):
                return None
    return None


inicio = time.time()
print(json.dumps({
    "modelo": modelo(),
    "fabricante": leer("/sys/class/dmi/id/sys_vendor"),
    "nombreEquipo": platform.node(),
    "procesador": procesador(),
    "nucleos": os.cpu_count(),
    "graficas": graficas(),
    "memoria": memoria(),
    "disco": disco(),
    "bateria": bateria(),
    "sistema": sistema(),
    "kernel": platform.release(),
    "niri": version(["niri", "--version"], r"niri (\S+)"),
    "quickshell": version(["qs", "--version"], r"Quickshell (\S+)"),
    "paquetes": paquetes(),
    "encendido": encendido(),
}, ensure_ascii=False))
