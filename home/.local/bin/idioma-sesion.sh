#!/bin/sh
# Idioma por usuario al entrar en niri (Ajustes → Fecha, hora e idioma, 2026-12-03).
# Lo lanza ~/.config/systemd/user/niri.service.d/idioma.conf (ExecStartPre=-…: si falla, niri arranca igual).
# niri-session copia el entorno del login (con el idioma del sistema) justo antes de arrancar niri.service, así que
# environment.d solo no basta: esto vuelve a poner el de ~/.config/locale.conf en systemd y en D-Bus, y niri y todo
# lo que se abra después lo heredan. Sin ese archivo no hace nada (queda el del sistema).
#   idioma-sesion.sh            aplicar
#   idioma-sesion.sh --mostrar  solo decir qué haría (para probar)
set -u
conf="${XDG_CONFIG_HOME:-$HOME/.config}/locale.conf"
[ -r "$conf" ] || exit 0

todas="LANG LANGUAGE LC_CTYPE LC_NUMERIC LC_TIME LC_COLLATE LC_MONETARY LC_MESSAGES LC_PAPER LC_NAME LC_ADDRESS LC_TELEPHONE LC_MEASUREMENT LC_IDENTIFICATION"
poner=""
nombres=""
# Solo líneas NOMBRE=valor con nombres de locale(7) y valores sencillos (nada de comillas ni $)
while IFS= read -r linea || [ -n "$linea" ]; do
    case "$linea" in ''|'#'*) continue ;; esac
    nombre=${linea%%=*}
    valor=${linea#*=}
    case " $todas " in *" $nombre "*) ;; *) continue ;; esac
    case "$valor" in ''|*[!A-Za-z0-9_.@:-]*) continue ;; esac
    poner="$poner $nombre=$valor"
    nombres="$nombres $nombre"
done < "$conf"
case "$nombres " in *" LANG "*) ;; *) exit 0 ;; esac    # sin LANG, nada

# Las variables de idioma que no están en el archivo se quitan (no se mezclan con las del sistema)
quitar=""
for v in $todas; do
    case "$nombres " in *" $v "*) ;; *) quitar="$quitar $v" ;; esac
done

if [ "${1:-}" = "--mostrar" ]; then
    echo "systemctl --user unset-environment$quitar"
    echo "systemctl --user set-environment$poner"
    echo "dbus-update-activation-environment$poner"
    exit 0
fi
# shellcheck disable=SC2086
systemctl --user unset-environment $quitar
# shellcheck disable=SC2086
systemctl --user set-environment $poner
# shellcheck disable=SC2086
command -v dbus-update-activation-environment >/dev/null && dbus-update-activation-environment $poner
exit 0
