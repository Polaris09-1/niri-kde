import QtQuick

// Chips con los monitores conectados (modo Monitores): el elegido es raiz.monSel, el mismo en las 3 pestañas.
// Mismo aspecto que los chips de Wallhaven y En movimiento.
Row {
    id: fila
    required property var raiz
    required property var paleta
    spacing: 6

    Repeater {
        model: fila.raiz.monitores
        delegate: Rectangle {
            id: chip
            required property var modelData
            readonly property bool activo: fila.raiz.selMon !== null && fila.raiz.selMon.conector === modelData.conector
            width: textoChip.width + 24
            height: 30
            radius: 15
            color: activo ? fila.paleta.primary : fila.raiz.conAlfa(fila.paleta.surface, zona.containsMouse ? 0.9 : 0.7)
            border.color: fila.raiz.conAlfa(fila.paleta.primary, activo ? 1 : 0.5)
            Behavior on color { ColorAnimation { duration: 150 } }
            Text {
                id: textoChip
                anchors.centerIn: parent
                text: chip.modelData.nombre + (chip.modelData.vertical ? " · vertical" : "")
                color: chip.activo ? fila.paleta.primaryText : fila.paleta.surfaceText
                font.pixelSize: 12
                font.bold: chip.activo
            }
            MouseArea {
                id: zona
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: fila.raiz.monSel = chip.modelData.conector
            }
        }
    }
}
