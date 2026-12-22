"""Adapt a temporary checkout only. Comparison mode never writes to the desktop."""
import argparse
import json
from pathlib import Path
import os
import pwd
import shutil
import subprocess
import tempfile
import re

BASE = Path(__file__).resolve().parents[1]
PIN = (BASE / "profiles/niri-kde.commit").read_text().strip()
REPO = "https://github.com/Polaris09-1/niri-kde.git"
THEME = "https://github.com/Keyitdev/sddm-astronaut-theme.git"
THEME_PIN = "abb3163c724935af888ba5ea9ac0c4f22afd8048"
KEY = ".config/niri/config.kdl"


def run(*args, **opts):
    return subprocess.run(args, check=True, **opts)


def fetch(dest, url, pin, local=None):
    if not re.fullmatch(r"[0-9a-f]{40}", pin):
        raise ValueError("Referencia Git incorrecta")
    dest.mkdir(mode=0o700)
    if local:
        # git archive ignores dirty and untracked files in the laptop checkout.
        tar = subprocess.check_output(["git", "-C", local, "archive", pin])
        run("tar", "-x", "-C", dest, input=tar)
        return
    run("git", "init", "-q", dest)
    run("git", "-C", dest, "fetch", "-q", "--depth=1", url, pin)
    head = subprocess.check_output(["git", "-C", dest, "rev-parse", "FETCH_HEAD"], text=True)
    if head.strip() != pin:
        raise ValueError("La revisión descargada no coincide")
    run("git", "-C", dest, "checkout", "-q", "--detach", pin)
    shutil.rmtree(dest / ".git")


def package_names(*files):
    result = {}
    for file in files:
        for line in file.read_text().splitlines():
            for item in line.partition("#")[0].split():
                if not re.fullmatch(r"[a-z0-9][a-z0-9+._-]*", item):
                    raise ValueError("Nombre de paquete inválido")
                result[item] = None
    return list(result)


def paths(src):
    for name in (src / "archivos.txt").read_text().splitlines():
        if not name.strip() or name.lstrip().startswith("#"):
            continue
        if not name.startswith((".config/", ".local/")) or ".." in Path(name).parts:
            raise ValueError("Ruta inesperada en archivos.txt")
        entry = src / "home" / name
        if not entry.exists() and not entry.is_symlink():
            raise ValueError(f"Falta {name}")
        for file in (sorted(entry.rglob("*")) if entry.is_dir() else [entry]):
            if file.is_symlink() and not file.resolve().is_relative_to((src / "home").resolve()):
                raise ValueError("Enlace fuera del escritorio")
            if file.is_file() or file.is_symlink():
                yield file.relative_to(src / "home")


def compare(src, home):
    account = pwd.getpwuid(os.getuid())
    words = account.pw_gecos.split(",")[0].split()
    name = words[0] if words else account.pw_name[0].upper() + account.pw_name[1:]
    counts = dict(igual=0, distinto=0, ausente=0)
    for rel in paths(src):
        a, b = src / "home" / rel, home / rel
        if not b.exists() and not b.is_symlink():
            result = "ausente"
        elif a.is_symlink() or b.is_symlink():
            result = "igual" if a.is_symlink() and b.is_symlink() and os.readlink(a) == os.readlink(b) else "distinto"
        elif b.is_file():
            data = a.read_bytes()
            if b"\0" not in data:
                data = data.replace(b"@HOME@", os.fsencode(home)).replace(b"@NOMBRE@", name.encode())
            result = "igual" if data == b.read_bytes() else "distinto"
        else:
            result = "distinto"
        counts[result] += 1
        if result != "igual":
            print(result, rel)
    print("Revisión", PIN, counts)
    for extra in (".config/niri/extras.kdl", ".config/nvim", "Pictures/wallpapers"):
        if (home / extra).exists():
            print("Fuera del manifiesto, se conserva en origen", extra)
    print("Solo compara archivos del manifiesto. Los colores generados pueden diferir.")
    return counts


def configure_gallery(src):
    """Hide optional adult content on first install. Only work on the staged desktop."""
    folder = src / "home/.config/quickshell/galeria"
    config = folder / "ajustes.json"
    if config.is_symlink() or not config.resolve().is_relative_to((src / "home").resolve()):
        raise ValueError("Ruta de ajustes de galería no válida")
    settings = json.loads(config.read_text(encoding="utf-8"))
    if not isinstance(settings, dict) or not isinstance(settings.get("seccion18"), bool):
        raise ValueError("Formato de galería no reconocido")
    settings.update(seccion18=False, whDifuminar=True, whDifuminarExpuesto=True)
    allowed = {"seccion18", "whCategorias", "whDifuminar", "whDifuminarExpuesto",
               "whFormato", "whOrden", "whPeriodo", "whSoloGrandes", "whTamano"}
    settings = {k: v for k, v in settings.items() if k in allowed}
    config.write_text(json.dumps(settings, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def adapt(src):
    if (src / "paquetes.txt").read_bytes() != (BASE / "profiles/niri-packages.txt").read_bytes():
        raise ValueError("El manifiesto de paquetes difiere de la versión revisada")
    config = (src / "home" / KEY).read_text()
    if not any(line.strip().startswith("Mod+Shift+W ") and "galeria-abrir.sh" in line
               for line in config.splitlines()):
        raise ValueError("No se reconoce la tecla de la galería")
    if (src / "sddm/sddm-astronaut-theme.commit").read_text().strip() != THEME_PIN:
        raise ValueError("Cambió la versión del tema")
    configure_gallery(src)
    patch = BASE / "profiles/intel-video.patch"
    run("git", "apply", "--check", patch, cwd=src)
    run("git", "apply", patch, cwd=src)
    for script in ("fondo-arrancar.sh", "fondo-optimizar.sh"):
        run("bash", "-n", src / "home/.local/bin" / script)


def prepare(work):
    src, theme = work / "niri-kde", work / "theme"
    fetch(src, REPO, PIN)
    list(paths(src))
    adapt(src)
    fetch(theme, THEME, THEME_PIN)
    run("git", "apply", "--check", src / "sddm/sddm-astronaut-theme.patch", cwd=theme)
    run("git", "apply", src / "sddm/sddm-astronaut-theme.patch", cwd=theme)
    if not (theme / "Tarjeta.qml").is_file() or not (theme / "Backgrounds").is_dir():
        raise ValueError("Tema SDDM incompleto")
    print("Escritorio y tema preparados en una copia temporal.")


def main():
    parser = argparse.ArgumentParser()
    cmd = parser.add_mutually_exclusive_group(required=True)
    cmd.add_argument("--compare", action="store_true", help="comparar archivos, sin instalar")
    cmd.add_argument("--prepare", type=Path, help=argparse.SUPPRESS)
    cmd.add_argument("--packages", action="store_true")
    parser.add_argument("--local", type=Path, help="repositorio local para comparar")
    args = parser.parse_args()
    if args.compare:
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp) / "niri-kde"
            fetch(repo, REPO, PIN, args.local)
            compare(repo, Path.home())
    elif args.packages:
        print(*package_names(BASE / "profiles/niri-packages.txt", BASE / "profiles/aio-packages.txt"), sep="\n")
    else:
        prepare(args.prepare.resolve())


if __name__ == "__main__":
    main()
