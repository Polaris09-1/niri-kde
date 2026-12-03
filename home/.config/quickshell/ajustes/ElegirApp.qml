import QtQuick
import Quickshell

// Buscador de aplicaciones instaladas (DesktopEntries). Emite elegida(entrada) con la DesktopEntry
// (entrada.id sin ".desktop"). Lo usan Atajos (abrir una app) y Aplicaciones (apps al inicio).
Column {
    id: e

    property var raiz
    property var excluir: []          // ids que no se ofrecen (p. ej. las que ya arrancan solas)
    property int maximo: 8
    signal elegida(var entrada)

    width: parent ? parent.width : 400
    spacing: 6

    readonly property var lista: {
        var q = e.raiz.normal(campo.text.trim())
        var l = DesktopEntries.applications.values.filter(a => !a.noDisplay && e.excluir.indexOf(a.id) < 0)
        if (q !== "") l = l.filter(a => e.raiz.normal([a.name, a.genericName, a.id, (a.keywords || []).join(" ")].join(" ")).indexOf(q) >= 0)
        l = l.slice().sort((x, y) => x.name.localeCompare(y.name))
        return l.slice(0, e.maximo)
    }

    function enfocar() { campo.forceActiveFocus() }

    Rectangle {
        width: parent.width
        height: 34
        radius: 10
        color: e.raiz.alfa(e.raiz.tema.surfaceText, 0.07)
        border.width: 1
        border.color: campo.activeFocus ? e.raiz.tema.primary : e.raiz.alfa(e.raiz.tema.primary, 0.35)
        TextInput {
            id: campo
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            selectByMouse: true
            maximumLength: 60
            font.family: e.raiz.fuente
            font.pixelSize: 12
            color: e.raiz.tema.surfaceText
            selectionColor: e.raiz.tema.primary
            selectedTextColor: e.raiz.tema.primaryText
            onAccepted: if (e.lista.length > 0) e.elegida(e.lista[0])
            Keys.onEscapePressed: { campo.text = ""; e.raiz.soltarFoco() }
        }
        Text {
            visible: campo.text === ""
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: "Buscar una aplicación…"
            font.family: e.raiz.fuente
            font.pixelSize: 12
            color: e.raiz.alfa(e.raiz.tema.surfaceText, 0.4)
        }
    }

    Grid {
        id: rejilla
        width: parent.width
        columns: Math.max(1, Math.floor((width + 6) / 200))
        spacing: 6
        readonly property real ancho: (width - (columns - 1) * spacing) / columns
        Repeater {
            model: e.lista
            delegate: Rectangle {
                id: ficha
                required property var modelData
                width: rejilla.ancho
                height: 36
                radius: 10
                color: e.raiz.alfa(e.raiz.tema.primary, maFicha.containsMouse ? 0.2 : 0.07)
                Image {
                    id: icFicha
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    width: 22; height: 22
                    sourceSize: Qt.size(44, 44)
                    source: Quickshell.iconPath(ficha.modelData.icon || "", "application-x-executable")
                }
                Text {
                    anchors.left: icFicha.right
                    anchors.leftMargin: 8
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    elide: Text.ElideRight
                    text: ficha.modelData.name
                    font.family: e.raiz.fuente
                    font.pixelSize: 12
                    color: e.raiz.tema.surfaceText
                }
                MouseArea {
                    id: maFicha
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: e.elegida(ficha.modelData)
                }
            }
        }
    }
    Text {
        visible: e.lista.length === 0
        width: parent.width
        wrapMode: Text.Wrap
        text: "Ninguna aplicación coincide."
        font.family: e.raiz.fuente
        font.pixelSize: 11
        color: e.raiz.alfa(e.raiz.tema.surfaceText, 0.6)
    }
}
