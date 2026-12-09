import QtQuick
import Quickshell
import Quickshell.Io

// Teclado → Idiomas del teclado: los activos (el primero es el predeterminado), ordenar, quitar y añadir con
// buscador. Se guarda en ajustes.json como "niri.kb.idiomas" (["us", "latam", "us(intl)"…]); root.generarKdl
// lo pasa a layout/variant de niri. Quitar uno no lo borra: sigue en «Añadir idioma».
// Nombres en español: ~/.local/bin/teclado-idiomas.py lista (catálogo de xkeyboard-config).
Column {
    id: c

    property var raiz
    spacing: 4

    readonly property var tema: c.raiz.tema
    readonly property var activos: c.raiz.valor("niri.kb.idiomas") || []
    property var todos: []
    property bool anadiendo: false
    property string busqueda: ""

    Process {
        id: pLista
        running: true
        command: [c.raiz.bin + "teclado-idiomas.py", "lista"]
        stdout: StdioCollector {
            onStreamFinished: { try { c.todos = JSON.parse(text) } catch (e) { c.todos = [] } }
        }
    }
    function nombre(cod) {
        var x = c.todos.find(i => i.c === cod)
        return x ? x.n : cod
    }
    function corto(cod) {
        var x = c.todos.find(i => i.c === cod)
        return x ? x.corto : cod.toUpperCase()
    }
    function poner(lista, titulo) { c.raiz.cambiar("niri.kb.idiomas", lista) }
    function mover(i, d) {
        var l = c.activos.slice()
        var j = i + d
        if (j < 0 || j >= l.length) return
        var t = l[i]; l[i] = l[j]; l[j] = t
        c.poner(l)
    }
    function quitar(i) {
        if (c.activos.length <= 1) return
        var l = c.activos.slice()
        l.splice(i, 1)
        c.poner(l)
    }
    function anadir(cod) {
        if (c.activos.indexOf(cod) >= 0) return
        c.poner(c.activos.concat([cod]))
        c.anadiendo = false
        c.busqueda = ""
    }
    // Sin acentos ni mayúsculas, para buscar «espanol» o «ingles»
    function plano(t) { return String(t).normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase() }
    readonly property var resultados: {
        if (!c.anadiendo) return []
        var q = c.plano(c.busqueda.trim())
        var r = c.todos.filter(i => c.activos.indexOf(i.c) < 0 && (q === "" || c.plano(i.n).indexOf(q) >= 0 || i.c.indexOf(q) === 0))
        return r.slice(0, 8)
    }

    Etiqueta { s: c.raiz; tema: c.tema; texto: "Idiomas del teclado" }
    Ancla {
        raiz: c.raiz
        opId: "niri.kb.idiomas"
        Column {
            width: parent.width
            spacing: 4
            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: "El primero es el predeterminado. Mod+Mayús+Espacio pasa al siguiente; con dos o más, la barra muestra cuál está activo."
                font.family: c.raiz.fuente
                font.pixelSize: 10
                color: c.raiz.alfa(c.tema.surfaceText, 0.62)
                bottomPadding: 4
            }
            Repeater {
                model: c.activos
                delegate: Rectangle {
                    id: fila
                    required property string modelData
                    required property int index
                    width: parent.width
                    height: 40
                    radius: 12
                    color: c.raiz.alfa(c.tema.surfaceText, maFila.containsMouse ? 0.07 : 0.03)
                    MouseArea { id: maFila; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                    Rectangle {
                        id: etiquetaCorta
                        x: 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(34, txtCorto.implicitWidth + 12)
                        height: 22
                        radius: 11
                        color: fila.index === 0 ? c.tema.primary : c.raiz.alfa(c.tema.primary, 0.15)
                        Text {
                            id: txtCorto
                            anchors.centerIn: parent
                            text: c.corto(fila.modelData)
                            font.family: c.raiz.fuente
                            font.pixelSize: 10
                            font.bold: true
                            color: fila.index === 0 ? c.tema.primaryText : c.tema.primary
                        }
                    }
                    Text {
                        anchors.left: etiquetaCorta.right
                        anchors.leftMargin: 10
                        anchors.right: botones.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight
                        text: c.nombre(fila.modelData) + (fila.index === 0 ? "  · predeterminado" : "")
                        font.family: c.raiz.fuente
                        font.pixelSize: 12
                        color: c.tema.surfaceText
                    }
                    Row {
                        id: botones
                        anchors.right: parent.right
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Boton {
                            tema: c.tema
                            icono: c.raiz.ic(0xF005D)          // subir
                            opacity: fila.index > 0 ? 1 : 0.3
                            onClic: c.mover(fila.index, -1)
                        }
                        Boton {
                            tema: c.tema
                            icono: c.raiz.ic(0xF0045)          // bajar
                            opacity: fila.index < c.activos.length - 1 ? 1 : 0.3
                            onClic: c.mover(fila.index, 1)
                        }
                        Boton {
                            tema: c.tema
                            icono: c.raiz.ic(0xF0156)          // quitar (siempre queda uno)
                            colorIcono: "#ff8a80"
                            opacity: c.activos.length > 1 ? 1 : 0.3
                            onClic: c.quitar(fila.index)
                        }
                    }
                }
            }
            Item { width: 1; height: 2 }
            Chip {
                visible: !c.anadiendo
                s: c.raiz; tema: c.tema
                texto: "+ Añadir idioma"
                onClic: { c.anadiendo = true; campo.forceActiveFocus() }
            }
            // Buscador de «Añadir idioma»
            Rectangle {
                visible: c.anadiendo
                width: parent.width
                height: 34
                radius: 12
                color: c.raiz.alfa(c.tema.surfaceText, 0.05)
                border.width: 1
                border.color: campo.activeFocus ? c.tema.primary : c.raiz.alfa(c.tema.primary, 0.35)
                TextInput {
                    id: campo
                    anchors.left: parent.left
                    anchors.right: cerrarBusqueda.left
                    anchors.leftMargin: 12
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    clip: true
                    font.family: c.raiz.fuente
                    font.pixelSize: 12
                    color: c.tema.surfaceText
                    selectionColor: c.tema.primary
                    text: c.busqueda
                    onTextEdited: c.busqueda = text
                    Keys.onEscapePressed: { c.anadiendo = false; c.busqueda = "" }
                    Keys.onReturnPressed: if (c.resultados.length) c.anadir(c.resultados[0].c)
                    Text {
                        visible: campo.text === ""
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Buscar idioma (p. ej. «francés», «portugués»)…"
                        font: campo.font
                        color: c.raiz.alfa(c.tema.surfaceText, 0.45)
                    }
                }
                Boton {
                    id: cerrarBusqueda
                    anchors.right: parent.right
                    anchors.rightMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    tema: c.tema
                    icono: c.raiz.ic(0xF0156)
                    onClic: { c.anadiendo = false; c.busqueda = "" }
                }
            }
            Repeater {
                model: c.resultados
                delegate: Rectangle {
                    id: res
                    required property var modelData
                    width: parent.width
                    height: 32
                    radius: 10
                    color: c.raiz.alfa(c.tema.primary, maRes.containsMouse ? 0.16 : 0)
                    Text {
                        x: 12
                        width: parent.width - 24
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight
                        text: res.modelData.n + "  · " + res.modelData.corto
                        font.family: c.raiz.fuente
                        font.pixelSize: 12
                        color: c.tema.surfaceText
                    }
                    MouseArea {
                        id: maRes
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: c.anadir(res.modelData.c)
                    }
                }
            }
        }
    }
}
