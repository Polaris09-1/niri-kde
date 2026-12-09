import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import "rueda-circulos.js" as C

// Rueda del Attack Shark X66: modos (giro), pulsación corta / larga / doble y menú circular.
//
// Entrada: la regla hwdb del repo (udev/61-rueda-x66.hwdb) cambia SOLO las teclas de volumen del X66 a
// XF86Launch5/6/7; niri las ata a ~/.local/bin/rueda-evento, que escribe una línea en la tubería
// $XDG_RUNTIME_DIR/rueda/eventos ("+", "-", "p", "m", "c"). Aquí se lee con un cat que la abre en lectura
// y escritura (nunca recibe fin de archivo). Las teclas de volumen de la laptop no cambian.
//
// Pulsaciones (niri no avisa al soltar): se usa la repetición de teclas de niri.
//   - otra "p" antes de (retardo de repetición - 60 ms) → doble
//   - una "p" tras el retardo → era una repetición: larga (~0,5 s con el retardo de 520 ms)
//   - nada en (retardo + 90 ms) → corta
// Corta: elige en el círculo; en un modo que no sea Volumen vuelve a Volumen; en Volumen silencia.
// Larga: abre el círculo (dentro, vuelve atrás). Doble: siguiente modo. Mod+pulsar ("m"): silenciar.
// Mod+Mayús+pulsar ("c"): abrir o cerrar el círculo.
Scope {
    id: r

    required property var osd          // shell del osd: tema (Colors), pastilla, volumen, brillo
    property var conf: ({})

    // ===== Ajustes (Ajustes → Teclado → Rueda) =====
    function opc(k, f) { var v = r.conf[k]; return v !== undefined && v !== null ? v : f }
    readonly property int retardo: Math.max(200, r.opc("niri.kb.delay", 600))
    readonly property var modosActivos: r.opc("rueda.modos", C.modos.map(m => m.id))
    readonly property var appsApagadas: r.opc("rueda.appsApagadas", [])
    readonly property var ocultos: r.opc("rueda.ocultos", [])
    readonly property bool sinAnim: r.opc("niri.ap.anim", "normal") === "no"

    // ===== Estado =====
    property string modoBase: "volumen"
    property var modoTemporal: null        // elemento del círculo que la rueda controla
    property string appTemporal: ""
    property bool abierto: false
    property var niveles: []               // pila: [{ titulo, items }]
    property int sel: 0
    readonly property var nivel: r.niveles.length ? r.niveles[r.niveles.length - 1] : null
    readonly property var items: r.nivel ? r.nivel.items : []

    // ===== Tubería de eventos =====
    readonly property string carpeta: Quickshell.env("XDG_RUNTIME_DIR") + "/rueda"
    Process {
        id: lector
        running: true
        command: ["sh", "-c", "mkdir -p -m 700 \"$1\" && { [ -p \"$1/eventos\" ] || mkfifo -m 600 \"$1/eventos\"; } && exec cat 0<>\"$1/eventos\"", "sh", r.carpeta]
        stdout: SplitParser { onRead: l => r.evento(l.trim()) }
        onExited: reintentar.start()
    }
    Timer { id: reintentar; interval: 2000; onTriggered: lector.running = true }

    function evento(e) {
        if (e === "+" || e === "-") r.giro(e === "+" ? 1 : -1)
        else if (e === "p") r.pulso()
        else if (e === "m") r.ejecutar({ osd: ["volumen", "silenciar"] })
        else if (e === "c") r.abierto ? r.cerrar() : r.abrirCirculo()
    }

    // ===== Corta / larga / doble =====
    property string fase: "libre"          // libre | esperando | sostenida | doble
    property real inicio: 0
    Timer {
        id: tCorta
        interval: r.retardo + 90
        onTriggered: { r.fase = "libre"; r.corta() }
    }
    Timer {
        id: tSuelta
        interval: 150
        onTriggered: {
            if (r.fase === "doble" && Date.now() - r.inicio < r.retardo + 150) { tSuelta.restart(); return }
            r.fase = "libre"
        }
    }
    function pulso() {
        var ahora = Date.now()
        if (r.fase === "sostenida" || r.fase === "doble") { tSuelta.restart(); return }   // repeticiones
        if (r.fase === "libre") { r.fase = "esperando"; r.inicio = ahora; tCorta.restart(); return }
        // esperando
        tCorta.stop()
        if (ahora - r.inicio >= r.retardo - 60) { r.fase = "sostenida"; tSuelta.restart(); r.larga() }
        else { r.fase = "doble"; r.inicio = ahora; tSuelta.restart(); r.doble() }
    }

    function corta() {
        if (r.abierto) { r.elegir(r.sel); return }
        if (r.modoTemporal || r.modoBase !== "volumen") {
            r.modoTemporal = null
            r.modoBase = "volumen"
            r.avisar(0xF057E, "Rueda: Volumen")
            return
        }
        r.ejecutar({ osd: ["volumen", "silenciar"] })
    }
    function larga() { if (r.abierto) r.atras(); else r.abrirCirculo() }
    function doble() {
        if (r.abierto) return
        var l = C.modos.filter(m => r.modosActivos.indexOf(m.id) >= 0)
        if (l.length === 0) return
        var i = l.findIndex(m => m.id === r.modoBase)
        var m = l[(i + 1) % l.length]
        r.modoTemporal = null
        r.modoBase = m.id
        r.avisar(m.ic, "Rueda: " + m.t)
    }

    function giro(dir) {
        if (r.abierto) {
            var n = r.items.length
            if (n) r.sel = (r.sel + dir + n) % n
            return
        }
        var m = r.modoTemporal || C.modos.find(x => x.id === r.modoBase) || C.modos[0]
        r.ejecutar(dir > 0 ? m.mas : m.menos)
        // Volumen y brillo muestran su propia pastilla; lo demás, el nombre del modo
        if (!(m.mas && m.mas.osd)) r.avisar(m.ic, (r.appTemporal ? r.appTemporal + " · " : "") + m.t)
    }

    // ===== Comandos =====
    function ejecutar(cmd) {
        if (!cmd) return
        if (cmd.osd) {
            var f = cmd.osd[0], a = cmd.osd[1]
            if (f === "volumen") {
                if (a === "subir") r.osd.cambiarVolumen(r.osd.pasoVolumen)
                else if (a === "bajar") r.osd.cambiarVolumen(-r.osd.pasoVolumen)
                else r.osd.alternarSilencio()
            } else if (f === "brillo") r.osd.cambiarBrillo(a === "subir" ? r.osd.pasoBrillo : -r.osd.pasoBrillo)
            return
        }
        var l = C.args(cmd)
        if (l) Quickshell.execDetached(l)
    }
    function avisar(icono, texto) {
        r.osd.libreIcono = String.fromCodePoint(icono)
        r.osd.libreTexto = texto
        r.osd.libreValor = -1
        r.osd.mostrar("libre")
    }

    // ===== Círculo =====
    // Primero las opciones de la app enfocada; después las generales; al final "Cerrar"/"Atrás".
    property string appId: ""
    Process {
        id: pFoco
        command: ["niri", "msg", "-j", "focused-window"]
        stdout: StdioCollector {
            onStreamFinished: {
                var id = ""
                try { var w = JSON.parse(text); id = w && w.app_id ? w.app_id : "" } catch (e) {}
                r.appId = id
                r.mostrarRaiz()
            }
        }
    }
    function visibles(l) { return l.filter(x => r.ocultos.indexOf(x.id) < 0) }
    // Sale en el monitor enfocado (2026-12-08; antes siempre en el principal)
    property string salida: ""
    function abrirCirculo() {
        Principal.pedirEnfocada(n => {
            r.salida = n
            if (!pFoco.running) pFoco.running = true
        })
    }
    function mostrarRaiz() {
        var app = C.appDe(r.appId)
        if (app && r.appsApagadas.indexOf(app.id) >= 0) app = null
        var l = (app ? r.visibles(app.items).map(x => Object.assign({ app: app.t }, x)) : []).concat(r.visibles(C.generales))
        l.push({ id: "atras", t: "Cerrar", ic: 0xF0156, tipo: "atras" })
        r.niveles = [{ titulo: app ? app.t + " y general" : "Rueda", items: l, app: app ? app.t : "" }]
        r.sel = 0
        r.abierto = true
    }
    function atras() {
        if (r.niveles.length <= 1) { r.cerrar(); return }
        r.niveles = r.niveles.slice(0, -1)
        r.sel = 0
    }
    function cerrar() { r.abierto = false; r.niveles = [] }
    function elegir(i) {
        var x = r.items[i]
        if (!x) return
        if (x.tipo === "atras") { r.atras(); return }
        if (x.tipo === "sub") {
            var hijos = r.visibles(x.hijos).map(h => Object.assign({ app: x.app || "" }, h))
            hijos.push({ id: "atras", t: "Atrás", ic: 0xF004D, tipo: "atras" })
            r.niveles = r.niveles.concat([{ titulo: x.t, items: hijos, app: x.app || "" }])
            r.sel = 0
            return
        }
        r.cerrar()
        // Que el foco vuelva a la app antes de mandarle teclas
        accionDiferida.item = x
        accionDiferida.restart()
    }
    Timer {
        id: accionDiferida
        property var item: null
        interval: 150
        onTriggered: {
            var x = accionDiferida.item
            if (!x) return
            if (x.tipo === "una") { r.ejecutar(x.cmd); return }
            // modo: si es uno de los modos base, pasa a ser el modo; si no, temporal hasta una pulsación corta
            if (C.modos.some(m => m.id === x.id)) { r.modoTemporal = null; r.modoBase = x.id; r.appTemporal = "" }
            else { r.modoTemporal = x; r.appTemporal = x.app || "" }
            r.avisar(x.ic, "Rueda: " + (x.app ? x.app + " · " : "") + x.t)
        }
    }

    // ===== Vista del círculo =====
    PanelWindow {
        id: capa
        screen: Principal.porNombre(r.salida) || Principal.pantalla
        visible: Principal.lista && (r.abierto || fundido.running)
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "rueda"
        WlrLayershell.keyboardFocus: r.abierto ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        readonly property var tema: r.osd.colores
        readonly property real radio: 150
        property real p: r.abierto ? 1 : 0
        Behavior on p {
            enabled: !r.sinAnim
            NumberAnimation { id: fundido; duration: 140; easing.type: Easing.OutCubic }
        }

        Item {
            anchors.fill: parent
            focus: r.abierto
            Keys.onEscapePressed: r.cerrar()
            Keys.onLeftPressed: r.giro(-1)
            Keys.onRightPressed: r.giro(1)
            Keys.onUpPressed: r.giro(-1)
            Keys.onDownPressed: r.giro(1)
            Keys.onReturnPressed: r.elegir(r.sel)
            Keys.onBackPressed: r.atras()

            // Fondo: clic fuera = cerrar; derecho = atrás; rueda del mouse = girar
            Rectangle {
                anchors.fill: parent
                color: "black"
                opacity: 0.3 * capa.p
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: m => m.button === Qt.RightButton ? r.atras() : r.cerrar()
                    onWheel: w => r.giro(w.angleDelta.y < 0 ? 1 : -1)
                }
            }

            Item {
                id: circulo
                width: capa.radio * 2 + 110
                height: width
                anchors.centerIn: parent
                scale: 0.9 + 0.1 * capa.p
                opacity: capa.p

                Rectangle {
                    anchors.centerIn: parent
                    width: capa.radio * 2 + 90
                    height: width
                    radius: width / 2
                    color: Qt.rgba(capa.tema.surface.r, capa.tema.surface.g, capa.tema.surface.b, 0.97)
                    border.width: 1
                    border.color: Qt.rgba(capa.tema.primary.r, capa.tema.primary.g, capa.tema.primary.b, 0.5)
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: m => { if (m.button === Qt.RightButton) r.atras() }
                        onWheel: w => r.giro(w.angleDelta.y < 0 ? 1 : -1)
                    }
                }

                // Centro: nivel, opción resaltada y ayuda
                Column {
                    anchors.centerIn: parent
                    width: capa.radio * 1.15
                    spacing: 4
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        text: r.nivel ? r.nivel.titulo : ""
                        font.family: r.osd.fuente
                        font.pixelSize: 10
                        color: Qt.rgba(capa.tema.surfaceText.r, capa.tema.surfaceText.g, capa.tema.surfaceText.b, 0.6)
                    }
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        text: r.items[r.sel] ? r.items[r.sel].t + (r.items[r.sel].tipo === "sub" ? " ›" : "") : ""
                        font.family: r.osd.fuente
                        font.pixelSize: 15
                        font.bold: true
                        color: capa.tema.surfaceText
                    }
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: "Gira · pulsa para elegir\nmantén para volver · Esc"
                        font.family: r.osd.fuente
                        font.pixelSize: 9
                        color: Qt.rgba(capa.tema.surfaceText.r, capa.tema.surfaceText.g, capa.tema.surfaceText.b, 0.45)
                    }
                }

                Repeater {
                    model: r.items
                    delegate: Rectangle {
                        id: burbuja
                        required property var modelData
                        required property int index
                        readonly property real angulo: -Math.PI / 2 + burbuja.index * 2 * Math.PI / Math.max(1, r.items.length)
                        readonly property bool elegida: r.sel === burbuja.index
                        readonly property bool deApp: !!burbuja.modelData.app && r.niveles.length === 1
                        width: 54
                        height: 54
                        radius: 27
                        x: circulo.width / 2 + Math.cos(angulo) * capa.radio - width / 2
                        y: circulo.height / 2 + Math.sin(angulo) * capa.radio - height / 2
                        scale: burbuja.elegida ? 1.15 : 1
                        Behavior on scale {
                            enabled: !r.sinAnim
                            NumberAnimation { duration: 100 }
                        }
                        color: burbuja.elegida ? capa.tema.primary
                            : Qt.rgba(capa.tema.primary.r, capa.tema.primary.g, capa.tema.primary.b, burbuja.deApp ? 0.22 : 0.1)
                        border.width: burbuja.deApp && !burbuja.elegida ? 1 : 0
                        border.color: Qt.rgba(capa.tema.primary.r, capa.tema.primary.g, capa.tema.primary.b, 0.6)
                        Text {
                            anchors.centerIn: parent
                            text: String.fromCodePoint(burbuja.modelData.ic || 0xF0142)
                            font.family: r.osd.fuente
                            font.pixelSize: 20
                            color: burbuja.elegida ? capa.tema.primaryText : capa.tema.primary
                        }
                        // Subnivel: puntito
                        Rectangle {
                            visible: burbuja.modelData.tipo === "sub"
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 6
                            width: 7
                            height: 7
                            radius: 3.5
                            color: burbuja.elegida ? capa.tema.primaryText : capa.tema.primary
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            onEntered: r.sel = burbuja.index
                            onClicked: m => m.button === Qt.RightButton ? r.atras() : r.elegir(burbuja.index)
                        }
                    }
                }
            }
        }
    }
}
