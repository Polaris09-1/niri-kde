#!/usr/bin/env bash
# ajustes-abrir.sh [sección|opción] — abre la app de Ajustes o, si ya está abierta, la trae al frente.
# Acepta una sección ("red", "pantalla") o una opción concreta ("red.wifi", "energia.limite"):
# con una opción, salta a su fila y la resalta. Solo corre mientras la ventana está abierta.
set -u
destino=${1:-}

if qs -c ajustes ipc call ajustes ir "$destino" >/dev/null 2>&1; then
    id=$(niri msg -j windows | jq -r 'first(.[] | select(.title == "Ajustes") | .id) // empty')
    [ -n "$id" ] && niri msg action focus-window --id "$id"
    exit 0
fi
# Sin la barra de título de Qt: la ventana lleva la suya
AJUSTES_SECCION="$destino" QT_WAYLAND_DISABLE_WINDOWDECORATION=1 exec qs -c ajustes --no-duplicate
