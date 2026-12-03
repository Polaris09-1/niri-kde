#!/usr/bin/env bash
# colores-matugen.sh <imagen> [más argumentos de matugen, p. ej. --dry-run --json hex]
# Llama a matugen con el esquema, el modo y el contraste elegidos en Ajustes → Apariencia.
# Lo usan wallpaper.sh (vía colores-aplicar.sh), la galería (paleta de muestra) y Ajustes (vista previa).
#
# Valores: variables COLORES_ESQUEMA / COLORES_MODO / COLORES_CONTRASTE si están puestas (Ajustes las pasa
# para no depender de que ajustes.json ya esté escrito); si no, ajustes.json; si no, los de fábrica.
# Solo se aceptan valores conocidos: cualquier otra cosa vuelve al de fábrica.
set -euo pipefail
[ $# -ge 1 ] || { echo "uso: colores-matugen.sh <imagen> [args de matugen]" >&2; exit 2; }
IMG="$1"; shift

AJ="$HOME/.config/quickshell/ajustes/ajustes.json"
leer() { [ -r "$AJ" ] && jq -r --arg k "$1" '.[$k] // empty' "$AJ" 2>/dev/null || true; }

esquema="${COLORES_ESQUEMA-$(leer colores.esquema)}"
modo="${COLORES_MODO-$(leer colores.modo)}"
contraste="${COLORES_CONTRASTE-$(leer colores.contraste)}"

case "$esquema" in
    scheme-fidelity|scheme-tonal-spot|scheme-expressive|scheme-vibrant|scheme-content|scheme-neutral|scheme-monochrome|scheme-rainbow|scheme-fruit-salad) ;;
    *) esquema=scheme-fidelity ;;
esac
case "$modo" in dark|light) ;; *) modo=dark ;; esac
# Contraste: número entre -1 y 1 (0 = el normal)
if ! [[ "$contraste" =~ ^-?[01](\.[0-9]+)?$ ]] || ! awk -v c="$contraste" 'BEGIN { exit !(c >= -1 && c <= 1) }'; then
    contraste=0
fi

args=(image "$IMG" --source-color-index 0 -t "$esquema" -m "$modo")
awk -v c="$contraste" 'BEGIN { exit !(c != 0) }' && args+=(--contrast "$contraste")
exec matugen "${args[@]}" "$@"
