# ~/.config/bash/escritorio.sh — prompt (starship) y fastfetch del escritorio. Lo carga ~/.bashrc.
# Colores: los generan las plantillas de matugen (starship.toml y fastfetch/config.jsonc).
[[ $- == *i* ]] || return 0
# ESCRITORIO_TERMINAL=1 solo lo ponen Mod+T (niri) y ~/.local/share/applications/Alacritty.desktop.
# Se quita enseguida para que no lo hereden los programas ni las terminales abiertas desde esta.
_escritorio_propia=${ESCRITORIO_TERMINAL:-}
unset ESCRITORIO_TERMINAL
# Dentro de Claude Code no se toca nada (ni prompt ni fastfetch)
[[ -n $CLAUDECODE ]] && { unset _escritorio_propia; return 0; }

# Ajustes → Terminal: ESCRITORIO_PROMPT=0 / ESCRITORIO_FASTFETCH=0 (archivo generado por ajustes-terminal.py)
ESCRITORIO_PROMPT=1 ESCRITORIO_FASTFETCH=1
[[ -r ~/.config/bash/ajustes.sh ]] && . ~/.config/bash/ajustes.sh

# Prompt de píldoras con los colores del fondo. Sin starship se queda el PS1 de ~/.bashrc.
if [[ $ESCRITORIO_PROMPT != 0 ]] && command -v starship >/dev/null 2>&1 && [[ $TERM != dumb ]]; then
    eval "$(starship init bash)"
fi

# fastfetch solo en la PRIMERA terminal de la sesión gráfica (luego, escribiendo `fastfetch`).
# La marca vive en $XDG_RUNTIME_DIR (se borra al cerrar sesión) y lleva el socket de niri,
# que es distinto en cada inicio de niri. Nunca por SSH, en VS Code ni sin terminal de verdad.
# Una terminal abierta desde otra app no lleva ESCRITORIO_TERMINAL: no lo muestra ni gasta la marca.
_escritorio_fastfetch() {
    [[ $_escritorio_propia == 1 && $ESCRITORIO_FASTFETCH != 0 ]] || return 0
    [[ -t 1 && -n $WAYLAND_DISPLAY && -z $SSH_CONNECTION && $TERM_PROGRAM != vscode ]] || return 0
    command -v fastfetch >/dev/null 2>&1 || return 0
    local id=${NIRI_SOCKET##*/}
    local marca="${XDG_RUNTIME_DIR:-/tmp}/fastfetch-mostrado-${id:-${XDG_SESSION_ID:-0}}"
    # set -C: crear la marca es atómico (si se abren dos terminales a la vez, solo una lo muestra)
    ( set -C; : > "$marca" ) 2>/dev/null || return 0
    fastfetch
}
_escritorio_fastfetch
unset -f _escritorio_fastfetch
unset _escritorio_propia ESCRITORIO_PROMPT ESCRITORIO_FASTFETCH
