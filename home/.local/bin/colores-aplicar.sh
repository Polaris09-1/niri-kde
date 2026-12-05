#!/usr/bin/env bash
# colores-aplicar.sh — vuelve a generar los colores del escritorio con el fondo actual, sin cambiar el fondo.
# Es el paso 3 de wallpaper.sh, aparte para que Ajustes → Apariencia pueda usarlo solo.
# Ajustes lo lanza con execDetached y COLORES_ESQUEMA/MODO/CONTRASTE puestas (ver colores-matugen.sh).
# Registro: $XDG_RUNTIME_DIR/colores-aplicar.log
set -uo pipefail
LOG="${XDG_RUNTIME_DIR:-/tmp}/colores-aplicar.log"
# La imagen del monitor elegido para los colores (Galería → Monitores); si no, la del fondo principal
FIJA="$("$HOME/.local/bin/fondo-monitor.py" imagen-colores 2>/dev/null || true)"
[ -n "$FIJA" ] || FIJA="$(cat "$HOME/.cache/wallpaper-imagen" 2>/dev/null || true)"
{
    echo "== $(date '+%F %T') esquema=${COLORES_ESQUEMA-(ajustes.json)} modo=${COLORES_MODO-(ajustes.json)} contraste=${COLORES_CONTRASTE-(ajustes.json)}"
    if [ -z "$FIJA" ] || [ ! -r "$FIJA" ]; then
        echo "No hay imagen del fondo actual ($HOME/.cache/wallpaper-imagen)"
        exit 1
    fi
    if ! "$HOME/.local/bin/colores-matugen.sh" "$FIJA"; then
        echo "matugen falló"
        exit 1
    fi
    # Los colores del login (Themes/matugen.conf) también deben llegar al disco antes de apagar
    sync -f /usr/share/sddm/themes/sddm-astronaut-theme/Themes/matugen.conf || true
    # Apps GTK y Qt/KDE: gsettings (claro/oscuro), kdeglobals y aviso para que se repinten
    "$HOME/.local/bin/aplicar-colores-apps.sh" || true
    pkill -SIGUSR2 waybar || true
    echo "listo"
} >>"$LOG" 2>&1
