import QtQuick
import Quickshell
import Quickshell.Wayland

// Aviso grande en el centro de la pantalla para emparejar por Bluetooth (2026-12-08).
// Lo abre cualquier pregunta del agente (AgenteBluetooth.solicitud):
//   mostrar   → «Escribe 123 456 en el teclado y pulsa Enter» (+ puntos de lo ya escrito) · Cancelar
//   confirmar → «¿El otro aparato muestra 123 456?» · Sí / No
//   autorizar → «¿Permitir que X se conecte?» · Sí / No
//   pin       → campo para el PIN · Aceptar / Cancelar
// Teclado: solo el PIN toma el foco (Exclusive); en confirmar/autorizar, Enter = Sí y Esc = No si se
// hace clic en el aviso; en «mostrar» no se toca el foco (el código se escribe en el OTRO teclado).
PanelWindow {
    id: v

    property var s           // raíz de hola (fuente, alfa, ic, sinAnimaciones)
    property var tema
    property var ag          // AgenteBluetooth
    readonly property var q: v.ag ? v.ag.solicitud : null
    readonly property bool abierta: v.q !== null

    // En el monitor enfocado (2026-12-08); centrada sola: sin anclas, layer-shell la pone en el centro
    property string salida: ""
    screen: Principal.porNombre(v.salida) || Principal.pantalla
    visible: Principal.lista && v.abierta
    color: "transparent"
    implicitWidth: 460
    implicitHeight: tarjeta.implicitHeight + 40
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "hola-bt-codigo"
    WlrLayershell.keyboardFocus: !v.q ? WlrKeyboardFocus.None
        : v.q.tipo === "pin" ? WlrKeyboardFocus.Exclusive
        : v.q.tipo === "mostrar" ? WlrKeyboardFocus.None : WlrKeyboardFocus.OnDemand

    function codigo(t) { return (t || "").replace(/(\d{3})(\d{3})/, "$1 $2") }
    function si() { v.ag.responder(true, campo.text); campo.text = "" }
    function no() {
        if (v.q && v.q.tipo === "mostrar") v.ag.cancelar(v.q.mac)
        else v.ag.responder(false)
        campo.text = ""
    }

    onQChanged: {
        if (v.q) Principal.pedirEnfocada(n => v.salida = n)
        if (v.q && v.q.tipo === "pin") campo.forceActiveFocus()
    }

    Rectangle {
        id: tarjeta
        anchors.centerIn: parent
        width: 420
        implicitHeight: col.implicitHeight + 44
        radius: 26
        color: v.tema.surface
        border.width: 1
        border.color: v.s.alfa(v.tema.primary, 0.35)
        opacity: v.abierta ? 1 : 0
        scale: v.abierta || v.s.sinAnimaciones ? 1 : 0.92
        Behavior on scale { enabled: !v.s.sinAnimaciones; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        focus: true
        Keys.onReturnPressed: if (v.q && v.q.tipo !== "mostrar") v.si()
        Keys.onEnterPressed: if (v.q && v.q.tipo !== "mostrar") v.si()
        Keys.onEscapePressed: v.no()
        MouseArea { anchors.fill: parent; onPressed: tarjeta.forceActiveFocus() }

        Column {
            id: col
            x: 22
            y: 22
            width: parent.width - 44
            spacing: 12

            Row {
                spacing: 10
                width: parent.width
                Text {
                    text: v.s.ic(v.q && v.q.teclado ? 0xF030C : 0xF00AF)
                    font.family: v.s.fuente
                    font.pixelSize: 22
                    color: v.tema.primary
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    width: parent.width - 40
                    anchors.verticalCenter: parent.verticalCenter
                    elide: Text.ElideRight
                    text: v.q ? "Emparejar con " + v.q.nombre : ""
                    font.family: v.s.fuente
                    font.pixelSize: 15
                    font.bold: true
                    color: v.tema.surfaceText
                }
            }

            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: !v.q ? ""
                    : v.q.tipo === "mostrar" ? "Escribe este código en " + (v.q.teclado ? "el teclado" : "el dispositivo") + " y pulsa Enter:"
                    : v.q.tipo === "confirmar" ? "¿El otro aparato muestra este mismo código?"
                    : v.q.tipo === "autorizar" ? "¿Permitir que se conecte" + (v.q.servicio ? " (servicio " + v.q.servicio.slice(4, 8) + ")" : "") + "?"
                    : "Escribe el PIN del dispositivo (si no indica otro, prueba 0000 o 1234):"
                font.family: v.s.fuente
                font.pixelSize: 12
                color: v.s.alfa(v.tema.surfaceText, 0.8)
            }

            // El código, bien grande
            Text {
                visible: v.q !== null && v.q.codigo !== ""
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: v.q ? v.codigo(v.q.codigo) : ""
                font.family: v.s.fuente
                font.pixelSize: 46
                font.bold: true
                font.letterSpacing: 4
                color: v.tema.primary
            }
            // Cuántas cifras lleva escritas el otro teclado (BlueZ lo avisa en cada tecla)
            Row {
                visible: v.q !== null && v.q.tipo === "mostrar" && v.q.codigo.length === 6
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8
                Repeater {
                    model: 6
                    delegate: Rectangle {
                        required property int index
                        width: 10; height: 10; radius: 5
                        color: v.q && index < v.q.escritas ? v.tema.primary : v.s.alfa(v.tema.surfaceText, 0.18)
                    }
                }
            }

            Rectangle {
                visible: v.q !== null && v.q.tipo === "pin"
                width: parent.width
                height: 44
                radius: 14
                color: v.s.alfa(v.tema.surfaceText, 0.06)
                border.width: campo.activeFocus ? 1 : 0
                border.color: v.tema.primary
                TextInput {
                    id: campo
                    anchors.fill: parent
                    anchors.margins: 12
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: v.s.fuente
                    font.pixelSize: 18
                    color: v.tema.surfaceText
                    maximumLength: 16
                    inputMethodHints: Qt.ImhDigitsOnly
                    onAccepted: v.si()
                    Keys.onEscapePressed: v.no()
                }
            }

            Row {
                anchors.right: parent.right
                spacing: 8
                BotonTexto {
                    tema: v.tema
                    fuente: v.s.fuente
                    texto: v.q && v.q.tipo === "mostrar" ? "Cancelar" : v.q && v.q.tipo === "pin" ? "Cancelar" : "No"
                    onClic: v.no()
                }
                BotonTexto {
                    visible: v.q !== null && v.q.tipo !== "mostrar"
                    tema: v.tema
                    fuente: v.s.fuente
                    lleno: true
                    texto: v.q && v.q.tipo === "pin" ? "Aceptar" : "Sí"
                    onClic: v.si()
                }
            }
        }
    }
}
