#!/usr/bin/env bash
# revisar-privacidad.sh — busca datos privados y enlaces mal hechos en el repositorio ANTES de subirlo.
# Sale con código 1 si encuentra algo que casi seguro es privado o un enlace que fallaría en otro equipo; las "palabras a revisar"
# (password, token…) solo se muestran: en el código del escritorio aparecen legítimamente.
set -uo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"
cd "$REPO"
grave=0

buscar() {   # buscar <descripción> <grep -E patrón> [grave]
    local desc="$1" patron="$2" esGrave="${3:-}"
    local r
    r="$(grep -rnIE --exclude-dir=.git --exclude=revisar-privacidad.sh -e "$patron" . 2>/dev/null | head -20)"
    if [ -n "$r" ]; then
        echo "-- $desc:"
        echo "$r" | sed 's/^/   /'
        [ -n "$esGrave" ] && grave=1
    fi
}
buscarLiteral() {   # buscarLiteral <descripción> <texto> — sin mostrar el texto buscado en pantalla
    local desc="$1" texto="$2"
    [ "${#texto}" -lt 3 ] && return
    local r
    r="$(grep -rnIF --exclude-dir=.git --exclude=revisar-privacidad.sh -e "$texto" . 2>/dev/null | cut -d: -f1,2 | head -10)"
    if [ -n "$r" ]; then
        echo "-- $desc (en estas líneas):"
        echo "$r" | sed 's/^/   /'
        grave=1
    fi
}

echo "== Revisión de privacidad de $REPO"
buscar "Llaves privadas / SSH" 'BEGIN [A-Z ]*PRIVATE KEY|ssh-(rsa|ed25519) AAAA' grave
buscar "Correos electrónicos" '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' grave
buscar "Direcciones MAC" '([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}' grave
buscar "Direcciones IP" '\b([0-9]{1,3}\.){3}[0-9]{1,3}\b'
buscar "Tokens / API keys con valor" '(api[_-]?key|token|secret|bearer)["'"'"' ]*[:=] *["'"'"'][A-Za-z0-9_\-]{12,}' grave
buscarLiteral "Tu ruta personal ($HOME)" "$HOME"
# Nombres de redes Wi-Fi guardadas (se leen de nmcli en el momento; no se escriben en ningún archivo)
if command -v nmcli >/dev/null; then
    while IFS= read -r red; do
        [ -n "$red" ] && buscarLiteral "Nombre de una red guardada" "$red"
    done < <(
        nmcli -t -f NAME connection show 2>/dev/null | grep -vE '^(lo|Wired connection [0-9]+|Punto de acceso)$'
        # El perfil del punto de acceso tiene un nombre fijo (wifi-compartir.py, sale en el código):
        # lo privado es el nombre de la red que emite (su SSID)
        nmcli -g 802-11-wireless.ssid connection show "Punto de acceso" 2>/dev/null
    )
fi
# Ubicación de la luz nocturna (debe quedar en 0,0 en el repo)
buscar "Coordenadas de la luz nocturna" 'property real (lat|lon): -?([1-9][0-9]*\.[0-9]*|0\.[0-9]*[1-9])' grave
# Diseño del escritorio: sin nombres de archivos ni nombre del saludo
disenos="home/.config/quickshell/escritorio/disenos.json"
if [ -f "$disenos" ] && ! jq -e '[.. | objects | select(has("elementos")) | .elementos[] | select(.tipo == "icono" or .tipo == "grupo" or .opciones.nombre != null)] | length == 0' "$disenos" >/dev/null 2>&1; then
    echo "-- $disenos contiene iconos, grupos o el nombre del saludo (o no se puede leer)"
    grave=1
fi
if [ -f "$disenos" ] && ! jq -e '(.fondos // {}) == {}' "$disenos" >/dev/null 2>&1; then
    echo "-- Hay nombres de fondos en el diseño del escritorio"
    grave=1
fi
if grep -q '^Author=' sddm/niri-matugen/metadata.desktop && grep '^Author=' sddm/niri-matugen/metadata.desktop | grep -vqFx 'Author=niri-kde'; then
    echo "-- Revisa el autor del tema niri-matugen"
    grave=1
fi
# Galería: «Difuminar» y «Difuminar al grabar o compartir» encendidos y nada de +18 guardado
galaj="home/.config/quickshell/galeria/ajustes.json"
if [ -f "$galaj" ] && ! jq -e '(.whDifuminar != false) and (.whDifuminarExpuesto != false) and (.seccion18 != true) and (has("adultos") | not)' "$galaj" >/dev/null 2>&1; then
    echo "-- $galaj tiene «Difuminar» o «Difuminar al grabar o compartir» apagado, «Sección +18» encendida o +18 guardado (o no se puede leer)"
    grave=1
fi
# Wallhaven: la clave de la cuenta y los fondos +18 descargados (sin mostrarlos)
[ -r "$HOME/.config/wallhaven/clave" ] && buscarLiteral "Clave de la API de Wallhaven" "$(cat "$HOME/.config/wallhaven/clave")"
if [ -f "$HOME/.local/state/galeria/wallhaven-descargas.json" ]; then
    while IFS= read -r id; do
        buscarLiteral "Nombre de un fondo +18 descargado" "wallhaven-$id"
    done < <(jq -r 'to_entries[] | select(.value.pureza != "sfw") | .key' "$HOME/.local/state/galeria/wallhaven-descargas.json" 2>/dev/null)
fi
for privado in wallhaven-favoritos.json wallhaven-descargas.json motionbgs-favoritos.json motionbgs-descargas.json; do
    if find . -path ./.git -prune -o -name "$privado" -print | grep -q .; then
        echo "-- $privado está en el repositorio (favoritos o descargas de la galería)"
        grave=1
    fi
done
if find . -path ./.git -prune -o -path '*wallhaven/clave' -print | grep -q .; then
    echo "-- La clave de Wallhaven está en el repositorio"
    grave=1
fi
for privado in clima-ciudad.json recordatorios.json; do
    if find . -path ./.git -prune -o -name "$privado" -print | grep -q .; then
        echo "-- $privado está en el repositorio (ciudad o recordatorios personales)"
        grave=1
    fi
done
# fastfetch: sin usuario, equipo, IP ni red en lo que sale en las capturas
for ff in home/.config/fastfetch/config.jsonc home/.config/matugen/templates/fastfetch.jsonc; do
    if [ -f "$ff" ] && grep -nE '"(title|localip|publicip|wifi|users)" *(,|\}|$)|user-name|host-name' "$ff"; then
        echo "-- $ff muestra usuario, equipo, IP o red (líneas de arriba)"
        grave=1
    fi
done
# Nombre del equipo
buscarLiteral "Nombre del equipo" "$(cat /etc/hostname 2>/dev/null)"

# Enlaces simbólicos: un enlace absoluto o roto no funcionaría en otro equipo (y puede delatar una ruta)
r="$(find . -path ./.git -prune -o -type l -lname '/*' -printf '   %p -> %l\n')"
if [ -n "$r" ]; then
    echo "-- Enlaces absolutos (deben ser relativos):"
    echo "$r"
    grave=1
fi
r="$(find . -path ./.git -prune -o -xtype l -printf '   %p -> %l\n')"
if [ -n "$r" ]; then
    echo "-- Enlaces rotos:"
    echo "$r"
    grave=1
fi
# Principal.qml: sin el enlace, el módulo arranca igual y solo deja un aviso en el registro
for modulo in home/.config/quickshell/*/; do
    modulo="${modulo%/}"
    [ "$(basename "$modulo")" = hola ] && continue
    if grep -hsE --exclude=Principal.qml 'Principal\.' "$modulo"/*.qml | grep -qv 'Principal\.qml' && [ ! -L "$modulo/Principal.qml" ]; then
        echo "-- $modulo usa Principal y no tiene el enlace ../hola/Principal.qml"
        grave=1
    fi
done

# Notas privadas para Claude Code: CLAUDE.md y ~/.config/notas/ nunca suben (tienen rutas, planes y nombres privados).
# Mira la carpeta y también lo que git ya tenga registrado (aunque se haya borrado de la carpeta).
n="$( { find . -path ./.git -prune -o \( -name CLAUDE.md -o -path '*/.config/notas' -o -path '*/.config/notas/*' \) -print
        git ls-files 2>/dev/null | grep -E '(^|/)CLAUDE\.md$|(^|/)\.config/notas(/|$)' | sed 's|^|./|'; } | sort -u | head -10)"
if [ -n "$n" ]; then
    echo "-- Notas privadas de Claude Code (CLAUDE.md o .config/notas/) dentro del repositorio:"
    echo "$n" | sed 's/^/   /'
    grave=1
fi

# Exclusiones privadas (opcional): ~/.config/sincronizar-excluir.txt, fuera del repositorio, un texto por línea.
# Falla si alguno aparece en nombres de archivo o en el contenido. No muestra el texto buscado.
EXCLUIR="$HOME/.config/sincronizar-excluir.txt"
if [ -r "$EXCLUIR" ]; then
    while IFS= read -r texto; do
        case "$texto" in ''|\#*) continue ;; esac
        n="$(find . -path ./.git -prune -o -iname "*$texto*" -print | head -10)"
        if [ -n "$n" ]; then
            echo "-- Archivos con un nombre de la lista privada de exclusión:"
            echo "$n" | sed 's/^/   /'
            grave=1
        fi
        r="$(grep -rnIiF --exclude-dir=.git --exclude=revisar-privacidad.sh -e "$texto" . 2>/dev/null | cut -d: -f1,2 | head -10)"
        if [ -n "$r" ]; then
            echo "-- Texto de la lista privada de exclusión (en estas líneas):"
            echo "$r" | sed 's/^/   /'
            grave=1
        fi
    done < "$EXCLUIR"
fi

echo "-- Palabras a revisar a mano (normalmente es código que PIDE la contraseña, no una contraseña):"
grep -rnIiE --exclude-dir=.git --exclude=revisar-privacidad.sh -e 'password *[:=] *["'"'"'][^"'"'"']+|passwd *=|psk *=' . | head -10 | sed 's/^/   /'

echo
if [ "$grave" -eq 0 ]; then
    echo "OK: no se encontraron datos privados claros. Revisa igualmente la lista de arriba si hay algo."
else
    echo "ATENCIÓN: hay posibles datos privados o enlaces mal hechos (arriba). Corrígelos antes de subir."
fi
exit "$grave"
