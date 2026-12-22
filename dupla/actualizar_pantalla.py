"""Actualiza solo el catálogo y el controlador de pantalla de instalaciones previas."""
import hashlib
import os
from pathlib import Path
import shutil
import tempfile

SOURCE = Path(__file__).resolve().parents[1] / "home/.config/quickshell"
PREVIOUS = {
    "bloqueo/shell.qml": "f8a720b5b776a9a4d68ccd2e696b96eb2099be95059fcf9512ef9214cda3603c",
    "ajustes/Catalogo.qml": "5a96d67b46eadaea4300f2606fbe0cba70ef3cd0169ce04db552ef45c9261f97",
}


def replace(path, data):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as file:
        temp = Path(file.name)
        file.write(data)
    try:
        shutil.copymode(path, temp)
        os.replace(temp, path)
    finally:
        temp.unlink(missing_ok=True)


def update(home):
    target = home / ".config/quickshell"
    changes = {}
    for name, digest in PREVIOUS.items():
        path = target / name
        if path.is_symlink() or not path.is_file():
            raise ValueError(f"Revisa la instalación de Quickshell en {path}")
        old, new = path.read_bytes(), (SOURCE / name).read_bytes()
        if old == new:
            continue
        if hashlib.sha256(old).hexdigest() != digest:
            raise ValueError(f"Tu versión es diferente en {path}. No se modificó nada.")
        changes[name] = old, new
    if not changes:
        print("Los ajustes de pantalla ya están al día.")
        return
    base = home / ".local/state/niri-dupla"
    base.mkdir(mode=0o700, parents=True, exist_ok=True)
    backup = Path(tempfile.mkdtemp(prefix="pantalla-", dir=base))
    print("Respaldo en", backup)
    for name in changes:
        (backup / name).parent.mkdir()
        shutil.copy2(target / name, backup / name)
    done = []
    try:
        for name, (old, new) in changes.items():
            path = target / name
            if path.is_symlink() or path.read_bytes() != old:
                raise ValueError(f"El archivo cambió durante la actualización. Revisa {path}")
            replace(path, new)
            done.append(name)
    except BaseException:
        for name in reversed(done):
            replace(target / name, changes[name][0])
        raise
    print("Cierra la sesión de escritorio y vuelve a entrar. Ve a Ajustes → Energía → Inactividad.")


if __name__ == "__main__":
    if os.geteuid() == 0:
        raise SystemExit("Ejecuta como usuario normal, sin sudo.")
    try:
        update(Path.home())
    except (OSError, ValueError) as e:
        raise SystemExit(str(e))
