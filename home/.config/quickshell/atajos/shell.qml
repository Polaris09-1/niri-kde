//@ pragma IconTheme Papirus-Dark
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import "textos-atajos.js" as T

// Chuleta de atajos (Mod+Shift+/, o «Atajos de teclado» en el cajón). Solo corre mientras se ve:
// ~/.local/bin/atajos-abrir.sh la arranca (se abre sola) y al cerrarse termina.
// La lista sale de ~/.local/bin/ajustes-atajos.py (los que valen ahora, config.kdl + include) y los textos
// en español, de textos-atajos.js (enlace al de Ajustes: los dos dicen lo mismo).
// Escribir filtra; Esc o clic fuera cierra; «Editar en Ajustes» abre Ajustes → Atajos.
Scope {
    id: root

    Connections {
        target: Quickshell
        function onReloadCompleted() { Quickshell.inhibitReloadPopup() }
    }

    property string fuente: "JetBrainsMono Nerd Font"
    property bool abierto: false
    property bool visibleVentana: false
    property string salida: ""
    property string filtro: ""
    property var todos: []
    property var propios: []          // niri.atajos de Ajustes (para el grupo «Tuyos»)
    property bool cargado: false

    Colors { id: tema }
    function alfa(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
    function ic(cp) { return String.fromCodePoint(cp) }

    // ----- abrir / cerrar (al cerrarse, el proceso termina) -----
    Component.onCompleted: Principal.pedirEnfocada(n => { root.salida = n; root.listoParaAbrir() })
    function listoParaAbrir() { if (root.cargado && root.salida !== "" && !root.abierto && !cierre.running) root.abrir() }
    function abrir() {
        root.filtro = ""
        campo.text = ""
        root.visibleVentana = true
        root.abierto = true
        campo.forceActiveFocus()
    }
    function cerrar() {
        root.abierto = false
        cierre.restart()
    }
    Timer {
        id: cierre
        interval: 260
        onTriggered: { root.visibleVentana = false; Qt.quit() }
    }
    Connections {
        target: Quickshell
        function onScreensChanged() { if (root.abierto) root.cerrar() }
    }

    IpcHandler {
        target: "atajos"
        function toggle(): void { root.abierto ? root.cerrar() : root.abrir() }
        function cerrar(): void { root.cerrar() }
        function buscar(t: string): void { campo.text = t }
        function info(): string {
            return JSON.stringify({ abierto: root.abierto, total: root.todos.length, filas: root.filas.length,
                grupos: root.grupos.map(g => g.g + " (" + g.l.length + ")"), columnas: root.columnas.map(c => c.length), y: lista.contentY })
        }
    }

    // ----- datos -----
    Process {
        id: pLeer
        command: [Quickshell.env("HOME") + "/.local/bin/ajustes-atajos.py"]
        running: true
        environment: ({ LC_ALL: "C.UTF-8" })
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.todos = JSON.parse(text) } catch (e) { root.todos = [] }
                root.cargado = true
                root.listoParaAbrir()
            }
        }
        onExited: code => { if (code !== 0) { root.cargado = true; root.listoParaAbrir() } }
    }
    FileView {
        path: Quickshell.env("HOME") + "/.config/quickshell/ajustes/ajustes.json"
        onLoaded: { try { root.propios = JSON.parse(text())["niri.atajos"] || [] } catch (e) { root.propios = [] } }
    }
    function esPropio(b) { return b.archivo === "ajustes.kdl" && root.propios.some(a => T.teclaNormal(a.tecla) === b.clave) }

    // Una fila por acción: los que solo cambian en la última tecla se juntan («← / H»), y los números en un
    // rango («1…9»: Super+1 … Super+9 van cada uno a su workspace)
    readonly property var filas: {
        var l = [], por = {}
        root.todos.forEach(b => {
            var partes = b.tecla.split("+")
            var ultima = partes[partes.length - 1]
            var mods = partes.slice(0, -1)
            var num = /^[0-9]$/.test(ultima) && String(b.args[0] || "") === ultima
            var g = T.grupo(b, root.esPropio(b))
            var d = num ? T.descripcion(b).replace(/ \d+$/, "") : T.descripcion(b)
            var k = g + "|" + d + "|" + mods.join("+") + "|" + (num ? "n" : "")
            if (!por[k]) {
                por[k] = { b: b, d: d, g: g, mods: mods, num: num, ult: [] }
                l.push(por[k])
            }
            if (por[k].ult.indexOf(ultima) < 0) por[k].ult.push(ultima)
        })
        l.forEach(f => {
            var base = f.mods.length ? T.teclas(f.mods.join("+") + "+X").slice(0, -1) : []
            if (f.num && f.ult.length > 1) {
                f.ult.sort()
                var a = f.ult[0], z = f.ult[f.ult.length - 1]
                f.teclas = base.concat([a + "…" + z])
                f.d = f.d + " " + a + " a " + z
            } else {
                if (f.num) f.d = T.descripcion(f.b)
                f.teclas = base.concat([f.ult.map(u => T.teclas(u)[0]).join(" / ")])
            }
        })
        return l
    }
    readonly property var grupos: {
        var q = T.normal(root.filtro.trim())
        var partes = q === "" ? [] : q.split(/\s+/)
        var por = {}
        root.filas.forEach(f => {
            var todo = T.normal([f.d, f.g, f.b.tecla, f.teclas.join(" ")].join(" "))
            if (!partes.every(p => todo.indexOf(p) >= 0)) return
            if (!por[f.g]) por[f.g] = []
            por[f.g].push(f)
        })
        return T.ordenGrupos.filter(g => por[g]).map(g => ({ g: g, l: por[g] }))
    }
    // Columnas parejas leyendo de arriba abajo: los grupos largos siguen en la columna de al lado («(sigue)»)
    readonly property int numColumnas: caja.width > 900 ? 3 : 2
    readonly property var columnas: {
        var items = []
        root.grupos.forEach(g => {
            items.push({ t: "g", texto: g.g, g: g.g })
            g.l.forEach(f => items.push({ t: "f", f: f, g: g.g }))
        })
        var alto = it => it.t === "g" ? 2 : 1
        var total = items.reduce((n, it) => n + alto(it), 0)
        var meta = Math.ceil(total / root.numColumnas)
        var cols = [[]], usado = 0
        items.forEach((it, i) => {
            var siguienteEsFila = i + 1 < items.length && items[i + 1].t === "f"
            // Nueva columna si se pasa de la meta (un título nunca se queda solo al final)
            var cabe = usado + alto(it) + (it.t === "g" && siguienteEsFila ? 1 : 0) <= meta
            if (!cabe && cols[cols.length - 1].length > 0 && cols.length < root.numColumnas) {
                cols.push([])
                usado = 0
                if (it.t === "f") { cols[cols.length - 1].push({ t: "g", texto: it.g + " (sigue)", g: it.g }); usado = 2 }
            }
            cols[cols.length - 1].push(it)
            usado += alto(it)
        })
        return cols
    }
    onFiltroChanged: lista.contentY = 0

    // ----- ventana -----
    PanelWindow {
        screen: Principal.porNombre(root.salida) || Principal.pantalla
        visible: Principal.lista && root.visibleVentana
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "atajos"
        WlrLayershell.keyboardFocus: root.abierto ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        Rectangle {
            anchors.fill: parent
            color: "black"
            opacity: root.abierto ? 0.35 : 0
            Behavior on opacity { NumberAnimation { duration: 200 } }
            MouseArea { anchors.fill: parent; onClicked: root.cerrar() }
        }

        Rectangle {
            id: caja
            anchors.centerIn: parent
            width: Math.min(1180, parent.width - 120)
            height: Math.min(760, parent.height - 100)
            radius: 24
            color: root.alfa(tema.surface, 0.99)
            border.color: root.alfa(tema.primary, 0.5)
            border.width: 1.5
            scale: root.abierto ? 1 : 0.9
            opacity: root.abierto ? 1 : 0
            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 150 } }
            MouseArea { anchors.fill: parent }

            // Cabecera: título, buscador, editar
            Item {
                id: cabeza
                x: 22
                y: 18
                width: parent.width - 44
                height: 36
                Row {
                    id: titulo
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.ic(0xF030C)
                        font.family: root.fuente
                        font.pixelSize: 22
                        color: tema.primary
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Atajos de teclado"
                        font.family: root.fuente
                        font.pixelSize: 17
                        font.bold: true
                        color: tema.surfaceText
                    }
                }
                Rectangle {
                    id: buscador
                    anchors.left: titulo.right
                    anchors.leftMargin: 24
                    anchors.right: btnEditar.left
                    anchors.rightMargin: 12
                    height: 36
                    radius: 12
                    color: root.alfa(tema.surfaceText, 0.06)
                    border.color: campo.activeFocus ? tema.primary : root.alfa(tema.primary, 0.35)
                    border.width: 1.5
                    Text {
                        id: lupa
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.ic(0xF0349)
                        font.family: root.fuente
                        font.pixelSize: 15
                        color: root.alfa(tema.surfaceText, 0.6)
                    }
                    TextInput {
                        id: campo
                        anchors.left: lupa.right
                        anchors.leftMargin: 8
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        font.family: root.fuente
                        font.pixelSize: 13
                        color: tema.surfaceText
                        selectionColor: tema.primary
                        clip: true
                        onTextChanged: root.filtro = text
                        Keys.onEscapePressed: root.cerrar()
                        Text {
                            visible: campo.text === ""
                            text: "Busca: captura, volumen, workspace, Super+…"
                            font: campo.font
                            color: root.alfa(tema.surfaceText, 0.4)
                        }
                    }
                }
                Rectangle {
                    id: btnEditar
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: txtEditar.implicitWidth + 24
                    height: 32
                    radius: 12
                    color: root.alfa(tema.primary, maEditar.containsMouse ? 0.25 : 0.12)
                    Text {
                        id: txtEditar
                        anchors.centerIn: parent
                        text: "Editar en Ajustes"
                        font.family: root.fuente
                        font.pixelSize: 12
                        color: tema.surfaceText
                    }
                    MouseArea {
                        id: maEditar
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/ajustes-abrir.sh", "atajos"])
                            root.cerrar()
                        }
                    }
                }
            }

            Text {
                visible: root.cargado && root.grupos.length === 0
                anchors.centerIn: parent
                text: root.todos.length === 0 ? "No se pudo leer la configuración de niri." : "Ningún atajo coincide con «" + root.filtro + "»."
                font.family: root.fuente
                font.pixelSize: 13
                color: root.alfa(tema.surfaceText, 0.6)
            }

            Flickable {
                id: lista
                x: 22
                anchors.top: cabeza.bottom
                anchors.topMargin: 16
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 18
                width: parent.width - 44
                clip: true
                contentHeight: filaCols.implicitHeight
                boundsBehavior: Flickable.StopAtBounds

                Row {
                    id: filaCols
                    width: parent.width
                    spacing: 18
                    Repeater {
                        model: root.columnas
                        delegate: Column {
                            id: colu
                            required property var modelData
                            width: (filaCols.width - filaCols.spacing * (root.numColumnas - 1)) / root.numColumnas
                            Repeater {
                                model: colu.modelData
                                delegate: Item {
                                    id: elem
                                    required property var modelData
                                    required property int index
                                    readonly property bool esTitulo: elem.modelData.t === "g"
                                    width: colu.width
                                    // Sin sitio para descripción y teclas en una línea: las teclas bajan a la segunda
                                    readonly property bool dosLineas: !elem.esTitulo && descFila.implicitWidth + teclasFila.width + 24 > elem.width
                                    height: elem.esTitulo ? (elem.index === 0 ? 24 : 40) : elem.dosLineas ? 52 : 28
                                    Text {
                                        visible: elem.esTitulo
                                        anchors.bottom: parent.bottom
                                        anchors.bottomMargin: 6
                                        text: elem.modelData.texto || ""
                                        font.family: root.fuente
                                        font.pixelSize: 11
                                        font.bold: true
                                        font.letterSpacing: 0.5
                                        color: root.alfa(tema.primary, 0.9)
                                    }
                                    Rectangle {
                                        id: fila
                                        visible: !elem.esTitulo
                                        anchors.fill: parent
                                        radius: 8
                                        color: maFila.containsMouse ? root.alfa(tema.primary, 0.08) : "transparent"
                                        MouseArea { id: maFila; anchors.fill: parent; hoverEnabled: true }
                                        Text {
                                            id: descFila
                                            x: 6
                                            y: elem.dosLineas ? 5 : (parent.height - height) / 2
                                            width: elem.dosLineas ? parent.width - 12 : parent.width - teclasFila.width - 18
                                            elide: Text.ElideRight
                                            text: elem.esTitulo ? "" : elem.modelData.f.d
                                            font.family: root.fuente
                                            font.pixelSize: 12
                                            color: tema.surfaceText
                                        }
                                        Row {
                                            id: teclasFila
                                            anchors.right: parent.right
                                            anchors.rightMargin: 6
                                            y: elem.dosLineas ? parent.height - height - 4 : (parent.height - height) / 2
                                            spacing: 3
                                            Repeater {
                                                model: elem.esTitulo ? [] : elem.modelData.f.teclas
                                                delegate: Rectangle {
                                                    required property string modelData
                                                    width: Math.max(22, tk.implicitWidth + 12)
                                                    height: 22
                                                    radius: 6
                                                    color: root.alfa(tema.surfaceText, 0.08)
                                                    border.width: 1
                                                    border.color: root.alfa(tema.surfaceText, 0.22)
                                                    Text {
                                                        id: tk
                                                        anchors.centerIn: parent
                                                        text: modelData
                                                        font.family: root.fuente
                                                        font.pixelSize: 10
                                                        color: tema.surfaceText
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
