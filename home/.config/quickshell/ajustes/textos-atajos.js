.pragma library
// Textos de los atajos de niri en español: los usan Ajustes → Atajos (SeccionAtajos.qml) y la chuleta (módulo atajos,
// por enlace). Cambiar aquí cambia los dos. b = un atajo de ~/.local/bin/ajustes-atajos.py.

function normal(t) { return String(t || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase() }
// "Mod+Shift+W" → "shift+super+w" (lo mismo que da ajustes-atajos.py en «clave»)
function teclaNormal(tecla) {
    var p = String(tecla).split("+")
    var mods = p.slice(0, -1).map(m => ["mod", "super", "win"].indexOf(m.toLowerCase()) >= 0 ? "super" : m.toLowerCase())
    mods = mods.filter((m, i) => mods.indexOf(m) === i).sort()
    return mods.concat([p[p.length - 1].toLowerCase()]).join("+")
}

var acciones = ({
    "toggle-overview": "Vista general", "close-window": "Cerrar la ventana",
    "focus-column-left-or-last": "Columna de la izquierda (en ciclo)", "focus-column-right-or-first": "Columna de la derecha (en ciclo)",
    "focus-window-down-or-top": "Ventana de abajo (en ciclo)", "focus-window-up-or-bottom": "Ventana de arriba (en ciclo)",
    "focus-column-left": "Columna de la izquierda", "focus-column-right": "Columna de la derecha",
    "focus-window-down": "Ventana de abajo", "focus-window-up": "Ventana de arriba",
    "move-column-left": "Mover la columna a la izquierda", "move-column-right": "Mover la columna a la derecha",
    "move-window-down": "Mover la ventana abajo", "move-window-up": "Mover la ventana arriba",
    "focus-column-first": "Primera columna", "focus-column-last": "Última columna",
    "move-column-to-first": "Mover la columna al principio", "move-column-to-last": "Mover la columna al final",
    "focus-monitor-left": "Monitor de la izquierda", "focus-monitor-right": "Monitor de la derecha",
    "focus-monitor-up": "Monitor de arriba", "focus-monitor-down": "Monitor de abajo",
    "move-column-to-monitor-left": "Mover la columna al monitor de la izquierda", "move-column-to-monitor-right": "Mover la columna al monitor de la derecha",
    "move-column-to-monitor-up": "Mover la columna al monitor de arriba", "move-column-to-monitor-down": "Mover la columna al monitor de abajo",
    "focus-workspace-down": "Workspace de abajo", "focus-workspace-up": "Workspace de arriba",
    "move-column-to-workspace-down": "Mover la columna al workspace de abajo", "move-column-to-workspace-up": "Mover la columna al workspace de arriba",
    "move-workspace-down": "Bajar el workspace", "move-workspace-up": "Subir el workspace",
    "consume-or-expel-window-left": "Meter o sacar la ventana hacia la izquierda", "consume-or-expel-window-right": "Meter o sacar la ventana hacia la derecha",
    "consume-window-into-column": "Meter la ventana en la columna", "expel-window-from-column": "Sacar la ventana de la columna",
    "switch-preset-column-width": "Cambiar el ancho de la columna", "switch-preset-column-width-back": "Cambiar el ancho (al revés)",
    "switch-preset-window-height": "Cambiar el alto de la ventana", "reset-window-height": "Alto automático",
    "maximize-column": "Maximizar la columna", "fullscreen-window": "Pantalla completa", "maximize-window-to-edges": "Maximizar hasta los bordes",
    "expand-column-to-available-width": "Ocupar el ancho libre", "center-column": "Centrar la columna",
    "center-visible-columns": "Centrar las columnas visibles", "toggle-window-floating": "Flotante o en mosaico",
    "switch-focus-between-floating-and-tiling": "Pasar entre flotantes y mosaico", "toggle-column-tabbed-display": "Columna en pestañas",
    "screenshot": "Captura de un área", "screenshot-screen": "Captura de la pantalla", "screenshot-window": "Captura de la ventana",
    "toggle-keyboard-shortcuts-inhibit": "Dejar que la app reciba los atajos", "quit": "Cerrar la sesión",
    "power-off-monitors": "Apagar las pantallas", "show-hotkey-overlay": "Ayuda de atajos de niri"
})
var multimedia = ({
    "XF86AudioRaiseVolume": "Subir el volumen", "XF86AudioLowerVolume": "Bajar el volumen", "XF86AudioMute": "Silenciar",
    "XF86AudioMicMute": "Silenciar el micrófono", "XF86AudioPlay": "Reproducir o pausar", "XF86AudioStop": "Detener",
    "XF86AudioPrev": "Canción anterior", "XF86AudioNext": "Canción siguiente",
    "XF86MonBrightnessUp": "Subir el brillo", "XF86MonBrightnessDown": "Bajar el brillo"
})
var titulosIngles = ({
    "Open a Terminal: alacritty": "Abrir la terminal", "Run an Application: fuzzel": "Lanzador de apps (fuzzel)"
})
function descripcion(b) {
    if (multimedia[b.tecla]) return multimedia[b.tecla]
    if (b.titulo) return titulosIngles[b.titulo] || b.titulo
    var todo = b.args.join(" ")
    if (b.accion === "spawn" || b.accion === "spawn-sh") {
        if (todo.indexOf("cajon") >= 0) return "Cajón de aplicaciones"
        if (todo.indexOf("workspace-circular.sh") >= 0) return todo.indexOf("abajo") >= 0 ? "Workspace de abajo (en ciclo)" : "Workspace de arriba (en ciclo)"
        if (todo.indexOf("orca") >= 0) return "Lector de pantalla (Orca)"
        var cmd = b.accion === "spawn" ? b.args[0].split("/").pop() + (b.args.length > 1 ? " " + b.args.slice(1).join(" ") : "") : b.args[0]
        return "Ejecuta: " + cmd
    }
    if (b.accion === "focus-workspace") return "Ir al workspace " + b.args[0]
    if (b.accion === "move-column-to-workspace") return "Mover la columna al workspace " + b.args[0]
    if (b.accion === "set-column-width") return "Ancho de la columna " + b.args[0].replace("%", " %")
    if (b.accion === "set-window-height") return "Alto de la ventana " + b.args[0].replace("%", " %")
    return acciones[b.accion] || b.accion + (b.args.length ? " " + b.args.join(" ") : "")
}
var ordenGrupos = ["Tuyos", "Apps y escritorio", "Ventanas y columnas", "Workspaces", "Monitores", "Capturas",
                                    "Multimedia y brillo", "Sesión y sistema"]
function grupo(b, propio) {
    var todo = b.args.join(" ")
    if (propio) return "Tuyos"
    if (b.tecla.indexOf("XF86") === 0) return "Multimedia y brillo"
    if (b.accion.indexOf("screenshot") === 0 || todo.indexOf("grabar") >= 0) return "Capturas"
    if (b.accion.indexOf("monitor") >= 0) return "Monitores"
    if (b.accion.indexOf("workspace") >= 0 || todo.indexOf("workspace-circular") >= 0) return "Workspaces"
    if (["quit", "power-off-monitors", "toggle-keyboard-shortcuts-inhibit", "show-hotkey-overlay"].indexOf(b.accion) >= 0
        || todo.indexOf("bloque") >= 0 || todo.indexOf("orca") >= 0) return "Sesión y sistema"
    if (b.accion === "spawn" || b.accion === "spawn-sh") return "Apps y escritorio"
    return "Ventanas y columnas"
}
var nombresTecla = ({
    "Mod": "Super", "Super": "Super", "Page_Down": "AvPág", "Page_Up": "RePág", "Left": "←", "Right": "→", "Up": "↑", "Down": "↓",
    "WheelScrollDown": "Rueda ↓", "WheelScrollUp": "Rueda ↑", "WheelScrollLeft": "Rueda ←", "WheelScrollRight": "Rueda →",
    "TouchpadScrollDown": "2 dedos ↓", "TouchpadScrollUp": "2 dedos ↑", "TouchpadScrollLeft": "2 dedos ←", "TouchpadScrollRight": "2 dedos →",
    "BracketLeft": "[", "BracketRight": "]", "Comma": ",", "Period": ".", "Minus": "-", "Equal": "=", "Slash": "/",
    "Semicolon": ";", "Apostrophe": "'", "Backslash": "\\", "Space": "Espacio", "Escape": "Esc", "Home": "Inicio", "End": "Fin",
    "Print": "ImprPant", "Delete": "Supr", "Insert": "Insert", "Return": "Enter", "BackSpace": "Retroceso", "Tab": "Tab",
    "ntilde": "Ñ", "plus": "+",
    "XF86AudioRaiseVolume": "Vol +", "XF86AudioLowerVolume": "Vol −", "XF86AudioMute": "Silencio", "XF86AudioMicMute": "Micro",
    "XF86AudioPlay": "Play", "XF86AudioStop": "Stop", "XF86AudioPrev": "Anterior", "XF86AudioNext": "Siguiente",
    "XF86MonBrightnessUp": "Brillo +", "XF86MonBrightnessDown": "Brillo −"
})
function teclas(t) { return String(t).split("+").map(p => nombresTecla[p] || p) }
