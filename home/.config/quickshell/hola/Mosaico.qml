import QtQuick

// Mosaico del panel rápido. Tres zonas y un solo clic cada una (sin doble clic):
//  - círculo del icono: encender/apagar (señal alternar)
//  - texto o flecha ›: desplegar dentro del panel (señal desplegar)
//  - clic derecho en cualquier parte: abrir su sección de Ajustes (señal ajustes)
Rectangle {
    id: m

    property var tema
    property string fuente: "JetBrainsMono Nerd Font"
    property string icono: ""
    property string titulo: ""
    property string detalle: ""
    property string insignia: ""        // texto aparte, p. ej. "Compartiendo"
    property bool activo: false
    property bool ocupado: false
    property bool abierto: false
    property bool sinAnim: false
    property bool alternable: true

    signal alternar()
    signal desplegar()
    signal ajustes()

    // Mientras el delegado se crea, `tema` aún no llegó: colores transparentes en vez de 174 advertencias por recarga
    readonly property var t: m.tema || ({ primary: Qt.rgba(0, 0, 0, 0), primaryText: Qt.rgba(0, 0, 0, 0),
        surface: Qt.rgba(0, 0, 0, 0), surfaceText: Qt.rgba(0, 0, 0, 0) })
    function alfa(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

    height: 46
    radius: 14
    color: m.activo ? m.alfa(m.t.primary, hover.hovered ? 0.28 : 0.2)
        : m.alfa(m.t.primary, hover.hovered ? 0.14 : 0.07)
    border.width: m.abierto ? 1 : 0
    border.color: m.alfa(m.t.primary, 0.6)
    Behavior on color {
        enabled: !m.sinAnim
        ColorAnimation { duration: 150 }
    }

    HoverHandler { id: hover }

    // Fondo: texto = desplegar; derecho = Ajustes
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: mouse => mouse.button === Qt.RightButton ? m.ajustes() : m.desplegar()
    }

    Rectangle {
        id: circulo
        x: 7
        anchors.verticalCenter: parent.verticalCenter
        width: 32
        height: 32
        radius: 16
        color: m.activo ? m.t.primary : m.alfa(m.t.primary, maCirculo.containsMouse ? 0.25 : 0.12)
        opacity: m.ocupado ? 0.6 : 1
        scale: maCirculo.pressed && !m.sinAnim ? 0.9 : 1
        Behavior on color {
            enabled: !m.sinAnim
            ColorAnimation { duration: 150 }
        }
        Text {
            anchors.centerIn: parent
            text: m.icono
            font.family: m.fuente
            font.pixelSize: 16
            color: m.activo ? m.t.primaryText : m.t.primary
        }
        MouseArea {
            id: maCirculo
            anchors.fill: parent
            anchors.margins: -3
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: mouse => mouse.button === Qt.RightButton ? m.ajustes()
                : m.alternable ? m.alternar() : m.desplegar()
        }
    }

    Column {
        anchors.left: circulo.right
        anchors.leftMargin: 8
        anchors.right: flecha.left
        anchors.rightMargin: 2
        anchors.verticalCenter: parent.verticalCenter
        Row {
            width: parent.width
            spacing: 5
            Text {
                width: Math.min(implicitWidth, parent.width - (chip.visible ? chip.width + 5 : 0))
                elide: Text.ElideRight
                text: m.titulo
                font.family: m.fuente
                font.pixelSize: 12
                font.bold: true
                color: m.t.surfaceText
            }
            Rectangle {
                id: chip
                visible: m.insignia !== ""
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(txtChip.implicitWidth + 10, 90)
                height: 15
                radius: 7.5
                color: m.t.primary
                Text {
                    id: txtChip
                    anchors.centerIn: parent
                    width: parent.width - 8
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: m.insignia
                    font.family: m.fuente
                    font.pixelSize: 9
                    font.bold: true
                    color: m.t.primaryText
                }
            }
        }
        Text {
            width: parent.width
            elide: Text.ElideRight
            text: m.detalle
            font.family: m.fuente
            font.pixelSize: 10
            color: m.alfa(m.t.surfaceText, 0.65)
        }
    }

    // › despliega (gira hacia abajo al estar abierto)
    Text {
        id: flecha
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        text: String.fromCodePoint(0xF0142)
        font.family: m.fuente
        font.pixelSize: 15
        color: m.alfa(m.t.surfaceText, hover.hovered ? 0.8 : 0.45)
        rotation: m.abierto ? 90 : 0
        Behavior on rotation {
            enabled: !m.sinAnim
            NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
        }
    }
}
