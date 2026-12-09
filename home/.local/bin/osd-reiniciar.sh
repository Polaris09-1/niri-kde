#!/usr/bin/env bash
# osd-reiniciar.sh — recarga segura del OSD (módulo osd de Quickshell), 2026-12-08.
#
# Cierra TODAS las instancias del OSD (por PID, con «qs kill»: no usa pkill -f, que con «qs -c osd»
# no ve «quickshell -c osd» y puede matar a la propia terminal), espera a que terminen y lanza una
# sola nueva desde niri (mismo entorno que al iniciar sesión) con -n (--no-duplicate).
# Al final comprueba que quede exactamente una y que responda. Uso: osd-reiniciar.sh
set -u
CONFIG="$HOME/.config/quickshell/osd/shell.qml"
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/osd-reiniciar.lock"
flock -n 9 || { echo "Ya hay un osd-reiniciar.sh en marcha."; exit 1; }

# PIDs de las instancias cuya config es la del OSD («qs list --all» da Process ID y Config path)
pids() {
    qs list --all 2>/dev/null | sed -E 's/\x1b\[[0-9;]*m//g' \
        | awk -v c="$CONFIG" '/Process ID:/{p=$3} /Config path:/{if ($3 == c) print p}'
}

viejos=$(pids)
for p in $viejos; do qs kill --pid "$p" >/dev/null 2>&1 || kill "$p" 2>/dev/null; done
for _ in $(seq 50); do [ -z "$(pids)" ] && break; sleep 0.1; done
quedan=$(pids)
if [ -n "$quedan" ]; then
    for p in $quedan; do kill -9 "$p" 2>/dev/null; done
    sleep 0.3
fi

niri msg action spawn -- quickshell -n -c osd 9>&-
for _ in $(seq 50); do
    n=$(pids | wc -l)
    [ "$n" -ge 1 ] && qs -c osd ipc call osd info >/dev/null 2>&1 && break
    sleep 0.1
done

n=$(pids | wc -l)
cerrados=$(echo "$viejos" | grep -c . || true)
if [ "$n" -eq 1 ]; then
    echo "OSD recargado: se cerraron $cerrados, queda 1 (PID $(pids))."
else
    echo "Algo falló: hay $n instancias del OSD." >&2
    exit 1
fi
