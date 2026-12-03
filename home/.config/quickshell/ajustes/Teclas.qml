import QtQuick

// Combinación de teclas como "teclas de teclado": ["Super", "Shift", "W"]
Row {
    id: tr
    property var raiz
    property var lista: []
    spacing: 3
    Repeater {
        model: tr.lista
        delegate: Rectangle {
            required property string modelData
            width: Math.max(22, tk.implicitWidth + 12)
            height: 22
            radius: 6
            color: tr.raiz.alfa(tr.raiz.tema.surfaceText, 0.08)
            border.width: 1
            border.color: tr.raiz.alfa(tr.raiz.tema.surfaceText, 0.22)
            Text {
                id: tk
                anchors.centerIn: parent
                text: modelData
                font.family: tr.raiz.fuente
                font.pixelSize: 10
                color: tr.raiz.tema.surfaceText
            }
        }
    }
}
