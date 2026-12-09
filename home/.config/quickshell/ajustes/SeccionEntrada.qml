import QtQuick
import Quickshell
import Quickshell.Io

// Teclado, mouse y touchpad: aquí solo la luz del teclado RGB (ASUS, asus-wmi, una zona). El resto lo pinta el catálogo debajo.
// Cada cambio pasa por root.cambiar → efectosFuera → ~/.local/bin/teclado-rgb.py aplicar.
// El brillo no se guarda en ajustes.json: es el del teclado (UPower) y también lo cambian las teclas Fn.
Column {
    id: c

    property var raiz
    spacing: 8

    readonly property var tema: c.raiz.tema
    function v(id) { return c.raiz.valor(id) }
    function op(id) { return c.raiz.opcionDe(id) }

    // ===== Estado del teclado (teclado-rgb.py info) =====
    property var info: null
    readonly property bool hayRgb: !!c.info && c.info.rgb
    readonly property bool permiso: !!c.info && c.info.permiso
    readonly property int brilloMax: c.info && c.info.max > 0 ? c.info.max : 3
    property int brillo: c.info && c.info.brillo !== null ? c.info.brillo : 0
    Process {
        id: pInfo
        command: [c.raiz.bin + "teclado-rgb.py", "info"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(text)
                    c.info = d
                    if (!deslizadorBrillo.arrastrando && d.brillo !== null) c.brillo = d.brillo
                } catch (e) {}
            }
        }
    }
    function leer() { if (!pInfo.running) pInfo.running = true }
    Component.onCompleted: c.leer()
    // Las teclas Fn también cambian el brillo: se vuelve a leer mientras la sección está abierta
    Timer { interval: 3000; running: c.visible && c.hayRgb; repeat: true; onTriggered: c.leer() }
    Timer { id: releer; interval: 600; onTriggered: c.leer() }
    Connections {
        target: c.raiz
        function onLuzCambiada() { releer.restart() }
    }

    // ===== Color que se verá =====
    // Misma cuenta que para_led() de teclado-rgb.py: mismo tono, saturación mínima 0,65, brillo máximo; casi gris = blanco
    function paraLed(col) {
        if (col.hsvSaturation < 0.08 || col.hsvHue < 0) return Qt.rgba(1, 1, 1, 1)
        return Qt.hsva(col.hsvHue, Math.max(col.hsvSaturation, 0.65), 1, 1)
    }
    readonly property string modo: c.v("teclado.luz.modo")
    readonly property color colorFondo: c.paraLed(c.tema.primary)
    readonly property color colorLuz: c.modo === "fijo" ? c.v("teclado.luz.color") : c.colorFondo
    readonly property bool encendida: c.modo !== "apagada" && c.brillo > 0
    readonly property bool respira: c.v("teclado.luz.efecto") === "respirar"
    readonly property var muestras: ["#ff0000", "#ff6a00", "#ffd000", "#00ff40", "#00e5ff", "#0050ff", "#8a2cff", "#ff5ad2", "#ffffff"]
    function aHex(col) {
        function h(x) { var s = Math.round(x * 255).toString(16); return s.length < 2 ? "0" + s : s }
        return "#" + h(col.r) + h(col.g) + h(col.b)
    }

    // Idiomas del teclado (lista ordenable y «Añadir idioma»)
    Idiomas { raiz: c.raiz; width: parent.width }

    // Rueda del teclado X66 (modos y círculos)
    RuedaAjustes { raiz: c.raiz; width: parent.width }

    Etiqueta { s: c.raiz; tema: c.tema; texto: "Luz del teclado" }

    // Sin teclado RGB compatible: solo un aviso (las opciones siguen en el buscador)
    Ancla {
        visible: !!c.info && !c.hayRgb
        raiz: c.raiz
        Text {
            width: parent.width
            wrapMode: Text.Wrap
            text: "Este equipo no tiene un teclado RGB compatible (falta /sys/class/leds/asus::kbd_backlight/kbd_rgb_mode). "
                + "Si antes funcionaba, puede que una actualización del kernel lo haya movido."
            font.family: c.raiz.fuente
            font.pixelSize: 12
            color: c.raiz.alfa(c.tema.surfaceText, 0.75)
        }
    }

    Column {
        visible: c.hayRgb
        width: parent.width
        spacing: 8

        // ===== Vista previa + color fijo =====
        Ancla {
            raiz: c.raiz
            opId: "teclado.luz.color"

            Rectangle {
                id: marco
                width: parent.width
                height: teclas.height + 28
                radius: 12
                color: Qt.rgba(0.07, 0.07, 0.08, 1)
                border.width: 1
                border.color: c.raiz.alfa(c.tema.primary, 0.25)

                Column {
                    id: teclas
                    anchors.centerIn: parent
                    spacing: 4
                    // Intensidad: brillo del teclado (y respiración, aproximada)
                    property real pulso: 1
                    opacity: c.encendida ? (0.35 + 0.65 * c.brillo / c.brilloMax) * teclas.pulso : 1
                    Behavior on opacity { enabled: !animRespirar.running; NumberAnimation { duration: 200 } }
                    SequentialAnimation {
                        id: animRespirar
                        running: c.respira && c.encendida && c.visible
                        loops: Animation.Infinite
                        readonly property int medio: [2600, 1700, 900][c.v("teclado.luz.velocidad")] || 1700
                        onRunningChanged: if (!running) teclas.pulso = 1
                        NumberAnimation { target: teclas; property: "pulso"; to: 0.08; duration: animRespirar.medio; easing.type: Easing.InOutSine }
                        NumberAnimation { target: teclas; property: "pulso"; to: 1; duration: animRespirar.medio; easing.type: Easing.InOutSine }
                    }
                    Repeater {
                        model: ["1234567890", "QWERTYUIOP", "ASDFGHJKLÑ", "ZXCVBNM,.-", " "]
                        delegate: Row {
                            id: fila
                            required property string modelData
                            required property int index
                            spacing: 4
                            x: index * 8
                            Repeater {
                                model: modelData.length
                                delegate: Rectangle {
                                    required property int index
                                    readonly property string letra: fila.modelData.charAt(index)
                                    width: letra === " " ? 200 : 30
                                    height: 26
                                    radius: 5
                                    color: Qt.rgba(0.12, 0.12, 0.13, 1)
                                    border.width: 1
                                    border.color: c.encendida ? Qt.rgba(c.colorLuz.r, c.colorLuz.g, c.colorLuz.b, 0.45) : Qt.rgba(1, 1, 1, 0.08)
                                    Behavior on border.color { ColorAnimation { duration: 250 } }
                                    Text {
                                        anchors.centerIn: parent
                                        text: parent.letra
                                        font.family: c.raiz.fuente
                                        font.pixelSize: 12
                                        font.bold: true
                                        color: c.encendida ? c.colorLuz : Qt.rgba(1, 1, 1, 0.25)
                                        Behavior on color { ColorAnimation { duration: 250 } }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: c.modo === "apagada" ? "Apagada. Las teclas Fn de brillo la vuelven a encender."
                    : c.modo === "fondo" ? "Sigue el color principal del fondo (" + c.aHex(c.tema.primary) + "), más vivo para que se vea en el teclado: "
                        + c.aHex(c.colorFondo) + ". Cambia solo con cada fondo."
                    : "Color fijo: " + String(c.v("teclado.luz.color")) + ". No cambia con el fondo."
                font.family: c.raiz.fuente
                font.pixelSize: 10
                color: c.raiz.alfa(c.tema.surfaceText, 0.62)
            }

            // Color fijo: muestras + campo hexadecimal
            Flow {
                visible: c.modo === "fijo"
                width: parent.width
                spacing: 8
                Repeater {
                    // El del fondo también, por si quieres dejarlo fijo
                    model: c.muestras.concat([c.aHex(c.colorFondo)])
                    delegate: Rectangle {
                        id: muestra
                        required property string modelData
                        required property int index
                        readonly property bool sel: String(c.v("teclado.luz.color")).toLowerCase() === modelData.toLowerCase()
                        width: 30
                        height: 30
                        radius: 15
                        color: modelData
                        border.width: muestra.sel ? 3 : 1
                        border.color: muestra.sel ? c.tema.surfaceText : c.raiz.alfa(c.tema.surfaceText, 0.25)
                        scale: maMuestra.containsMouse ? 1.1 : 1
                        Behavior on scale { NumberAnimation { duration: 120 } }
                        Text {
                            // La última es la del fondo actual
                            visible: muestra.index === c.muestras.length
                            anchors.centerIn: parent
                            text: c.raiz.ic(0xF03D8)
                            font.family: c.raiz.fuente
                            font.pixelSize: 13
                            color: "black"
                        }
                        MouseArea {
                            id: maMuestra
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (!muestra.sel) c.raiz.cambiar("teclado.luz.color", muestra.modelData)
                        }
                    }
                }
                Rectangle {
                    width: 110
                    height: 30
                    radius: 10
                    color: c.raiz.alfa(c.tema.surfaceText, 0.07)
                    border.width: 1
                    border.color: campoHex.activeFocus ? c.tema.primary : c.raiz.alfa(c.tema.primary, 0.35)
                    TextInput {
                        id: campoHex
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        verticalAlignment: TextInput.AlignVCenter
                        clip: true
                        selectByMouse: true
                        maximumLength: 7
                        validator: RegularExpressionValidator { regularExpression: /#?[0-9a-fA-F]{0,6}/ }
                        font.family: c.raiz.fuente
                        font.pixelSize: 12
                        color: c.tema.surfaceText
                        selectionColor: c.tema.primary
                        selectedTextColor: c.tema.primaryText
                        text: String(c.v("teclado.luz.color"))
                        function enviar() {
                            var t = campoHex.text.trim().replace(/^#?/, "#").toLowerCase()
                            if (/^#[0-9a-f]{6}$/.test(t)) { if (t !== String(c.v("teclado.luz.color")).toLowerCase()) c.raiz.cambiar("teclado.luz.color", t) }
                            else campoHex.text = String(c.v("teclado.luz.color"))
                        }
                        onAccepted: { campoHex.enviar(); c.raiz.soltarFoco() }
                        onActiveFocusChanged: if (!activeFocus) campoHex.enviar()
                        Keys.onEscapePressed: { campoHex.text = String(c.v("teclado.luz.color")); c.raiz.soltarFoco() }
                    }
                }
            }
        }

        // ===== Sin permiso: el color no se puede cambiar (el brillo sí) =====
        Ancla {
            visible: !!c.info && !c.permiso
            raiz: c.raiz
            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: "Falta el permiso para cambiar el color (el brillo sí funciona). Instala la regla una vez en una terminal:"
                font.family: c.raiz.fuente
                font.pixelSize: 12
                color: c.tema.surfaceText
            }
            TextEdit {
                id: comando
                width: parent.width
                wrapMode: TextEdit.WrapAnywhere
                readOnly: true
                selectByMouse: true
                // La regla la escribe teclado-rgb.py con tu usuario (misma que udev/90-teclado-rgb.rules.in del repo)
                text: "~/.local/bin/teclado-rgb.py regla | sudo tee /etc/udev/rules.d/90-teclado-rgb.rules >/dev/null && "
                    + "sudo udevadm control --reload && sudo udevadm trigger --action=add /sys/class/leds/asus::kbd_backlight"
                font.family: c.raiz.fuente
                font.pixelSize: 11
                color: c.tema.primary
                selectionColor: c.tema.primary
                selectedTextColor: c.tema.primaryText
            }
            Row {
                spacing: 8
                BotonTexto {
                    tema: c.tema
                    fuente: c.raiz.fuente
                    texto: "Copiar el comando"
                    // Por stdin, como el resto del escritorio
                    onClic: c.raiz.ejecutar(["sh", "-c", "printf '%s' \"$1\" | wl-copy", "sh", comando.text])
                }
                BotonTexto {
                    tema: c.tema
                    fuente: c.raiz.fuente
                    texto: "Ya la instalé"
                    // Vuelve a mirar el permiso y aplica el color
                    onClic: { c.raiz.ejecutar([c.raiz.bin + "teclado-rgb.py", "aplicar"]); releer.restart() }
                }
            }
        }

        FilaAjuste { op: c.op("teclado.luz.modo"); raiz: c.raiz; width: parent.width }
        FilaAjuste { visible: c.modo !== "apagada"; op: c.op("teclado.luz.efecto"); raiz: c.raiz; width: parent.width }
        FilaAjuste { visible: c.modo !== "apagada" && c.respira; op: c.op("teclado.luz.velocidad"); raiz: c.raiz; width: parent.width }

        // Brillo: el del teclado, al instante (UPower); no entra en el historial
        Ancla {
            visible: c.modo !== "apagada"
            raiz: c.raiz
            opId: "teclado.luz.brillo"
            FilaSimple {
                raiz: c.raiz
                t: "Brillo"
                a: "También con las teclas Fn. En 0 se apaga."
                Deslizador {
                    id: deslizadorBrillo
                    width: 200
                    tema: c.tema
                    conRueda: false
                    valor: c.brillo / c.brilloMax
                    onSoltado: p => {
                        var n = Math.round(p * c.brilloMax)
                        c.brillo = n
                        c.raiz.ejecutar([c.raiz.bin + "teclado-rgb.py", "brillo", String(n)])
                    }
                }
                Text {
                    width: 30
                    horizontalAlignment: Text.AlignRight
                    text: (deslizadorBrillo.arrastrando ? Math.round(deslizadorBrillo.vista * c.brilloMax) : c.brillo) + "/" + c.brilloMax
                    font.family: c.raiz.fuente
                    font.pixelSize: 11
                    color: c.tema.surfaceText
                }
            }
        }
    }

    Item { width: 1; height: 4 }
}
