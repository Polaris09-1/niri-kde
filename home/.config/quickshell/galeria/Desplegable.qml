import QtQuick

// Panel desplegable de la barra de arriba: crece desde su botón (esquina de arriba a la derecha) y se cierra
// al elegir, con Esc o con un clic fuera (eso lo hace shell.qml con raiz.desplegable = "").
// El contenido es un Component (lo pone cada pestaña) y se carga solo mientras está abierto.
Rectangle {
    id: d
    required property var raiz
    required property var c
    property bool abierto: false
    property Component contenido: null
    property real ancho: 380
    width: Math.min(d.ancho, d.raiz.escenaItem.width - 32)
    height: carga.height + 32
    radius: 20
    color: d.raiz.conAlfa(d.c.surface, 0.97)
    border.color: d.raiz.conAlfa(d.c.primary, 0.8)
    border.width: 1.5
    transformOrigin: Item.TopRight
    opacity: d.abierto ? 1 : 0
    scale: d.abierto ? 1 : 0.92
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: d.raiz.dur(140); easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: d.raiz.dur(160); easing.type: Easing.OutCubic } }

    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: w => w.accepted = true }   // no pasa a lo de debajo

    Loader {
        id: carga
        x: 16
        y: 16
        width: d.width - 32
        height: item ? item.implicitHeight : 0
        active: d.visible
        sourceComponent: d.contenido
    }
}
