#!/usr/bin/env bash
# atajos-abrir.sh — Mod+Shift+/ y «Atajos de teclado» del cajón. La chuleta solo corre mientras se ve:
# si ya está abierta, la cierra; si no, la arranca (se abre sola y al cerrarse termina).
# Si el módulo no arranca, queda la ayuda de niri (en inglés).
set -u
qs -c atajos ipc call atajos toggle >/dev/null 2>&1 && exit 0
qs -c atajos --no-duplicate && exit 0
exec niri msg action show-hotkey-overlay
