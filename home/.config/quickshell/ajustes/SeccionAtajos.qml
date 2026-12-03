import QtQuick
import Quickshell
import Quickshell.Io

// Atajos: los propios (niri.atajos → binds de ajustes.kdl, que mandan sobre config.kdl) y la lista de todos los
// que valen ahora, leída por ~/.local/bin/ajustes-atajos.py (config.kdl + sus include, el último gana).
// Ojo al capturar una tecla: niri se queda las combinaciones que ya usa (p. ej. Super+T abre la terminal), así
// que solo llegan aquí las libres; las ocupadas se eligen con los botones de modificador + la tecla sola.
Column {
    id: c

    property var raiz
    spacing: 8

    readonly property var tema: c.raiz.tema

    // ===== Datos =====
    property var todos: []
    readonly property var propios: c.raiz.valor("niri.atajos") || []
    Process {
        id: pLeer
        command: [c.raiz.bin + "ajustes-atajos.py"]
        running: true
        stdout: StdioCollector { onStreamFinished: { try { c.todos = JSON.parse(text) } catch (e) {} } }
    }
    // Tras cada cambio (ya validado por niri y escrito en ajustes.kdl) se vuelve a leer
    Connections { target: c.raiz; function onEstadoChanged() { releer.restart() } }
    Timer { id: releer; interval: 300; onTriggered: pLeer.running = true }

    function esPropio(b) { return b.archivo === "ajustes.kdl" && c.propios.some(a => c.raiz.teclaNormal(a.tecla) === b.clave) }

    // ===== Textos =====
    readonly property var acciones: ({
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
    readonly property var multimedia: ({
        "XF86AudioRaiseVolume": "Subir el volumen", "XF86AudioLowerVolume": "Bajar el volumen", "XF86AudioMute": "Silenciar",
        "XF86AudioMicMute": "Silenciar el micrófono", "XF86AudioPlay": "Reproducir o pausar", "XF86AudioStop": "Detener",
        "XF86AudioPrev": "Canción anterior", "XF86AudioNext": "Canción siguiente",
        "XF86MonBrightnessUp": "Subir el brillo", "XF86MonBrightnessDown": "Bajar el brillo"
    })
    readonly property var titulosIngles: ({
        "Open a Terminal: alacritty": "Abrir la terminal", "Run an Application: fuzzel": "Lanzador de apps (fuzzel)"
    })
    function descripcion(b) {
        if (c.multimedia[b.tecla]) return c.multimedia[b.tecla]
        if (b.titulo) return c.titulosIngles[b.titulo] || b.titulo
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
        return c.acciones[b.accion] || b.accion + (b.args.length ? " " + b.args.join(" ") : "")
    }
    readonly property var ordenGrupos: ["Tuyos", "Apps y escritorio", "Ventanas y columnas", "Workspaces", "Monitores", "Capturas",
                                        "Multimedia y brillo", "Sesión y sistema"]
    function grupo(b) {
        var todo = b.args.join(" ")
        if (c.esPropio(b)) return "Tuyos"
        if (b.tecla.indexOf("XF86") === 0) return "Multimedia y brillo"
        if (b.accion.indexOf("screenshot") === 0 || todo.indexOf("grabar") >= 0) return "Capturas"
        if (b.accion.indexOf("monitor") >= 0) return "Monitores"
        if (b.accion.indexOf("workspace") >= 0 || todo.indexOf("workspace-circular") >= 0) return "Workspaces"
        if (["quit", "power-off-monitors", "toggle-keyboard-shortcuts-inhibit", "show-hotkey-overlay"].indexOf(b.accion) >= 0
            || todo.indexOf("bloque") >= 0 || todo.indexOf("orca") >= 0) return "Sesión y sistema"
        if (b.accion === "spawn" || b.accion === "spawn-sh") return "Apps y escritorio"
        return "Ventanas y columnas"
    }
    readonly property var nombresTecla: ({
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
    function teclas(t) { return String(t).split("+").map(p => c.nombresTecla[p] || p) }

    // ===== Lista agrupada y filtrada =====
    property string filtro: ""
    readonly property var grupos: {
        var q = c.raiz.normal(c.filtro.trim())
        var porGrupo = {}
        c.todos.forEach(b => {
            var d = c.descripcion(b), g = c.grupo(b)
            if (q !== "" && c.raiz.normal([d, g, b.tecla, c.teclas(b.tecla).join(" ")].join(" ")).indexOf(q) < 0) return
            if (!porGrupo[g]) porGrupo[g] = []
            porGrupo[g].push({ b: b, d: d })
        })
        return c.ordenGrupos.filter(g => porGrupo[g]).map(g => ({ g: g, l: porGrupo[g] }))
    }

    // ===== Editor de un atajo nuevo =====
    property bool editando: false
    property bool mSuper: true
    property bool mCtrl: false
    property bool mAlt: false
    property bool mShift: false
    property string tecla: ""
    property string tipo: "app"
    property var app: null
    property string cmd: ""
    property string avisoTecla: ""
    property bool confirmarReemplazo: false
    function nuevo() {
        c.mSuper = true; c.mCtrl = false; c.mAlt = false; c.mShift = false
        c.tecla = ""; c.tipo = "app"; c.app = null; c.cmd = ""; c.avisoTecla = ""; c.confirmarReemplazo = false
        c.editando = true
    }
    readonly property string combo: (c.mSuper ? "Mod+" : "") + (c.mCtrl ? "Ctrl+" : "") + (c.mAlt ? "Alt+" : "") + (c.mShift ? "Shift+" : "") + c.tecla
    readonly property var choque: c.tecla === "" ? null : (c.todos.find(b => b.clave === c.raiz.teclaNormal(c.combo)) || null)
    readonly property bool choquePropio: !!c.choque && c.esPropio(c.choque)
    // Sin Super, Ctrl ni Alt solo valen teclas que no escriben (F1…F12, ImprPant…)
    readonly property bool teclaSola: ["Print", "Pause", "Insert", "Menu"].indexOf(c.tecla) >= 0 || /^F([1-9]|1[0-2])$/.test(c.tecla)
    readonly property string problema: c.tecla === "" ? "Elige una tecla."
        : !(c.mSuper || c.mCtrl || c.mAlt) && !c.teclaSola ? "Añade Super, Ctrl o Alt: sola, esa tecla dejaría de escribir."
        : c.choquePropio ? "Ya tienes un atajo con esas teclas."
        : c.tipo === "app" && !c.app ? "Elige la aplicación."
        : c.tipo === "cmd" && c.cmd.trim() === "" ? "Escribe el comando."
        : ""
    function guardar() {
        if (c.problema !== "") return
        if (c.choque && !c.confirmarReemplazo) { c.confirmarReemplazo = true; return }
        var a = { tecla: c.combo, tipo: c.tipo }
        if (c.tipo === "app") { a.app = c.app.id; a.nombre = c.app.name }
        else a.cmd = c.cmd.trim()
        c.raiz.aplicar({ "niri.atajos": c.propios.concat([a]) }, "Atajo nuevo: " + c.teclas(a.tecla).join("+"))
        c.editando = false
    }
    function quitar(i) {
        var a = c.propios[i]
        if (!a) return
        c.raiz.aplicar({ "niri.atajos": c.propios.filter((x, n) => n !== i) }, "Quitar atajo: " + c.teclas(a.tecla).join("+"))
    }
    // Tecla de Qt → nombre de xkb para niri
    readonly property var teclasQt: {
        var m = {}
        m[Qt.Key_Space] = "Space"; m[Qt.Key_Return] = "Return"; m[Qt.Key_Enter] = "Return"; m[Qt.Key_Tab] = "Tab"
        m[Qt.Key_Backspace] = "BackSpace"; m[Qt.Key_Delete] = "Delete"; m[Qt.Key_Insert] = "Insert"; m[Qt.Key_Home] = "Home"
        m[Qt.Key_End] = "End"; m[Qt.Key_PageUp] = "Page_Up"; m[Qt.Key_PageDown] = "Page_Down"; m[Qt.Key_Left] = "Left"
        m[Qt.Key_Right] = "Right"; m[Qt.Key_Up] = "Up"; m[Qt.Key_Down] = "Down"; m[Qt.Key_Minus] = "Minus"; m[Qt.Key_Equal] = "Equal"
        m[Qt.Key_Comma] = "Comma"; m[Qt.Key_Period] = "Period"; m[Qt.Key_Slash] = "Slash"; m[Qt.Key_Semicolon] = "Semicolon"
        m[Qt.Key_Apostrophe] = "Apostrophe"; m[Qt.Key_BracketLeft] = "BracketLeft"; m[Qt.Key_BracketRight] = "BracketRight"
        m[Qt.Key_Backslash] = "Backslash"; m[Qt.Key_Print] = "Print"; m[Qt.Key_Pause] = "Pause"; m[Qt.Key_Menu] = "Menu"
        m[Qt.Key_Ntilde] = "ntilde"; m[Qt.Key_Plus] = "plus"
        return m
    }
    function capturar(ev) {
        var k = ev.key
        if ([Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta, Qt.Key_Super_L, Qt.Key_Super_R, Qt.Key_AltGr].indexOf(k) >= 0) return
        if (k === Qt.Key_Escape) { c.raiz.soltarFoco(); return }
        var n = ""
        if (k >= Qt.Key_A && k <= Qt.Key_Z) n = String.fromCharCode(k)
        else if (k >= Qt.Key_0 && k <= Qt.Key_9) n = String.fromCharCode(k)
        else if (k >= Qt.Key_F1 && k <= Qt.Key_F12) n = "F" + (k - Qt.Key_F1 + 1)
        else n = c.teclasQt[k] || ""
        if (n === "") { c.avisoTecla = ev.modifiers & Qt.ShiftModifier ? "Esa no: suelta Mayús y elige Shift con su botón." : "Esa tecla no se puede usar."; return }
        c.avisoTecla = ""
        c.confirmarReemplazo = false
        var m = ev.modifiers
        if (m & (Qt.MetaModifier | Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier)) {
            c.mSuper = !!(m & Qt.MetaModifier); c.mCtrl = !!(m & Qt.ControlModifier)
            c.mAlt = !!(m & Qt.AltModifier); c.mShift = !!(m & Qt.ShiftModifier)
        }
        c.tecla = n
        c.raiz.soltarFoco()
    }
    onComboChanged: c.confirmarReemplazo = false

    // ===== Tus atajos =====
    Etiqueta { s: c.raiz; tema: c.tema; texto: "Tus atajos" }
    Ancla {
        raiz: c.raiz
        opId: "niri.atajos"
        Column {
            width: parent.width
            spacing: 6
            Text {
                visible: c.propios.length === 0 && !c.editando
                width: parent.width
                wrapMode: Text.Wrap
                text: "Aún no tienes atajos propios. Crea uno para abrir una app o ejecutar un comando."
                font.family: c.raiz.fuente
                font.pixelSize: 11
                color: c.raiz.alfa(c.tema.surfaceText, 0.65)
            }
            Repeater {
                model: c.propios
                delegate: Rectangle {
                    id: filaP
                    required property var modelData
                    required property int index
                    width: parent.width
                    height: 40
                    radius: 12
                    color: c.raiz.alfa(c.tema.surfaceText, 0.04)
                    Teclas { raiz: c.raiz; id: tcP; x: 12; anchors.verticalCenter: parent.verticalCenter; lista: c.teclas(filaP.modelData.tecla) }
                    Text {
                        anchors.left: tcP.right
                        anchors.leftMargin: 14
                        anchors.right: quitarP.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight
                        text: filaP.modelData.tipo === "app" ? "Abrir " + (filaP.modelData.nombre || filaP.modelData.app) : "Ejecuta: " + filaP.modelData.cmd
                        font.family: c.raiz.fuente
                        font.pixelSize: 12
                        color: c.tema.surfaceText
                    }
                    Boton {
                        id: quitarP
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        tema: c.tema
                        icono: c.raiz.ic(0xF0156)
                        colorIcono: "#ff8a80"
                        onClic: c.quitar(filaP.index)
                    }
                }
            }
            BotonTexto {
                visible: !c.editando
                tema: c.tema
                fuente: c.raiz.fuente
                texto: "+ Nuevo atajo"
                onClic: c.nuevo()
            }

            // ---------- Editor ----------
            Rectangle {
                visible: c.editando
                width: parent.width
                height: colEd.implicitHeight + 24
                radius: 14
                color: c.raiz.alfa(c.tema.primary, 0.06)
                border.width: 1
                border.color: c.raiz.alfa(c.tema.primary, 0.35)
                Column {
                    id: colEd
                    x: 12; y: 12
                    width: parent.width - 24
                    spacing: 10

                    // Teclas
                    Text {
                        width: parent.width
                        text: "Teclas"
                        font.family: c.raiz.fuente
                        font.pixelSize: 12
                        font.bold: true
                        color: c.tema.surfaceText
                    }
                    Flow {
                        width: parent.width
                        spacing: 6
                        Chip { s: c.raiz; tema: c.tema; texto: "Super"; elegido: c.mSuper; onClic: c.mSuper = !c.mSuper }
                        Chip { s: c.raiz; tema: c.tema; texto: "Ctrl"; elegido: c.mCtrl; onClic: c.mCtrl = !c.mCtrl }
                        Chip { s: c.raiz; tema: c.tema; texto: "Alt"; elegido: c.mAlt; onClic: c.mAlt = !c.mAlt }
                        Chip { s: c.raiz; tema: c.tema; texto: "Shift"; elegido: c.mShift; onClic: c.mShift = !c.mShift }
                        Text {
                            height: 28
                            verticalAlignment: Text.AlignVCenter
                            text: "+"
                            font.family: c.raiz.fuente
                            font.pixelSize: 13
                            color: c.raiz.alfa(c.tema.surfaceText, 0.6)
                        }
                        // Captura: con el foco, la siguiente tecla que llegue
                        Rectangle {
                            id: captura
                            width: Math.max(150, tCaptura.implicitWidth + 24)
                            height: 28
                            radius: 14
                            color: captura.activeFocus ? c.raiz.alfa(c.tema.primary, 0.25) : c.raiz.alfa(c.tema.surfaceText, 0.07)
                            border.width: 1.5
                            border.color: captura.activeFocus ? c.tema.primary : c.raiz.alfa(c.tema.primary, 0.35)
                            activeFocusOnTab: true
                            Keys.onPressed: ev => { ev.accepted = true; c.capturar(ev) }
                            Text {
                                id: tCaptura
                                anchors.centerIn: parent
                                text: captura.activeFocus ? "Pulsa una tecla…" : c.tecla !== "" ? (c.nombresTecla[c.tecla] || c.tecla) + "  (cambiar)" : "Elegir tecla"
                                font.family: c.raiz.fuente
                                font.pixelSize: 11
                                color: c.tema.surfaceText
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: captura.forceActiveFocus()
                            }
                        }
                    }
                    Row {
                        spacing: 10
                        Teclas { raiz: c.raiz; visible: c.tecla !== ""; lista: c.teclas(c.combo); anchors.verticalCenter: parent.verticalCenter }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: colEd.width - 200
                            wrapMode: Text.Wrap
                            text: c.avisoTecla !== "" ? c.avisoTecla
                                : c.choque && !c.choquePropio ? "Ahora hace: «" + c.descripcion(c.choque) + "». Se reemplazará."
                                : c.tecla === "" ? "Pulsa la combinación entera, por ejemplo Super+B. Si niri ya la usa, no llega aquí: elige los botones y luego la tecla sola."
                                : ""
                            font.family: c.raiz.fuente
                            font.pixelSize: 10
                            color: c.avisoTecla !== "" || (c.choque && !c.choquePropio) ? "#ffb4a8" : c.raiz.alfa(c.tema.surfaceText, 0.62)
                        }
                    }

                    // Acción
                    Text {
                        width: parent.width
                        text: "Qué hace"
                        font.family: c.raiz.fuente
                        font.pixelSize: 12
                        font.bold: true
                        color: c.tema.surfaceText
                    }
                    Row {
                        spacing: 6
                        Chip { s: c.raiz; tema: c.tema; texto: "Abrir una app"; elegido: c.tipo === "app"; onClic: c.tipo = "app" }
                        Chip { s: c.raiz; tema: c.tema; texto: "Ejecutar un comando"; elegido: c.tipo === "cmd"; onClic: c.tipo = "cmd" }
                    }
                    Row {
                        visible: c.tipo === "app" && !!c.app
                        spacing: 8
                        Image {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 22; height: 22
                            sourceSize: Qt.size(44, 44)
                            source: c.app ? Quickshell.iconPath(c.app.icon || "", "application-x-executable") : ""
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: c.app ? c.app.name : ""
                            font.family: c.raiz.fuente
                            font.pixelSize: 12
                            color: c.tema.surfaceText
                        }
                        BotonTexto { tema: c.tema; fuente: c.raiz.fuente; texto: "Cambiar"; onClic: c.app = null }
                    }
                    ElegirApp {
                        visible: c.tipo === "app" && !c.app
                        raiz: c.raiz
                        width: parent.width
                        maximo: 6
                        onElegida: entrada => c.app = entrada
                    }
                    Rectangle {
                        visible: c.tipo === "cmd"
                        width: parent.width
                        height: 34
                        radius: 10
                        color: c.raiz.alfa(c.tema.surfaceText, 0.07)
                        border.width: 1
                        border.color: campoCmd.activeFocus ? c.tema.primary : c.raiz.alfa(c.tema.primary, 0.35)
                        TextInput {
                            id: campoCmd
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            verticalAlignment: TextInput.AlignVCenter
                            clip: true
                            selectByMouse: true
                            maximumLength: 300
                            font.family: c.raiz.fuente
                            font.pixelSize: 12
                            color: c.tema.surfaceText
                            selectionColor: c.tema.primary
                            selectedTextColor: c.tema.primaryText
                            text: c.cmd
                            onTextChanged: c.cmd = text
                            Keys.onEscapePressed: c.raiz.soltarFoco()
                        }
                        Text {
                            visible: campoCmd.text === ""
                            anchors.left: parent.left
                            anchors.leftMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Por ejemplo: playerctl next"
                            font.family: c.raiz.fuente
                            font.pixelSize: 12
                            color: c.raiz.alfa(c.tema.surfaceText, 0.4)
                        }
                    }

                    // Guardar
                    Item {
                        width: parent.width
                        height: Math.max(tProblema.implicitHeight, botonesEd.height)
                        Text {
                            id: tProblema
                            anchors.left: parent.left
                            anchors.right: botonesEd.left
                            anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            wrapMode: Text.Wrap
                            text: c.problema
                            font.family: c.raiz.fuente
                            font.pixelSize: 10
                            color: c.raiz.alfa(c.tema.surfaceText, 0.62)
                        }
                        Row {
                            id: botonesEd
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8
                            BotonTexto { tema: c.tema; fuente: c.raiz.fuente; texto: "Cancelar"; onClic: c.editando = false }
                            BotonTexto {
                                tema: c.tema
                                fuente: c.raiz.fuente
                                lleno: c.problema === ""
                                peligro: c.confirmarReemplazo
                                opacity: c.problema === "" ? 1 : 0.45
                                texto: c.confirmarReemplazo ? "¿Reemplazar? Toca otra vez" : "Guardar atajo"
                                onClic: c.guardar()
                            }
                        }
                    }
                }
            }
        }
    }

    // ===== Todos los atajos =====
    Etiqueta { s: c.raiz; tema: c.tema; texto: "Todos los atajos" }
    Ancla {
        raiz: c.raiz
        opId: "atajos.lista"
        Column {
            width: parent.width
            spacing: 4
            Rectangle {
                width: parent.width
                height: 34
                radius: 10
                color: c.raiz.alfa(c.tema.surfaceText, 0.07)
                border.width: 1
                border.color: campoFiltro.activeFocus ? c.tema.primary : c.raiz.alfa(c.tema.primary, 0.35)
                TextInput {
                    id: campoFiltro
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    verticalAlignment: TextInput.AlignVCenter
                    clip: true
                    selectByMouse: true
                    font.family: c.raiz.fuente
                    font.pixelSize: 12
                    color: c.tema.surfaceText
                    selectionColor: c.tema.primary
                    selectedTextColor: c.tema.primaryText
                    onTextChanged: c.filtro = text
                    Keys.onEscapePressed: { text = ""; c.raiz.soltarFoco() }
                }
                Text {
                    visible: campoFiltro.text === ""
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    elide: Text.ElideRight
                    text: "Filtrar: captura, workspace, Super+W…"
                    font.family: c.raiz.fuente
                    font.pixelSize: 12
                    color: c.raiz.alfa(c.tema.surfaceText, 0.4)
                }
            }
            Text {
                visible: c.todos.length > 0 && c.grupos.length === 0
                width: parent.width
                text: "Ningún atajo coincide."
                font.family: c.raiz.fuente
                font.pixelSize: 11
                color: c.raiz.alfa(c.tema.surfaceText, 0.6)
                topPadding: 6
            }
            Repeater {
                model: c.grupos
                delegate: Column {
                    id: gr
                    required property var modelData
                    width: parent.width
                    spacing: 2
                    Text {
                        width: parent.width
                        topPadding: 10
                        bottomPadding: 2
                        text: gr.modelData.g + "  ·  " + gr.modelData.l.length
                        font.family: c.raiz.fuente
                        font.pixelSize: 11
                        font.bold: true
                        color: c.raiz.alfa(c.tema.primary, 0.9)
                    }
                    Repeater {
                        model: gr.modelData.l
                        delegate: Item {
                            id: fa
                            required property var modelData
                            width: gr.width
                            height: 30
                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: 4
                                anchors.right: tcA.left
                                anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                elide: Text.ElideRight
                                text: fa.modelData.d + (fa.modelData.b.bloqueado ? "  · también bloqueado" : "")
                                font.family: c.raiz.fuente
                                font.pixelSize: 11
                                color: c.tema.surfaceText
                            }
                            Teclas {
                                id: tcA
                                raiz: c.raiz
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                lista: c.teclas(fa.modelData.b.tecla)
                            }
                        }
                    }
                }
            }
        }
    }
}
