#!/usr/bin/env bash
# abrir-web.sh <https://…> — abre una dirección en el navegador predeterminado y trae su ventana al frente.
# Hace falta porque, si el navegador ya está abierto, la pestaña nueva aparece en su ventana pero niri no
# la enfoca (no hay token de activación): parecía que el botón no hacía nada.
# Lo usa la galería (Wallhaven → "Ver en la web").
set -u
url="${1:-}"
case "$url" in https://*) ;; *) echo "uso: abrir-web.sh https://…" >&2; exit 2 ;; esac

# Sin las variables de vídeo de fondo-arrancar.sh (la galería las hereda; el navegador no las necesita)
env -u LD_PRELOAD -u FONDO_RENDER_DESDE -u FONDO_RENDER_HASTA -u LIBVA_DRIVER_NAME \
    -u QT_FFMPEG_DECODING_HW_DEVICE_TYPES -u QT_FFMPEG_ENCODING_HW_DEVICE_TYPES \
    xdg-open "$url" >/dev/null 2>&1 &

# app_id del navegador = nombre de su .desktop (Zen flatpak: app.zen_browser.zen)
app="$(xdg-settings get default-web-browser 2>/dev/null)"
app="${app%.desktop}"
[ -n "$app" ] || exit 0
# Espera hasta 5 s a que exista una ventana suya y enfoca la última que usaste
for _ in $(seq 25); do
    sleep 0.2
    id="$(niri msg -j windows 2>/dev/null | jq -r --arg a "$app" '
        [ .[] | select((.app_id // "" | ascii_downcase) == ($a | ascii_downcase)) ]
        | max_by(.focus_timestamp.secs // 0) | .id // empty' 2>/dev/null)"
    if [ -n "$id" ]; then
        sleep 0.4          # que la pestaña nueva ya esté dentro
        niri msg action focus-window --id "$id" >/dev/null 2>&1
        exit 0
    fi
done
