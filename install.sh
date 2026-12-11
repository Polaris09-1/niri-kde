#!/usr/bin/env bash
# install.sh — instala el escritorio "niri-kde" (niri + Quickshell + matugen) en Arch Linux.
#
#   ./install.sh               instala paquetes, archivos y tema SDDM (pregunta antes de cada paso)
#   ./install.sh --simular     muestra lo que haría, sin cambiar nada
#   ./install.sh --sin-paquetes   no ejecuta pacman
#   ./install.sh --sin-sddm       no toca el tema de la pantalla de inicio de sesión
#   ./install.sh --si             no pregunta (responde "sí" a todo, salvo las reglas de polkit y udev
#                                 y el punto de acceso)
#   ./install.sh --sin-polkit     no ofrece la regla de polkit de Ajustes → Fecha y hora
#   ./install.sh --sin-udev       no ofrece la regla udev de la luz del teclado RGB (portátiles ASUS)
#   ./install.sh --sin-punto-acceso   no ofrece el punto de acceso sin desconectar el Wi-Fi (regla udev,
#                                     ayudante y regla de polkit; solo con tarjeta Realtek RTL8852BE)
#
# Antes de sobrescribir cualquier archivo existente lo copia a
#   ~/respaldos-limpieza/<fecha>-niri-kde-install/   (con la misma ruta relativa a $HOME).
# Solo usa sudo para pacman, /usr/share/sddm, /etc/sddm.conf.d y (si aceptas) /etc/polkit-1/rules.d,
# /etc/udev/rules.d y, para el punto de acceso, /usr/local/bin y /etc/systemd/system.
set -euo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"
ORIGEN="$REPO/home"
FECHA="$(date +%F-%H%M%S)"
RESPALDO="$HOME/respaldos-limpieza/$FECHA-niri-kde-install"

SIMULAR=no; PAQUETES=si; SDDM=si; PREGUNTAR=si; POLKIT=si; UDEV=si; PUNTO=si
for a in "$@"; do
    case "$a" in
        --simular) SIMULAR=si ;;
        --sin-paquetes) PAQUETES=no ;;
        --sin-sddm) SDDM=no ;;
        --si) PREGUNTAR=no ;;
        --sin-polkit) POLKIT=no ;;
        --sin-udev) UDEV=no ;;
        --sin-punto-acceso) PUNTO=no ;;
        -h|--help|--ayuda) sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Opción desconocida: $a (usa --ayuda)"; exit 2 ;;
    esac
done

# ---------- utilidades ----------
azul() { printf '\033[1;34m%s\033[0m\n' "$*"; }
aviso() { printf '\033[1;33m%s\033[0m\n' "$*"; }
error() { printf '\033[1;31mError: %s\033[0m\n' "$*" >&2; exit 1; }
hacer() {   # ejecuta un comando, o solo lo muestra con --simular
    if [ "$SIMULAR" = si ]; then printf '   [simular] %s\n' "$*"; else "$@"; fi
}
confirmar() {   # confirmar "pregunta" → 0 si sí
    [ "$PREGUNTAR" = no ] && return 0
    [ "$SIMULAR" = si ] && return 0
    local r; read -r -p "$1 [S/n] " r
    [[ -z "$r" || "$r" =~ ^[sSyY] ]]
}
confirmar_no() {   # como confirmar, pero por defecto NO; con --si tampoco responde por ti
    [ "$SIMULAR" = si ] && return 0
    [ "$PREGUNTAR" = no ] && return 1
    local r; read -r -p "$1 [s/N] " r
    [[ "$r" =~ ^[sSyY] ]]
}

[ "$EUID" -eq 0 ] && error "no lo ejecutes como root ni con sudo: el script pide sudo solo cuando hace falta."
command -v pacman >/dev/null || error "este instalador es para Arch Linux (no encuentro pacman)."
[ -d "$ORIGEN" ] || error "no encuentro $ORIGEN (¿ejecutas el script desde el repositorio?)."

# Nombre para el saludo del reloj: el nombre completo del usuario, o el usuario con mayúscula
NOMBRE="$(getent passwd "$USER" | cut -d: -f5 | cut -d, -f1 | awk '{print $1}')"
[ -n "$NOMBRE" ] || NOMBRE="$(printf '%s' "${USER^}")"

[ "$SIMULAR" = si ] && aviso "Modo simulación: no se cambia nada."
echo "Repositorio: $REPO"
echo "Respaldo de lo que se sobrescriba: $RESPALDO"
echo

# ---------- 1) Paquetes ----------
if [ "$PAQUETES" = si ]; then
    azul "1) Paquetes (repos oficiales, pacman --needed)"
    mapfile -t LISTA < <(sed 's/#.*//' "$REPO/paquetes.txt" | tr ' ' '\n' | grep -v '^\s*$')
    echo "   ${#LISTA[@]} paquetes: ${LISTA[*]}"
    if confirmar "   ¿Instalar con sudo pacman -S --needed?"; then
        hacer sudo pacman -S --needed "${LISTA[@]}"
    else
        aviso "   Paquetes omitidos."
    fi
else
    azul "1) Paquetes: omitidos (--sin-paquetes)"
fi
echo

# ---------- 2) Archivos ----------
azul "2) Archivos de configuración en $HOME"
nuevos=0; iguales=0; respaldados=0
# Cambia los marcadores del repositorio por los datos de este usuario (solo archivos de texto)
personalizar() {
    if grep -qI . "$1" 2>/dev/null; then
        sed -i -e "s#@HOME@#$HOME#g" -e "s#@NOMBRE@#$NOMBRE#g" "$1"
    fi
}
instalar_uno() {   # instalar_uno <ruta relativa a ORIGEN>
    local rel="$1" src="$ORIGEN/$1" dst="$HOME/$1" tmp
    tmp="$(mktemp)"
    if [ -L "$src" ]; then
        # Enlace simbólico (Colors.qml → ../hola/Colors.qml): se recrea tal cual
        # (igual si ya apunta al mismo archivo, aunque el enlace sea absoluto)
        if [ -L "$dst" ] && [ "$(readlink -f "$dst")" = "$(realpath -m "$(dirname "$dst")/$(readlink "$src")")" ]; then
            iguales=$((iguales+1)); rm -f "$tmp"; return
        fi
    else
        cp -p "$src" "$tmp"; personalizar "$tmp"
        if [ -f "$dst" ] && [ ! -L "$dst" ] && cmp -s "$tmp" "$dst"; then iguales=$((iguales+1)); rm -f "$tmp"; return; fi
    fi
    if [ -e "$dst" ] || [ -L "$dst" ]; then
        hacer mkdir -p "$(dirname "$RESPALDO/$rel")"
        hacer cp -a "$dst" "$RESPALDO/$rel"
        respaldados=$((respaldados+1))
    fi
    hacer mkdir -p "$(dirname "$dst")"
    if [ -L "$src" ]; then
        hacer rm -f "$dst"
        hacer ln -s "$(readlink "$src")" "$dst"
    else
        [ -L "$dst" ] && hacer rm -f "$dst"
        hacer cp -p "$tmp" "$dst"
    fi
    rm -f "$tmp"
    nuevos=$((nuevos+1))
    [ "$SIMULAR" = si ] && echo "   → $rel"
    return 0
}
if confirmar "   ¿Copiar los archivos (con respaldo de los que ya existan)?"; then
    while IFS= read -r ruta; do
        [ -e "$ORIGEN/$ruta" ] || [ -L "$ORIGEN/$ruta" ] || { aviso "   falta en el repositorio: $ruta"; continue; }
        while IFS= read -r -d '' f; do
            instalar_uno "${f#"$ORIGEN"/}"
        done < <(find "$ORIGEN/$ruta" \( -type f -o -type l \) -print0)
    done < <(grep -vE '^\s*(#|$)' "$REPO/archivos.txt")
    echo "   Instalados/actualizados: $nuevos · ya iguales: $iguales · respaldados antes de sobrescribir: $respaldados"
    [ "$respaldados" -gt 0 ] && echo "   Respaldo en: $RESPALDO"
    hacer mkdir -p "$HOME/Pictures/wallpapers"/{monitores,celular,wallhaven,motionbgs} "$HOME/Pictures/Screenshots"
    # Prompt (starship) y fastfetch: una línea en ~/.bashrc (solo si no está)
    if ! grep -qs 'config/bash/escritorio.sh' "$HOME/.bashrc"; then
        if [ "$SIMULAR" = si ]; then echo "   [simular] añadir a ~/.bashrc: . ~/.config/bash/escritorio.sh"
        else printf '\n# Prompt (starship) y fastfetch del escritorio niri-kde\n[ -f ~/.config/bash/escritorio.sh ] && . ~/.config/bash/escritorio.sh\n' >> "$HOME/.bashrc"
            echo "   Añadida a ~/.bashrc la línea del prompt y fastfetch."
        fi
    fi
else
    aviso "   Archivos omitidos."
fi
echo

# ---------- 3) Tema SDDM ----------
if [ "$SDDM" = si ]; then
    azul "3) Pantalla de inicio de sesión (SDDM, tema sddm-astronaut con mis cambios)"
    T=/usr/share/sddm/themes/sddm-astronaut-theme
    BASE="$(cat "$REPO/sddm/sddm-astronaut-theme.commit")"
    PARCHE="$REPO/sddm/sddm-astronaut-theme.patch"
    if confirmar "   ¿Instalar el tema (necesita sudo)?"; then
        if [ ! -d "$T" ]; then
            hacer sudo git clone https://github.com/keyitdev/sddm-astronaut-theme.git "$T"
            hacer sudo git -C "$T" checkout -q "$BASE"
        fi
        # Del usuario: wallpaper.sh y matugen escriben ahí el fondo y los colores sin sudo
        hacer sudo chown -R "$USER:" "$T"
        if [ "$SIMULAR" = si ]; then
            echo "   [simular] git -C $T apply $PARCHE"
        elif git -C "$T" apply --check "$PARCHE" 2>/dev/null; then
            git -C "$T" apply "$PARCHE" && echo "   Parche aplicado."
        elif git -C "$T" apply --reverse --check "$PARCHE" 2>/dev/null; then
            echo "   El parche ya estaba aplicado."
        else
            aviso "   El parche no encaja con tu copia del tema (¿versión distinta de ${BASE:0:7}?). Revisa $PARCHE a mano."
        fi
        # Tema anterior (opcional, no activo)
        hacer sudo mkdir -p /usr/share/sddm/themes/niri-matugen
        hacer sudo cp "$REPO"/sddm/niri-matugen/* /usr/share/sddm/themes/niri-matugen/
        hacer sudo chown -R "$USER:" /usr/share/sddm/themes/niri-matugen
        # Elegir el tema (respaldo del archivo anterior si existe y es distinto)
        C=/etc/sddm.conf.d/theme.conf
        if [ -f "$C" ] && ! cmp -s "$C" "$REPO/sddm/sddm.conf.d/theme.conf"; then
            hacer mkdir -p "$RESPALDO/etc-sddm.conf.d"
            hacer cp "$C" "$RESPALDO/etc-sddm.conf.d/theme.conf"
        fi
        hacer sudo install -Dm644 "$REPO/sddm/sddm.conf.d/theme.conf" "$C"
    else
        aviso "   SDDM omitido."
    fi
else
    azul "3) SDDM: omitido (--sin-sddm)"
fi
echo

# ---------- 4) Regla de polkit (opcional) ----------
if [ "$POLKIT" = si ]; then
    azul "4) Zona horaria y hora automática sin contraseña (opcional, regla de polkit)"
    echo "   Ajustes → Fecha y hora podría cambiar la zona horaria y la hora automática sin pedir"
    echo "   la contraseña, solo para tu usuario ($USER) y desde tu sesión local. La hora a mano la sigue pidiendo."
    REGLA=/etc/polkit-1/rules.d/49-ajustes-fecha.rules
    if ! [[ "$USER" =~ ^[a-z_][a-z0-9_-]*\$?$ ]]; then
        aviso "   Tu nombre de usuario ($USER) tiene caracteres raros: no instalo la regla."
    elif confirmar_no "   ¿Instalar la regla en $REGLA (necesita sudo)?"; then
        TMP="$(mktemp)"
        sed "s/@USUARIO@/$USER/g" "$REPO/polkit/49-ajustes-fecha.rules.in" > "$TMP"
        if [ "$SIMULAR" != si ] && sudo test -f "$REGLA"; then
            mkdir -p "$RESPALDO/etc-polkit-1-rules.d"
            sudo cat "$REGLA" > "$RESPALDO/etc-polkit-1-rules.d/49-ajustes-fecha.rules"
        fi
        hacer sudo install -m 644 -o root -g root "$TMP" "$REGLA"
        rm -f "$TMP"
        echo "   Quitarla: sudo rm $REGLA"
    else
        aviso "   Regla omitida: Ajustes pedirá la contraseña para la zona horaria y la hora automática."
    fi
else
    azul "4) Regla de polkit: omitida (--sin-polkit)"
fi
echo

# ---------- 5) Regla udev de la luz del teclado (opcional) ----------
LED=/sys/class/leds/asus::kbd_backlight
if [ "$UDEV" = no ]; then
    azul "5) Regla udev del teclado RGB: omitida (--sin-udev)"
elif [ ! -e "$LED/kbd_rgb_mode" ]; then
    azul "5) Regla udev del teclado RGB: omitida (este equipo no tiene $LED/kbd_rgb_mode)"
else
    azul "5) Color del teclado sin contraseña (opcional, regla udev)"
    echo "   Ajustes → Teclado podría cambiar el color del teclado RGB (seguir el fondo, color fijo, respiración)."
    echo "   La regla solo hace a tu usuario ($USER) dueño de $LED/kbd_rgb_mode. El brillo funciona sin ella."
    REGLA_UDEV=/etc/udev/rules.d/90-teclado-rgb.rules
    if ! [[ "$USER" =~ ^[a-z_][a-z0-9_-]*\$?$ ]]; then
        aviso "   Tu nombre de usuario ($USER) tiene caracteres raros: no instalo la regla."
    elif confirmar_no "   ¿Instalar la regla en $REGLA_UDEV (necesita sudo)?"; then
        TMP="$(mktemp)"
        sed "s/@USUARIO@/$USER/g" "$REPO/udev/90-teclado-rgb.rules.in" > "$TMP"
        if [ "$SIMULAR" != si ] && [ -f "$REGLA_UDEV" ]; then
            mkdir -p "$RESPALDO/etc-udev-rules.d"
            cp "$REGLA_UDEV" "$RESPALDO/etc-udev-rules.d/90-teclado-rgb.rules"
        fi
        hacer sudo install -m 644 -o root -g root "$TMP" "$REGLA_UDEV"
        rm -f "$TMP"
        hacer sudo udevadm control --reload
        hacer sudo udevadm trigger --action=add "$LED"
        echo "   Quitarla: sudo rm $REGLA_UDEV"
    else
        aviso "   Regla omitida: Ajustes solo podrá cambiar el brillo del teclado, no el color."
    fi
fi
echo

# ---------- 6) Punto de acceso sin desconectar el Wi-Fi (opcional) ----------
# Solo con la tarjeta probada: cliente + AP a la vez depende de cada driver (iw list, "valid
# interface combinations"); la RTL8852BE lo admite en el mismo canal y solo en 2,4 GHz.
PHY=""
for p in /sys/class/ieee80211/phy*; do
    [ -e "$p/device/driver" ] || continue
    [ "$(basename "$(readlink -f "$p/device/driver")")" = rtw89_8852be ] && PHY="$(basename "$p")"
done
if [ "$PUNTO" = no ]; then
    azul "6) Punto de acceso: omitido (--sin-punto-acceso)"
elif [ -z "$PHY" ]; then
    azul "6) Punto de acceso sin desconectar el Wi-Fi: omitido (solo está probado con la tarjeta Realtek RTL8852BE, driver rtw89_8852be)"
else
    azul "6) Punto de acceso sin desconectar el Wi-Fi (opcional: regla udev, ayudante y regla de polkit)"
    echo "   Ajustes → Red → Punto de acceso podría compartir tu internet por Wi-Fi sin desconectarte."
    echo "   Instala tres cosas (puedes leerlas en el repositorio antes):"
    echo "     • udev/90-punto-de-acceso.rules → /etc/udev/rules.d: crea la interfaz ap0 (con su propia MAC)"
    echo "     • punto-acceso/punto-acceso-ap0 (+ su servicio) → /usr/local/bin y /etc/systemd/system:"
    echo "       vuelve a poner ap0 en modo punto de acceso (al apagarlo queda en modo cliente y no levanta)"
    echo "     • polkit/49-punto-acceso.rules.in → /etc/polkit-1/rules.d: deja a $USER, desde su sesión local,"
    echo "       iniciar solo ese servicio sin contraseña (ni pararlo ni otros servicios)"
    REGLA_AP=/etc/udev/rules.d/90-punto-de-acceso.rules
    AYUDANTE=/usr/local/bin/punto-acceso-ap0
    SERVICIO=/etc/systemd/system/punto-acceso-ap0.service
    REGLA_PK=/etc/polkit-1/rules.d/49-punto-acceso.rules
    if ! [[ "$USER" =~ ^[a-z_][a-z0-9_-]*\$?$ ]]; then
        aviso "   Tu nombre de usuario ($USER) tiene caracteres raros: no lo instalo."
    elif confirmar_no "   ¿Instalarlo (necesita sudo)?"; then
        if [ "$SIMULAR" != si ]; then
            for f in "$REGLA_AP" "$AYUDANTE" "$SERVICIO"; do
                if [ -f "$f" ]; then
                    mkdir -p "$RESPALDO/punto-acceso$(dirname "$f")"
                    cp "$f" "$RESPALDO/punto-acceso$f"
                fi
            done
            if sudo test -f "$REGLA_PK"; then
                mkdir -p "$RESPALDO/punto-acceso/etc/polkit-1/rules.d"
                sudo cat "$REGLA_PK" > "$RESPALDO/punto-acceso$REGLA_PK"
            fi
        fi
        TMP="$(mktemp)"
        sed "s/@USUARIO@/$USER/g" "$REPO/polkit/49-punto-acceso.rules.in" > "$TMP"
        hacer sudo install -m 644 -o root -g root "$REPO/udev/90-punto-de-acceso.rules" "$REGLA_AP"
        hacer sudo install -m 755 -o root -g root "$REPO/punto-acceso/punto-acceso-ap0" "$AYUDANTE"
        hacer sudo install -m 644 -o root -g root "$REPO/punto-acceso/punto-acceso-ap0.service" "$SERVICIO"
        hacer sudo install -m 644 -o root -g root "$TMP" "$REGLA_PK"
        rm -f "$TMP"
        hacer sudo systemctl daemon-reload
        hacer sudo udevadm control --reload
        # Crear ap0 ya, sin reiniciar (la regla vuelve a crearla en cada arranque)
        [ -e /sys/class/net/ap0 ] || hacer sudo udevadm trigger --action=add "/sys/class/ieee80211/$PHY"
        echo "   Necesita los paquetes iw, dnsmasq y qrencode (están en paquetes.txt)."
        echo "   Quitarlo: sudo rm $REGLA_AP $AYUDANTE $SERVICIO $REGLA_PK && sudo systemctl daemon-reload"
    else
        aviso "   Omitido: el punto de acceso de Ajustes no podrá encenderse (ver contraseñas y QR sí funciona)."
    fi
fi
echo

# ---------- 7) Qué falta ----------
azul "7) Últimos pasos (hazlos tú)"
cat <<EOF
   • Servicios (si aún no están activos):
       sudo systemctl enable --now NetworkManager bluetooth power-profiles-daemon
       sudo systemctl enable sddm        # solo si no usas otro gestor de inicio de sesión
   • Copia algunas imágenes o vídeos a ~/Pictures/wallpapers/
   • Cierra sesión, elige "niri" en SDDM y entra.
   • Abre la galería con Super+Shift+W y elige un fondo: matugen pintará todo con sus colores.
EOF
[ "$SIMULAR" = si ] && aviso "Fin de la simulación: no se cambió nada."
exit 0
