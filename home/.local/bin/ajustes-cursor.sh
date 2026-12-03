#!/usr/bin/env bash
# ajustes-cursor.sh <tema|-> <tamaño>
# Lleva el cursor elegido en Ajustes → Apariencia a las apps GTK (gsettings). niri ya lo toma de ajustes.kdl
# (cursor { xcursor-theme / xcursor-size }) y se lo pasa a las apps que abre desde entonces.
# "-" = el del sistema: "default", que hereda Adwaita (/usr/share/icons/default).
set -euo pipefail
tema="${1:--}"
tam="${2:-24}"
[[ "$tam" =~ ^[0-9]+$ ]] && [ "$tam" -ge 16 ] && [ "$tam" -le 96 ] || tam=24
if [ "$tema" = "-" ]; then
    gsettings set org.gnome.desktop.interface cursor-theme default   # el de antes de Ajustes (hereda Adwaita)
elif [ -d "/usr/share/icons/$tema/cursors" ] || [ -d "$HOME/.local/share/icons/$tema/cursors" ] || [ -d "$HOME/.icons/$tema/cursors" ]; then
    gsettings set org.gnome.desktop.interface cursor-theme "$tema"
else
    echo "No existe el tema de cursor: $tema" >&2
    exit 1
fi
if [ "$tam" = 24 ]; then
    gsettings reset org.gnome.desktop.interface cursor-size
else
    gsettings set org.gnome.desktop.interface cursor-size "$tam"
fi
