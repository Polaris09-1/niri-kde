#!/usr/bin/env bash
set -euo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
mode="${1:---plan}"
[[ $# -le 1 && ( "$mode" == --plan || "$mode" == --apply ) ]] || {
    echo 'Uso: bash scripts/postinstall-aio.sh [--plan|--apply]' >&2; exit 2; }
fail() { printf '%s\n' "$*" >&2; exit 1; }
command -v python3 >/dev/null || fail 'Falta Python. Consulta la guía de instalación.'
pin=$(cat profiles/niri-kde.commit)
package_list=$(python3 -IB scripts/desktop.py --packages)
mapfile -t packages <<< "$package_list"
echo "AIO Intel 0.4.0 · Niri + Quickshell + Matugen + SDDM · niri-kde@$pin"
echo "Paquetes (${#packages[@]}): ${packages[*]}"
echo 'Instala el escritorio en una AIO nueva, adapta el video Intel y habilita el monitor local.'
echo 'Conserva la galería en Super+Shift+W. No activa acceso remoto, sensores ni control compartido.'
echo 'Galería con filtros activos y sección +18 oculta. SDDM arrancará al reiniciar.'
[[ "$mode" == --apply ]] || exit 0
[[ $EUID -ne 0 ]] || fail 'Ejecuta como usuario de la AIO con sudo disponible.'
[[ -r /etc/os-release ]] && grep -Eq '^ID="?arch"?$' /etc/os-release || fail 'Se requiere Arch instalado.'
[[ "$(uname -m)" == x86_64 ]] || fail 'Arquitectura no compatible.'
bash scripts/check-intel.sh || fail 'Se necesita una gráfica Intel con controlador i915 o xe.'
[[ "$(findmnt -n -o FSTYPE /)" != overlay && -f /etc/fstab ]] || fail 'Sal del USB e inicia el Arch instalado.'
[[ -z "${WAYLAND_DISPLAY:-}${DISPLAY:-}" ]] || fail 'Cierra la sesión gráfica e instala desde una consola TTY.'
for cmd in git pacman sudo tar python3 curl; do command -v "$cmd" >/dev/null || fail "Falta $cmd"; done
user=$(id -un)
[[ "$user" == "$USER" && "$HOME" == "$(getent passwd "$user" | cut -d: -f6)" ]] || fail 'Comprueba usuario y HOME.'
state="$HOME/.local/state/niri-aio"
theme=/usr/share/sddm/themes/sddm-astronaut-theme
old=/usr/share/sddm/themes/niri-matugen
conf=/etc/sddm.conf.d/theme.conf
launcher="$HOME/.local/share/applications/niri-aio.desktop"
fresh=yes
if [[ -f "$state/installed" ]]; then
    [[ "$(cat "$state/installed")" == "$pin" ]] || fail 'Revisión diferente. Revisa los cambios antes de migrar.'
    fresh=no
    echo 'Ya se instaló esta revisión. Se conservarán los archivos y el tema locales.'
else
    for dest in "$HOME/.config/niri" "$HOME/.config/quickshell" "$HOME/.config/matugen" "$theme" "$old" "$conf" "$launcher" "$HOME/.cache/wallpaper-actual" "$HOME/.cache/wallpaper-imagen" "$HOME/Pictures/wallpapers/Inicio-AIO.jpg"; do
        [[ ! -e "$dest" && ! -L "$dest" ]] || fail "Ya existe $dest. Se conserva. Consulta RECUPERACION.md."
    done
fi
if [[ -L /etc/systemd/system/display-manager.service ]]; then
    [[ "$(readlink -f /etc/systemd/system/display-manager.service)" == */sddm.service ]] || fail 'Hay otro gestor de inicio de sesión.'
fi
for service in tlp.service tuned.service; do
    if systemctl is-active --quiet "$service" || systemctl is-enabled --quiet "$service" 2>/dev/null; then
        fail "Revisa el gestor de energía existente ($service) antes de instalar power-profiles-daemon."
    fi
done
for pair in "src/aio.py:/opt/niri-aio/aio.py" "systemd/niri-aio.service:/etc/systemd/system/niri-aio.service"; do
    src="${pair%%:*}"; dest="${pair#*:}"
    [[ ! -L "$dest" ]] && { [[ ! -e "$dest" ]] || cmp -s "$root/$src" "$dest"; } || fail "Archivo distinto en $dest. Se conserva."
done
[[ ! -e /etc/systemd/system/niri-aio.service || -f "$state/installed" ]] || fail 'El monitor ya existe. Revisa RECUPERACION.md.'
if [[ "$fresh" == yes ]]; then
    python3 -I -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 8765))' || fail 'Puerto local 8765 ocupado.'
fi
printf 'Tras revisar https://archlinux.org/news/ escribe INSTALAR para aplicar en este equipo: '
read -r confirm
[[ "$confirm" == INSTALAR ]] || { echo 'Cancelado.'; exit 0; }
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
if [[ $fresh == yes ]]; then
    python3 -I scripts/desktop.py --prepare "$work"
    repo="$work/niri-kde"
    opt=(--sin-paquetes --sin-sddm --sin-polkit --sin-udev --sin-punto-acceso)
    bash "$repo/install.sh" --simular "${opt[@]}" > "$work/preview"
    if grep -q 'falta en el repositorio' "$work/preview"; then fail 'Simulación incompleta.'; fi
    grep 'Instalados/actualizados' "$work/preview"
fi
python3 -B -m unittest discover -s tests -v
sudo pacman -Syu --needed "${packages[@]}"
if [[ $fresh == yes ]]; then
    mkdir -p "$state" "$HOME/.cache" "$HOME/.local/share/applications" "$HOME/Desktop"
    cp -p "$work/preview" "$state/simulacion.txt"
    if [[ -e "$HOME/.bashrc" ]]; then cp -p "$HOME/.bashrc" "$state/bashrc.anterior"; fi
    bash "$repo/install.sh" --si "${opt[@]}" | tee "$state/instalacion.txt"
    niri validate
    # Mantener el código del login en manos de root. Solo los datos gráficos son editables.
    sudo install -d -m 0755 /usr/share/sddm/themes "$old" "$theme"
    sudo cp -R --no-preserve=ownership "$work/theme/." "$theme/"
    sudo cp -R --no-preserve=ownership "$repo/sddm/niri-matugen/." "$old/"
    sudo chmod 0755 "$theme" "$old"
    sudo install -o "$user" -m 0644 /dev/null "$theme/Themes/matugen.conf"
    sudo chown "$user" "$theme/Backgrounds" "$old/theme.conf"
    # Paleta inicial de la configuración original hasta elegir un fondo personal.
    magick -size 1920x1080 'gradient:#241a1c-#ffb3af' -quality 92 "$HOME/Pictures/wallpapers/Inicio-AIO.jpg"
    cp "$HOME/Pictures/wallpapers/Inicio-AIO.jpg" "$theme/Backgrounds/fondo-actual.jpg"
    printf '%s\n' "$HOME/Pictures/wallpapers/Inicio-AIO.jpg" > "$HOME/.cache/wallpaper-actual"
    cp "$HOME/.cache/wallpaper-actual" "$HOME/.cache/wallpaper-imagen"
    printf '%s\n' '[General]' 'Background="Backgrounds/fondo-actual.jpg"' > "$theme/Themes/matugen.conf"
    sudo install -Dm644 "$repo/sddm/sddm.conf.d/theme.conf" "$conf"
    install -m 0644 profiles/niri-aio.desktop "$launcher"
    printf '%s\n' "$pin" > "$state/installed"
fi
niri validate
if [[ ! -e /etc/systemd/zram-generator.conf && ! -d /etc/systemd/zram-generator.conf.d ]] &&
   [[ -z "$(swapon --noheadings --show=NAME)" ]] && ! grep -Eq '^[^#[:space:]]+[[:space:]]+[^[:space:]]+[[:space:]]+swap' /etc/fstab; then
    sudo install -m 0644 configs/zram-generator.conf /etc/systemd/zram-generator.conf
fi
sudo install -Dm644 src/aio.py /opt/niri-aio/aio.py
sudo install -Dm644 systemd/niri-aio.service /etc/systemd/system/niri-aio.service
sudo systemctl daemon-reload
sudo systemctl enable --now NetworkManager.service power-profiles-daemon.service fstrim.timer paccache.timer niri-aio.service
if compgen -G '/sys/class/bluetooth/hci*' >/dev/null; then
    sudo systemctl enable --now bluetooth.service
fi
sudo systemctl enable sddm.service
sudo systemctl set-default graphical.target
curl --retry 5 --retry-connrefused --retry-delay 1 --max-time 5 --fail --silent --show-error http://127.0.0.1:8765/health
systemctl is-active --quiet niri-aio.service
printf '\nReinicia y elige niri en SDDM. Abre Monitor AIO desde el cajón (Super+A).\n'
