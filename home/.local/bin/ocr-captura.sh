#!/usr/bin/env bash
# ocr-captura.sh [area | <imagen>] — copia al portapapeles el texto de un área de la pantalla (o de una imagen).
#   area     eliges el área con slurp (Esc = no hace nada)
#   <imagen> una captura ya guardada (botón «Texto» de Panel → Capturas)
# tesseract en español + inglés; la imagen se amplía al doble y pasa a gris (el texto de pantalla es pequeño).
# Regla del portapapeles: el texto nunca va como argumento ni al aviso, solo por tuberías y archivos de
# $XDG_RUNTIME_DIR con permisos 600, que se borran al terminar. Registro sin contenido: $XDG_RUNTIME_DIR/ocr.log
set -u
umask 077
RUN="${XDG_RUNTIME_DIR:-/tmp}"
LOG="$RUN/ocr.log"
TMP=$(mktemp -d "$RUN/ocr.XXXXXX") || exit 1
trap 'rm -rf "$TMP"' EXIT
# Cerrojo en el descriptor 9. Ojo: ningún programa que se quede corriendo puede heredarlo (9>&-).
# wl-copy se queda en segundo plano sirviendo el portapapeles hasta que copias otra cosa: con el
# descriptor heredado retenía el cerrojo y todos los OCR siguientes salían sin hacer nada.
exec 9>"$RUN/ocr.lock"
flock -n 9 || { printf '%s %s\n' "$(date +%T)" "otro OCR en marcha: no se hace nada" >> "$LOG"; exit 0; }

avisar() {  # titulo texto [urgencia]
    notify-send -a "Capturas" -i edit-paste -t 5000 ${3:+-u "$3"} -- "$1" "$2" 2>/dev/null 9>&-
}
log() { printf '%s %s\n' "$(date +%T)" "$*" >> "$LOG"; }

origen=${1:-area}
if [ "$origen" = area ]; then
    # Color del borde: el principal de matugen
    color=$(sed -n 's/.*property color primary: "#\([0-9a-fA-F]\{6\}\)".*/\1/p' "$HOME/.config/quickshell/hola/Colors.qml" | head -1)
    sleep 0.25                       # que se vaya el panel
    geom=$(slurp -b 00000066 -c "${color:-ffffff}ff" -s "${color:-ffffff}22" -w 2 2>/dev/null) || { log "cancelado"; exit 0; }
    [ -n "$geom" ] || exit 0
    grim -g "$geom" "$TMP/img.png" 2>>"$LOG" || { avisar "No se pudo capturar el área" "Inténtalo otra vez." critical; exit 1; }
else
    [ -r "$origen" ] || { avisar "No se encontró la imagen" "Puede que se haya borrado." ; exit 1; }
    cp -- "$origen" "$TMP/img.png" 2>/dev/null || magick "$origen" "$TMP/img.png" || exit 1
fi

# Ampliar y pasar a gris mejora mucho el reconocimiento del texto de pantalla
magick "$TMP/img.png" -resize 200% -colorspace Gray "$TMP/ocr.png" 2>>"$LOG" || cp "$TMP/img.png" "$TMP/ocr.png"
t0=$(date +%s%N)
LC_ALL=C.UTF-8 tesseract "$TMP/ocr.png" "$TMP/texto" -l spa+eng --psm 3 >/dev/null 2>>"$LOG" \
    || { avisar "No se pudo leer el texto" "tesseract falló (mira $LOG)." critical; exit 1; }
ms=$(( ($(date +%s%N) - t0) / 1000000 ))

# Limpieza: sin saltos de página ni líneas vacías al final, sin espacios colgando
sed -e 's/\f//g' -e 's/[[:space:]]*$//' "$TMP/texto.txt" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' > "$TMP/limpio.txt"
caracteres=$(tr -d '[:space:]' < "$TMP/limpio.txt" | wc -m)
if [ "$caracteres" -eq 0 ]; then
    log "sin texto (${ms} ms)"
    avisar "No se encontró texto" "Prueba con un área más ajustada al texto."
    exit 0
fi
lineas=$(grep -c . "$TMP/limpio.txt")
wl-copy --type text/plain < "$TMP/limpio.txt" 9>&-
flock -u 9                           # listo para el siguiente aunque el aviso tarde
log "copiado: $lineas líneas, $caracteres caracteres (${ms} ms)"
if [ "$lineas" -eq 1 ]; then detalle="1 línea"; else detalle="$lineas líneas"; fi
avisar "Texto copiado" "$detalle, $caracteres caracteres. Pégalo con Ctrl+V; revísalo, puede tener errores."
