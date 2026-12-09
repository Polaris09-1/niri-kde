.pragma library
// Rueda del X66: modos y círculos (menú circular). Lo leen osd/Rueda.qml y Ajustes (enlace en ajustes/).
// Los atajos son los de FÁBRICA de cada app; si los cambiaste en la app, desactiva aquí ese elemento
// en Ajustes → Teclado → Rueda.
//
// Elemento: { id, t: texto, ic: icono Nerd Font, tipo: "modo" | "una" | "sub", ... }
//   modo: la rueda lo controla (mas / menos) hasta una pulsación corta
//   una:  se hace una vez (cmd)
//   sub:  abre un subnivel (hijos)
// Comando: { teclas: "ctrl+equal" } (wtype a la ventana enfocada) · { niri: [acción, args…] } ·
//          { osd: [función, args…] } · { sh: [programa, args…] }

// Modos de la rueda (doble pulsación pasa al siguiente). "volumen" es el normal.
var modos = [
    { id: "volumen", t: "Volumen", ic: 0xF057E, tipo: "modo", mas: { osd: ["volumen", "subir"] }, menos: { osd: ["volumen", "bajar"] } },
    { id: "brillo", t: "Brillo", ic: 0xF00E0, tipo: "modo", mas: { osd: ["brillo", "subir"] }, menos: { osd: ["brillo", "bajar"] } },
    { id: "espacios", t: "Espacios de trabajo", ic: 0xF0570, tipo: "modo", mas: { niri: ["focus-workspace-down"] }, menos: { niri: ["focus-workspace-up"] } },
    { id: "columnas", t: "Columnas", ic: 0xF0E04, tipo: "modo", mas: { niri: ["focus-column-right"] }, menos: { niri: ["focus-column-left"] } },
    { id: "multimedia", t: "Multimedia (±5 s)", ic: 0xF075A, tipo: "modo", mas: { sh: ["playerctl", "position", "5+"] }, menos: { sh: ["playerctl", "position", "5-"] } },
    { id: "zoom", t: "Zoom de la app", ic: 0xF0349, tipo: "modo", mas: { teclas: "ctrl+equal" }, menos: { teclas: "ctrl+minus" } }
]

// Opciones generales del círculo (van después de las de la app enfocada)
var generales = [
    { id: "g.modos", t: "Modo de la rueda", ic: 0xF0493, tipo: "sub", hijos: modos },
    { id: "g.multimedia", t: "Multimedia", ic: 0xF075A, tipo: "sub", hijos: [
        { id: "g.mm.play", t: "Reproducir / pausar", ic: 0xF040E, tipo: "una", cmd: { sh: ["playerctl", "play-pause"] } },
        { id: "g.mm.pista", t: "Pista (anterior / siguiente)", ic: 0xF04AD, tipo: "modo", mas: { sh: ["playerctl", "next"] }, menos: { sh: ["playerctl", "previous"] } },
        { id: "g.mm.buscar", t: "Adelantar / retroceder", ic: 0xF0D7F, tipo: "modo", mas: { sh: ["playerctl", "position", "5+"] }, menos: { sh: ["playerctl", "position", "5-"] } }
    ] },
    { id: "g.ventanas", t: "Ventanas", ic: 0xF10A9, tipo: "sub", hijos: [
        { id: "g.v.ancho", t: "Ancho de la columna", ic: 0xF0E0A, tipo: "modo", mas: { niri: ["set-column-width", "+10%"] }, menos: { niri: ["set-column-width", "-10%"] } },
        { id: "g.v.mover", t: "Mover la columna", ic: 0xF0E0C, tipo: "modo", mas: { niri: ["move-column-right"] }, menos: { niri: ["move-column-left"] } },
        { id: "g.v.flotante", t: "Flotante / mosaico", ic: 0xF0B2D, tipo: "una", cmd: { niri: ["toggle-window-floating"] } },
        { id: "g.v.max", t: "Maximizar columna", ic: 0xF0293, tipo: "una", cmd: { niri: ["maximize-column"] } }
    ] },
    { id: "g.captura", t: "Captura", ic: 0xF0100, tipo: "sub", hijos: [
        { id: "g.c.area", t: "Área", ic: 0xF0E51, tipo: "una", cmd: { niri: ["screenshot"] } },
        { id: "g.c.pantalla", t: "Pantalla", ic: 0xF0379, tipo: "una", cmd: { niri: ["screenshot-screen"] } }
    ] },
    { id: "g.silenciar", t: "Silenciar", ic: 0xF075F, tipo: "una", cmd: { osd: ["volumen", "silenciar"] } }
]

// Círculos por app: ids = trozos del app_id de niri (en minúsculas)
var apps = [
    { id: "krita", t: "Krita", ids: ["krita"], items: [
        { id: "krita.pincel", t: "Pincel", ic: 0xF00E3, tipo: "sub", hijos: [
            { id: "krita.tamano", t: "Tamaño", ic: 0xF0A49, tipo: "modo", mas: { teclas: "bracketright" }, menos: { teclas: "bracketleft" } },
            { id: "krita.opacidad", t: "Opacidad", ic: 0xF0CAB, tipo: "modo", mas: { teclas: "o" }, menos: { teclas: "i" } },
            { id: "krita.color", t: "Más claro / oscuro", ic: 0xF0765, tipo: "modo", mas: { teclas: "l" }, menos: { teclas: "k" } }
        ] },
        { id: "krita.rotar", t: "Girar lienzo", ic: 0xF0465, tipo: "modo", mas: { teclas: "6" }, menos: { teclas: "4" } },
        { id: "krita.zoom", t: "Zoom", ic: 0xF0349, tipo: "modo", mas: { teclas: "plus" }, menos: { teclas: "minus" } },
        { id: "krita.historial", t: "Deshacer / rehacer", ic: 0xF054C, tipo: "modo", mas: { teclas: "ctrl+shift+z" }, menos: { teclas: "ctrl+z" } },
        { id: "krita.espejo", t: "Espejo", ic: 0xF0A55, tipo: "una", cmd: { teclas: "m" } }
    ] },
    { id: "gimp", t: "GIMP", ids: ["gimp"], items: [
        { id: "gimp.tamano", t: "Tamaño del pincel", ic: 0xF0A49, tipo: "modo", mas: { teclas: "bracketright" }, menos: { teclas: "bracketleft" } },
        { id: "gimp.zoom", t: "Zoom", ic: 0xF0349, tipo: "modo", mas: { teclas: "plus" }, menos: { teclas: "minus" } },
        { id: "gimp.historial", t: "Deshacer / rehacer", ic: 0xF054C, tipo: "modo", mas: { teclas: "ctrl+y" }, menos: { teclas: "ctrl+z" } }
    ] },
    { id: "inkscape", t: "Inkscape", ids: ["inkscape"], items: [
        { id: "inkscape.zoom", t: "Zoom", ic: 0xF0349, tipo: "modo", mas: { teclas: "plus" }, menos: { teclas: "minus" } },
        { id: "inkscape.rotar", t: "Girar selección 15°", ic: 0xF0465, tipo: "modo", mas: { teclas: "bracketright" }, menos: { teclas: "bracketleft" } },
        { id: "inkscape.historial", t: "Deshacer / rehacer", ic: 0xF054C, tipo: "modo", mas: { teclas: "ctrl+shift+z" }, menos: { teclas: "ctrl+z" } }
    ] },
    { id: "kdenlive", t: "Kdenlive", ids: ["kdenlive"], items: [
        { id: "kdenlive.cuadro", t: "Fotograma a fotograma", ic: 0xF0D7F, tipo: "modo", mas: { teclas: "Right" }, menos: { teclas: "Left" } },
        { id: "kdenlive.zoom", t: "Zoom de la línea de tiempo", ic: 0xF0349, tipo: "modo", mas: { teclas: "ctrl+plus" }, menos: { teclas: "ctrl+minus" } },
        { id: "kdenlive.play", t: "Reproducir / pausar", ic: 0xF040E, tipo: "una", cmd: { teclas: "space" } },
        { id: "kdenlive.cortar", t: "Cortar el clip", ic: 0xF0190, tipo: "una", cmd: { teclas: "shift+r" } },
        { id: "kdenlive.historial", t: "Deshacer / rehacer", ic: 0xF054C, tipo: "modo", mas: { teclas: "ctrl+shift+z" }, menos: { teclas: "ctrl+z" } }
    ] },
    { id: "audacity", t: "Audacity", ids: ["audacity"], items: [
        { id: "audacity.zoom", t: "Zoom", ic: 0xF0349, tipo: "modo", mas: { teclas: "ctrl+1" }, menos: { teclas: "ctrl+3" } },
        { id: "audacity.cursor", t: "Mover el cursor", ic: 0xF0D7F, tipo: "modo", mas: { teclas: "Right" }, menos: { teclas: "Left" } },
        { id: "audacity.play", t: "Reproducir / parar", ic: 0xF040E, tipo: "una", cmd: { teclas: "space" } },
        { id: "audacity.historial", t: "Deshacer / rehacer", ic: 0xF054C, tipo: "modo", mas: { teclas: "ctrl+y" }, menos: { teclas: "ctrl+z" } }
    ] },
    { id: "libreoffice", t: "LibreOffice", ids: ["libreoffice", "soffice"], items: [
        { id: "lo.letra", t: "Tamaño de letra", ic: 0xF0B34, tipo: "modo", mas: { teclas: "ctrl+bracketright" }, menos: { teclas: "ctrl+bracketleft" } },
        { id: "lo.paginas", t: "Pantalla arriba / abajo", ic: 0xF0F49, tipo: "modo", mas: { teclas: "Next" }, menos: { teclas: "Prior" } },
        { id: "lo.historial", t: "Deshacer / rehacer", ic: 0xF054C, tipo: "modo", mas: { teclas: "ctrl+y" }, menos: { teclas: "ctrl+z" } }
    ] },
    { id: "navegador", t: "Navegador", ids: ["firefox", "zen", "chromium", "chrome"], items: [
        { id: "nav.pestanas", t: "Pestañas", ic: 0xF04E9, tipo: "modo", mas: { teclas: "ctrl+Next" }, menos: { teclas: "ctrl+Prior" } },
        { id: "nav.zoom", t: "Zoom", ic: 0xF0349, tipo: "modo", mas: { teclas: "ctrl+equal" }, menos: { teclas: "ctrl+minus" } },
        { id: "nav.historial", t: "Atrás / adelante", ic: 0xF0BB6, tipo: "modo", mas: { teclas: "alt+Right" }, menos: { teclas: "alt+Left" } },
        { id: "nav.recargar", t: "Recargar", ic: 0xF0450, tipo: "una", cmd: { teclas: "F5" } }
    ] },
    { id: "alacritty", t: "Terminal", ids: ["alacritty"], items: [
        { id: "term.desplazar", t: "Desplazar el historial", ic: 0xF0F49, tipo: "modo", mas: { teclas: "shift+Next" }, menos: { teclas: "shift+Prior" } },
        { id: "term.letra", t: "Tamaño de letra", ic: 0xF0B34, tipo: "modo", mas: { teclas: "ctrl+plus" }, menos: { teclas: "ctrl+minus" } }
    ] },
    { id: "dolphin", t: "Dolphin", ids: ["dolphin"], items: [
        { id: "dolphin.zoom", t: "Tamaño de los iconos", ic: 0xF0349, tipo: "modo", mas: { teclas: "ctrl+plus" }, menos: { teclas: "ctrl+minus" } },
        { id: "dolphin.historial", t: "Atrás / adelante", ic: 0xF0BB6, tipo: "modo", mas: { teclas: "alt+Right" }, menos: { teclas: "alt+Left" } },
        { id: "dolphin.pestanas", t: "Pestañas", ic: 0xF04E9, tipo: "modo", mas: { teclas: "ctrl+Tab" }, menos: { teclas: "ctrl+shift+Tab" } }
    ] },
    { id: "okular", t: "Okular", ids: ["okular"], items: [
        { id: "okular.paginas", t: "Páginas", ic: 0xF0F49, tipo: "modo", mas: { teclas: "Next" }, menos: { teclas: "Prior" } },
        { id: "okular.zoom", t: "Zoom", ic: 0xF0349, tipo: "modo", mas: { teclas: "ctrl+plus" }, menos: { teclas: "ctrl+minus" } }
    ] },
    { id: "video", t: "Vídeo", ids: ["mpv", "vlc", "haruna"], items: [
        { id: "video.buscar", t: "Adelantar / retroceder", ic: 0xF0D7F, tipo: "modo", mas: { teclas: "Right" }, menos: { teclas: "Left" } },
        { id: "video.play", t: "Reproducir / pausar", ic: 0xF040E, tipo: "una", cmd: { teclas: "space" } }
    ] },
    { id: "gwenview", t: "Gwenview", ids: ["gwenview"], items: [
        { id: "gwenview.fotos", t: "Foto anterior / siguiente", ic: 0xF02E9, tipo: "modo", mas: { teclas: "Right" }, menos: { teclas: "Left" } },
        { id: "gwenview.zoom", t: "Zoom", ic: 0xF0349, tipo: "modo", mas: { teclas: "ctrl+plus" }, menos: { teclas: "ctrl+minus" } },
        { id: "gwenview.girar", t: "Girar", ic: 0xF0465, tipo: "modo", mas: { teclas: "ctrl+r" }, menos: { teclas: "ctrl+shift+r" } }
    ] },
    { id: "obsidian", t: "Obsidian", ids: ["obsidian"], items: [
        { id: "obsidian.zoom", t: "Zoom", ic: 0xF0349, tipo: "modo", mas: { teclas: "ctrl+equal" }, menos: { teclas: "ctrl+minus" } },
        { id: "obsidian.historial", t: "Atrás / adelante", ic: 0xF0BB6, tipo: "modo", mas: { teclas: "ctrl+alt+Right" }, menos: { teclas: "ctrl+alt+Left" } }
    ] }
]

function appDe(appId) {
    var l = String(appId || "").toLowerCase()
    if (l === "") return null
    for (var i = 0; i < apps.length; i++)
        for (var j = 0; j < apps[i].ids.length; j++)
            if (l.indexOf(apps[i].ids[j]) >= 0) return apps[i]
    return null
}

// "ctrl+shift+z" → ["wtype", "-M", "ctrl", "-M", "shift", "-k", "z", "-m", "shift", "-m", "ctrl"]
function argsTeclas(spec) {
    var p = String(spec).split("+")
    var tecla = p.pop()
    if (tecla === "" && p.length) { p.pop(); tecla = "plus" }      // "ctrl++"
    var a = ["wtype"]
    p.forEach(m => a.push("-M", m))
    a.push("-k", tecla)
    p.slice().reverse().forEach(m => a.push("-m", m))
    return a
}

// Comando → argumentos para execDetached
function args(cmd) {
    if (!cmd) return null
    if (cmd.teclas) return argsTeclas(cmd.teclas)
    if (cmd.niri) return ["niri", "msg", "action"].concat(cmd.niri)
    if (cmd.osd) return ["qs", "-c", "osd", "ipc", "call", "osd"].concat(cmd.osd)
    if (cmd.sh) return cmd.sh
    return null
}

// Todos los ids de elementos (para Ajustes: ocultar elementos sueltos)
function todos() {
    var r = []
    function rec(l, grupo) { l.forEach(x => { r.push({ id: x.id, t: x.t, grupo: grupo, tipo: x.tipo }); if (x.hijos) rec(x.hijos, grupo) }) }
    rec(generales, "General")
    apps.forEach(a => rec(a.items, a.t))
    return r
}
