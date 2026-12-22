"""Crea un acceso en el menú del usuario. La instalación sigue al repositorio local."""
from pathlib import Path
import os
import re
import shutil
import ssl
import subprocess
import sys


def desktop(directory):
    folder = str(directory)
    if any(c in folder for c in ('\n','\r','"','%','\\','$','\x60')):
        raise ValueError("Guarda Dupla en una ruta sin símbolos especiales.")
    script = f"{folder}/escritorio.py"
    command = script if re.fullmatch(r"[a-zA-Z0-9_./+-]+",script) else f'"{script}"'
    return f"""[Desktop Entry]
Type=Application
Name=Dupla
Comment=Comparte teclado, mouse, portapapeles y pantalla entre dos escritorios Niri
Exec=/usr/bin/python3 -B {command}
Icon={folder}/marca.svg
Terminal=false
Categories=Network;
Keywords=Dupla;Friday;AIO;Mouse;Niri;
StartupNotify=false
"""


def main():
    if os.geteuid()==0:
        raise SystemExit("Usa tu usuario de escritorio, sin sudo.")
    dest = Path(os.getenv("XDG_DATA_HOME") or Path.home()/".local/share")/"applications"
    dest.mkdir(parents=True,exist_ok=True)
    file = dest/"local.niri.Dupla.desktop"
    if sys.argv[1:] == ["--quitar"]:
        file.unlink(missing_ok=True)
        print("Acceso de Dupla retirado.")
        return
    if not getattr(ssl,"HAS_PSK",False):
        raise SystemExit("Falta Python 3.13 o superior con TLS-PSK.")
    if not Path("/usr/bin/python3").is_file():
        raise SystemExit("Se necesita Python del sistema en /usr/bin.")
    root = Path(__file__).resolve().parent
    if file.is_symlink():
        raise SystemExit("Revisa el enlace del menú antes de continuar.")
    file.write_text(desktop(root))
    if shutil.which("update-desktop-database"):
        subprocess.run(["update-desktop-database",str(dest)], check=False)
    print("Dupla instalada. Abre el cajón con Super + A y busca Dupla.")
    missing = [cmd for cmd in ("niri","qs","ip","wl-copy","wl-paste") if not shutil.which(cmd)]
    if missing:
        print("Revisa estas dependencias:",", ".join(missing))
    try:
        import PIL
    except ImportError:
        print("El portapapeles necesita python-pillow.")


if __name__ == "__main__":
    main()
