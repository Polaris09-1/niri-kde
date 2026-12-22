#!/usr/bin/env bash
# Validation, no modification. Run in the graphical session for portals/audio.
set -uo pipefail
check() { if command -v "$1" >/dev/null 2>&1; then "$@" || printf '[revisar: %s]\n' "$1"; else printf '[no instalado: %s]\n' "$1"; fi; }
printf '=== Servicio local, desde la AIO ===\n'
check systemctl is-active niri-aio
check curl --fail --silent --show-error http://127.0.0.1:8765/health
printf '\n=== VA-API (Intel) ===\n'
check vainfo
printf '\n=== Audio ===\n'
check systemctl --user is-active pipewire wireplumber
printf '\n=== Dispositivos de video (no inicia captura) ===\n'
check v4l2-ctl --version
printf '\n=== Memoria y almacenamiento ===\n'
check free -h
check zramctl
check df -hT /
check systemctl is-active fstrim.timer
check systemctl is-active paccache.timer
printf '\n=== Red (solo lectura) ===\n'
check nmcli networking connectivity

printf '\nNo se grabaron audio ni imágenes.\n'
printf '\n=== Escritorio Niri ===\n'
check niri validate
check niri msg version
check systemctl --user is-active niri.service
check systemctl --user is-active xdg-desktop-portal.service
check systemctl is-enabled sddm.service
for module in hola dock cajon escritorio bloqueo permisos galeria fondo portapapeles osd; do
    if [[ -r "$HOME/.config/quickshell/$module/shell.qml" ]]; then
        echo "Archivo presente · $module"
    else
        echo "Revisar · $module"
    fi
done
if grep -q 'galeria-abrir.sh' "$HOME/.config/niri/config.kdl"; then
    echo 'Galería configurada. Comprueba Super+Shift+W en la sesión.'
fi
check systemctl --failed --no-pager
