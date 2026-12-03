#!/usr/bin/env bash
# fondo-optimizar.sh <vídeo> <ancho> <alto> <fps>
# Crea (una sola vez) una copia del vídeo para usar de fondo: recortada y escalada al tamaño
# de la pantalla y limitada a <fps>, en H.264 (lo decodifica la Radeon por VA-API), sin audio.
# El original no se toca. Caché: ~/.cache/fondo/optimizados/<md5 ruta>-<ancho>x<alto>-<fps>.mp4
# Salida (una línea por evento; la leen fondo, galeria, bloqueo y fondo-login.sh):
#   LISTO <ruta>      la copia ya existe (o se acaba de crear): usarla
#   ORIGINAL          no existe: usa el original mientras tanto (luego llega LISTO o FALLO)
#   FALLO <motivo>    no se pudo crear: seguir con el original
#
# Ciclo de vida (2026-11-10): la codificación y el renombrado final los hace un TRABAJADOR en su propia
# sesión (setsid -f), no este proceso. Quien pregunta (un Process de Quickshell) puede morir en cualquier
# momento (cerrar la galería, cambiar de fondo en bloqueo, reiniciar un módulo) y la copia se termina igual.
#  - Cerrojo por copia en $XDG_RUNTIME_DIR/fondo-optimizar/: lo toma quien pregunta primero y lo hereda el
#    trabajador (el cerrojo es de la descripción de archivo compartida); dura hasta que el trabajador sale.
#    Nunca se borra el archivo del cerrojo (borrarlo permitiría dos cerrojos distintos para la misma copia).
#  - Todos los que preguntan esperan a que el cerrojo quede libre y responden según exista o no la copia.
#  - ffmpeg corre con setpriv --pdeathsig (si el trabajador muere, ffmpeg recibe TERM) y con un límite de
#    tiempo por intento (timeout, 30 min); no hereda el cerrojo. Al vencer: FALLO, sin intento por software.
#  - Temporal propio por intento (<copia>.tmp.<pid>.mp4); el siguiente intento borra los que queden.
set -u
YO="$(readlink -f "${BASH_SOURCE[0]}")"
MODO=pregunta
if [ "${1:-}" = --trabajador ]; then MODO=trabajador; shift; fi
SRC="$1"; W="$2"; H="$3"; FPS="$4"
DIR="$HOME/.cache/fondo/optimizados"
mkdir -p "$DIR"
HASH="$(printf '%s' "$SRC" | md5sum | cut -d' ' -f1)"
DST="$DIR/$HASH-${W}x${H}-${FPS}.mp4"
LIMITE="${FONDO_OPTIMIZAR_LIMITE:-1800}"     # segundos por intento de ffmpeg

al_dia() { [ -s "$DST" ] && [ "$DST" -nt "$SRC" ]; }

# ===== Trabajador: tiene el cerrojo en el descriptor 9 (heredado) =====
if [ "$MODO" = trabajador ]; then
    al_dia && exit 0                                  # otro la terminó mientras tanto
    rm -f "$DST".tmp.*.mp4 "$DST.tmp.mp4"             # restos de intentos cortados (nadie más los escribe)

    # Nodo de render de la Radeon, buscado por su driver (el orden de renderD* cambia según los drivers)
    RENDER=""
    for n in /dev/dri/renderD*; do
        [ "$(basename "$(readlink -f "/sys/class/drm/$(basename "$n")/device/driver")")" = amdgpu ] && { RENDER="$n"; break; }
    done

    TMP="$DST.tmp.$$.mp4"
    FILTRO="fps=$FPS,scale=$W:$H:force_original_aspect_ratio=increase:flags=bicubic,crop=$W:$H,setsar=1"
    # ffmpeg ligado al trabajador (pdeathsig, también a través de timeout), con límite y sin el cerrojo
    correr() { setpriv --pdeathsig TERM timeout -k 10 "$LIMITE" setpriv --pdeathsig TERM nice -n 19 "$@" 9>&-; }
    ok=no; st=0
    if [ -n "$RENDER" ]; then
        # Decodifica y codifica en la GPU; escalar/recortar en la CPU (una sola vez)
        correr ffmpeg -nostdin -hide_banner -v error -y \
            -hwaccel vaapi -hwaccel_device "$RENDER" -hwaccel_output_format vaapi -i "$SRC" -an -sn -dn \
            -vf "hwdownload,format=nv12,$FILTRO,format=nv12,hwupload" -vaapi_device "$RENDER" \
            -c:v h264_vaapi -rc_mode CQP -qp 20 -g $((FPS * 2)) -movflags +faststart "$TMP" 2>"$DST.log" && ok=si || st=$?
    fi
    if [ "$ok" = no ] && [ "$st" != 124 ] && [ "$st" != 137 ]; then
        # Respaldo por software
        correr ffmpeg -nostdin -hide_banner -v error -y -i "$SRC" -an -sn -dn -vf "$FILTRO,format=yuv420p" \
            -c:v libx264 -preset veryfast -crf 20 -g $((FPS * 2)) -movflags +faststart "$TMP" 2>>"$DST.log" && ok=si || st=$?
    fi
    if [ "$ok" = si ] && [ -s "$TMP" ]; then
        mv -f "$TMP" "$DST"; rm -f "$DST.log"
    else
        rm -f "$TMP"
        { [ "$st" = 124 ] || [ "$st" = 137 ]; } && echo "fondo-optimizar: tiempo agotado ($LIMITE s)" >> "$DST.log"
    fi
    exit 0
fi

# ===== Quien pregunta =====
# Al día si existe y es más nueva que el original
if al_dia; then echo "LISTO $DST"; exit 0; fi
[ -r "$SRC" ] || { echo "FALLO no existe o no se puede leer el vídeo"; exit 0; }

# ¿Ya es pequeño? (≤ pantalla y ≤ fps) → no hace falta copia
read -r VW VH VR < <(ffprobe -v error -select_streams v:0 -show_entries stream=width,height,avg_frame_rate \
    -of csv=p=0:s=' ' "$SRC" 2>/dev/null) || true
VFPS=$(awk -v r="${VR:-0/1}" 'BEGIN{split(r,a,"/"); print (a[2]>0 ? a[1]/a[2] : 0)}')
CODEC="$(ffprobe -v error -select_streams v:0 -show_entries stream=codec_name -of csv=p=0 "$SRC" 2>/dev/null)"
if [ -n "${VW:-}" ] && [ "$VW" -le "$W" ] && [ "$VH" -le "$H" ] \
   && awk -v v="$VFPS" -v f="$FPS" 'BEGIN{exit !(v <= f + 0.5)}' \
   && [[ "$CODEC" =~ ^(h264|hevc|vp9|av1)$ ]]; then
    echo "LISTO $SRC"; exit 0
fi

echo "ORIGINAL"
CERROJOS="${XDG_RUNTIME_DIR:-/tmp}/fondo-optimizar"
mkdir -p -m 700 "$CERROJOS"
LOCK="$CERROJOS/$(basename "$DST").lock"
# El primero lanza el trabajador y le pasa el cerrojo; si ya está tomado, otro está codificando
exec 9>"$LOCK"
if flock -n 9; then
    setsid -f "$YO" --trabajador "$SRC" "$W" "$H" "$FPS" </dev/null >/dev/null 2>&1
fi
exec 9>&-
# Esperar a que termine (si este proceso muere mientras espera, flock muere con él)
setpriv --pdeathsig KILL flock "$LOCK" true
if al_dia; then echo "LISTO $DST"; else echo "FALLO ver $DST.log"; fi
