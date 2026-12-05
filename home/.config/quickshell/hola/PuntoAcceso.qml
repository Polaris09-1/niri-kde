import QtQuick
import Quickshell
import Quickshell.Io

// Punto de acceso (hotspot). Panel Wi-Fi: versión compacta (interruptor + QR).
// Ajustes → Red: completo = true, con nombre y contraseña. En ajustes/ es un enlace.
// El trabajo lo hace ~/.local/bin/wifi-compartir.py; encender y apagar van con execDetached
// (sobreviven a una recarga de la barra) y aquí solo se lee "hotspot estado".
// Tu tarjeta solo da AP en el mismo canal que tu Wi-Fi y no en 5 GHz: si estás en 5 GHz,
// encender pasa tu red a 2,4 GHz (unos segundos sin conexión) y apagar la devuelve.
Column {
    id: pa

    property var s                   // fuente, ic, alfa
    property var tema
    property bool completo: false

    readonly property string script: Quickshell.env("HOME") + "/.local/bin/wifi-compartir.py"
    property var st: null            // salida de "hotspot estado"
    property bool lanzado: false     // pedimos encender/apagar y aún no llegó su resultado
    property real lanzadoEn: 0       // hora (s) del pedido: su resultado es el trabajo terminado después
    property bool confirmar: false
    property bool verQr: false
    property string mensaje: ""
    property bool mensajeError: false
    property bool verNueva: false
    property bool confirmarClave: false
    property bool qrListo: true       // se baja un instante para recargar el QR tras cambiar la clave
    property var dispositivos: []    // "hotspot dispositivos": solo se pide con esto a la vista

    readonly property bool trabajando: pa.lanzado || (pa.st !== null && pa.st.trabajando)
    readonly property bool activo: pa.st !== null && pa.st.activo
    readonly property bool en5: pa.st !== null && pa.st.estacion !== null && pa.st.estacion.freq > 2500
    readonly property bool sinRed: pa.st !== null && pa.st.estacion === null

    spacing: 8

    function refrescar() { if (!pEstado.running) pEstado.running = true }
    Component.onCompleted: refrescar()

    function encender() {
        pa.confirmar = false
        pa.lanzar("encender")
    }
    function apagar() {
        pa.confirmar = false
        pa.verQr = false
        pa.lanzar("apagar")
    }
    function lanzar(orden) {
        pa.mensaje = ""
        pa.lanzado = true
        pa.lanzadoEn = Date.now() / 1000 - 1
        Quickshell.execDetached([pa.script, "hotspot", orden])
        finLanzado.restart()
        pa.refrescar()
    }
    function pedirEncender() {
        // Avisar antes si se va a cortar el Wi-Fi o si no habrá internet que compartir
        if (pa.en5 || pa.sinRed) pa.confirmar = true
        else pa.encender()
    }
    function textoEstado() {
        if (pa.st === null) return "Leyendo…"
        if (!pa.st.ap0) return "Falta la regla del sistema (ap0)"
        if (!pa.st.macDistinta && !pa.activo) return "ap0 tiene la misma MAC que tu Wi-Fi"
        if (pa.st.huerfano) return "Se apagó solo: tu Wi-Fi sigue en 2,4 GHz"
        if (pa.trabajando) return pa.st.trabajo && !pa.st.trabajo.fin ? pa.st.trabajo.fase : "Un momento…"
        if (pa.activo) {
            var n = pa.dispositivos.length > 0 ? pa.dispositivos.length : pa.st.clientes
            return pa.st.ssid + " · " + (n === 1 ? "1 dispositivo" : n + " dispositivos")
        }
        if (!pa.st.perfil) return "Sin configurar"
        return "Apagado"
    }

    // Por si el trabajo no llega a arrancar: no quedarse "ocupado" para siempre
    Timer { id: finLanzado; interval: 150000; onTriggered: { pa.lanzado = false; pa.lanzadoEn = 0 } }
    Timer {
        interval: pa.trabajando ? 1000 : 5000
        running: pa.visible && (pa.trabajando || pa.activo)
        repeat: true
        onTriggered: pa.refrescar()
    }
    onVisibleChanged: if (visible) refrescar()

    // Dispositivos conectados: cada 3 s solo mientras esto se ve y el hotspot está encendido
    // (con el panel cerrado el componente ni existe: no gasta nada)
    function pedirDispositivos() { if (!pDisp.running) pDisp.running = true }
    onActivoChanged: { if (activo) pedirDispositivos(); else pa.dispositivos = [] }
    Timer {
        interval: 3000
        running: pa.visible && pa.activo
        repeat: true
        triggeredOnStart: true
        onTriggered: pa.pedirDispositivos()
    }
    Process {
        id: pDisp
        command: [pa.script, "hotspot", "dispositivos"]
        environment: ({ LC_ALL: "C.UTF-8" })
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(text)
                    if (d.ok && JSON.stringify(d.dispositivos) !== JSON.stringify(pa.dispositivos))
                        pa.dispositivos = d.dispositivos
                } catch (e) {}
            }
        }
    }
    function bytes(n) {
        var u = ["B", "KB", "MB", "GB", "TB"], i = 0
        while (n >= 1024 && i < u.length - 1) { n /= 1024; i++ }
        return (i === 0 ? String(n) : n.toFixed(n < 10 ? 1 : 0).replace(".", ",")) + " " + u[i]
    }
    function duracion(seg) {
        if (seg < 60) return "menos de 1 min"
        var m = Math.floor(seg / 60)
        if (m < 60) return m + " min"
        var h = Math.floor(m / 60)
        return h + " h " + String(m % 60).padStart(2, "0") + " min"
    }
    function senal(dbm) {
        if (dbm === null || dbm === undefined) return "señal ?"
        var t = dbm >= -55 ? "excelente" : dbm >= -67 ? "buena" : dbm >= -75 ? "regular" : "débil"
        return "señal " + t + " (" + dbm + " dBm)"
    }

    Process {
        id: pEstado
        command: [pa.script, "hotspot", "estado"]
        environment: ({ LC_ALL: "C.UTF-8" })
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(text)
                    if (!d.ok) return
                    pa.st = d
                    // Al terminar el trabajo que pedimos, su resultado (error o aviso) queda a la vista
                    var t = d.trabajo
                    if (pa.lanzado && t && t.fin && !d.trabajando && t.hora >= pa.lanzadoEn) {
                        pa.lanzado = false
                        pa.lanzadoEn = 0
                        finLanzado.stop()
                        pa.mensaje = t.error || t.orden === "nuevaClave" ? t.fase : ""
                        pa.mensajeError = t.error
                        if (t.orden === "nuevaClave") { pa.qrListo = false; Qt.callLater(() => pa.qrListo = true) }
                    }
                    if (!d.activo) pa.verQr = false
                } catch (e) {}
            }
        }
    }

    // Guardar nombre y contraseña (la contraseña va por stdin)
    Process {
        id: pGuardar
        property string datos: ""
        command: [pa.script, "hotspot", "guardar"]
        environment: ({ LC_ALL: "C.UTF-8" })
        stdinEnabled: true
        onStarted: { pGuardar.write(pGuardar.datos); pGuardar.datos = ""; pGuardar.stdinEnabled = false }
        onExited: pGuardar.stdinEnabled = true
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(text)
                    if (d.ok) {
                        pa.mensaje = d.aplicarAlEncender ? "Guardado: se usará al volver a encenderlo" : "Guardado"
                        pa.mensajeError = false
                        campoClave.text = ""
                    } else {
                        pa.mensaje = d.error
                        pa.mensajeError = true
                    }
                } catch (e) {
                    pa.mensaje = "No se pudo guardar"
                    pa.mensajeError = true
                }
                pa.refrescar()
            }
        }
    }

    // ===== Fila principal: icono, estado, interruptor =====
    Item {
        width: pa.width
        height: 44

        Text {
            id: icono
            x: 4
            anchors.verticalCenter: parent.verticalCenter
            text: pa.s.ic(0xF0003)           // access-point
            font.family: pa.s.fuente
            font.pixelSize: 20
            color: pa.activo ? pa.tema.primary : pa.s.alfa(pa.tema.surfaceText, 0.7)
        }
        Column {
            x: 36
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 36 - lado.width - 10
            Text {
                width: parent.width
                elide: Text.ElideRight
                text: "Punto de acceso"
                font.family: pa.s.fuente
                font.pixelSize: 13
                font.bold: pa.activo
                color: pa.tema.surfaceText
            }
            Text {
                width: parent.width
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: pa.textoEstado()
                font.family: pa.s.fuente
                font.pixelSize: 10
                color: pa.s.alfa(pa.tema.surfaceText, 0.6)
            }
        }
        Row {
            id: lado
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            BotonTexto {
                anchors.verticalCenter: parent.verticalCenter
                visible: pa.activo && !pa.trabajando
                tema: pa.tema
                fuente: pa.s.fuente
                texto: pa.verQr ? "Ocultar QR" : "QR"
                onClic: pa.verQr = !pa.verQr
            }
            BotonTexto {
                // En el panel, sin perfil: llevar a Ajustes a configurarlo
                anchors.verticalCenter: parent.verticalCenter
                visible: !pa.completo && pa.st !== null && pa.st.ap0 && !pa.st.perfil
                tema: pa.tema
                fuente: pa.s.fuente
                texto: "Configurar"
                onClic: Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/ajustes-abrir.sh", "red"])
            }
            Interruptor {
                anchors.verticalCenter: parent.verticalCenter
                visible: pa.st !== null && pa.st.ap0 && pa.st.perfil && (pa.st.macDistinta || pa.activo)
                tema: pa.tema
                activo: pa.activo
                ocupado: pa.trabajando
                onCambiado: v => {
                    if (pa.trabajando) return
                    if (v) pa.pedirEncender()
                    else pa.apagar()
                }
            }
        }
    }

    // Confirmación: se corta el Wi-Fi unos segundos / no hay internet que compartir
    Rectangle {
        visible: pa.confirmar
        width: pa.width
        height: colConf.implicitHeight + 20
        radius: 12
        color: pa.s.alfa(pa.tema.primary, 0.12)
        Column {
            id: colConf
            x: 12
            y: 10
            width: parent.width - 24
            spacing: 8
            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: pa.en5
                    ? "Tu tarjeta solo puede dar punto de acceso en 2,4 GHz y en el mismo canal que tu Wi-Fi. Tu red «" + pa.st.estacion.ssid + "» pasará a 2,4 GHz: unos segundos sin conexión e internet algo más lento mientras esté encendido. Al apagarlo vuelve a 5 GHz."
                    : "No estás conectado a ninguna red Wi-Fi: los dispositivos podrán conectarse, pero no tendrán internet."
                textFormat: Text.PlainText
                font.family: pa.s.fuente
                font.pixelSize: 11
                color: pa.tema.surfaceText
            }
            Row {
                spacing: 6
                BotonTexto { tema: pa.tema; fuente: pa.s.fuente; texto: "Cancelar"; onClic: pa.confirmar = false }
                BotonTexto { tema: pa.tema; fuente: pa.s.fuente; texto: "Encender"; lleno: true; onClic: pa.encender() }
            }
        }
    }

    Text {
        visible: pa.mensaje !== ""
        width: pa.width
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        text: (pa.mensajeError ? "✕  " : "✓  ") + pa.mensaje
        font.family: pa.s.fuente
        font.pixelSize: 11
        color: pa.mensajeError ? "#ff8a80" : pa.tema.surfaceText
    }
    Text {
        visible: pa.st !== null && !pa.st.ap0
        width: pa.width
        wrapMode: Text.Wrap
        text: "Hace falta la regla 90-punto-de-acceso.rules, que crea la interfaz ap0 al encender el equipo."
    }
    // Se apagó sin pasar por "apagar" (suspensión…): la red sigue fijada a 2,4 GHz
    Row {
        visible: pa.st !== null && pa.st.huerfano && !pa.trabajando
        width: pa.width
        spacing: 8
        Text {
            width: parent.width - btnVolver.width - 8
            anchors.verticalCenter: parent.verticalCenter
            wrapMode: Text.Wrap
            text: "El punto de acceso se apagó (por ejemplo, al suspender). Vuelve a tu red de antes: unos segundos sin conexión."
            font.family: pa.s.fuente
            font.pixelSize: 11
            color: pa.s.alfa(pa.tema.surfaceText, 0.8)
        }
        BotonTexto {
            id: btnVolver
            anchors.verticalCenter: parent.verticalCenter
            tema: pa.tema
            fuente: pa.s.fuente
            texto: "Volver a mi red"
            onClic: pa.apagar()
        }
    }
    Text {
        visible: pa.st !== null && pa.st.ap0 && !pa.st.macDistinta && !pa.activo
        width: pa.width
        wrapMode: Text.Wrap
        text: "La interfaz ap0 tiene la misma MAC que tu Wi-Fi y así no puede encenderse. Hace falta la versión nueva de la regla 90-punto-de-acceso.rules (la crea con otra MAC)."
        font.family: pa.s.fuente
        font.pixelSize: 11
        color: pa.s.alfa(pa.tema.surfaceText, 0.7)
    }

    // Dispositivos conectados
    Column {
        visible: pa.activo && pa.dispositivos.length > 0
        width: pa.width
        spacing: 4
        Repeater {
            model: pa.activo ? pa.dispositivos : []
            delegate: Rectangle {
                id: filaDisp
                required property var modelData
                width: pa.width
                height: colDisp.implicitHeight + 14
                radius: 12
                color: pa.s.alfa(pa.tema.primary, 0.07)
                Text {
                    x: 10
                    y: 9
                    text: pa.s.ic(0xF011C)        // celular
                    font.family: pa.s.fuente
                    font.pixelSize: 16
                    color: pa.tema.primary
                }
                Column {
                    id: colDisp
                    x: 34
                    y: 7
                    width: parent.width - 44
                    spacing: 1
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: filaDisp.modelData.nombre !== "" ? filaDisp.modelData.nombre : "Dispositivo desconocido"
                        font.family: pa.s.fuente
                        font.pixelSize: 12
                        color: pa.tema.surfaceText
                    }
                    Text {
                        width: parent.width
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        text: (filaDisp.modelData.ip !== "" ? filaDisp.modelData.ip : "sin IP aún") + " · "
                            + pa.senal(filaDisp.modelData.senal) + " · " + pa.duracion(filaDisp.modelData.conectado)
                        font.family: pa.s.fuente
                        font.pixelSize: 10
                        color: pa.s.alfa(pa.tema.surfaceText, 0.65)
                    }
                    Text {
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: "↓ " + pa.bytes(filaDisp.modelData.recibido) + "  ↑ " + pa.bytes(filaDisp.modelData.enviado)
                            + (filaDisp.modelData.macAleatoria ? " · MAC privada" : "")
                        font.family: pa.s.fuente
                        font.pixelSize: 10
                        color: pa.s.alfa(pa.tema.surfaceText, 0.65)
                    }
                }
            }
        }
    }

    // Cambiar contraseña y desconectar a todos (sin root: contraseña nueva + reinicio del hotspot)
    BotonTexto {
        visible: pa.st !== null && pa.st.perfil && !pa.confirmarClave && !pa.trabajando
                 && (pa.activo || pa.completo)
        tema: pa.tema
        fuente: pa.s.fuente
        anchoMax: pa.width
        texto: pa.activo ? "Cambiar contraseña y desconectar a todos" : "Inventar otra contraseña"
        onClic: pa.confirmarClave = true
    }
    Rectangle {
        visible: pa.confirmarClave && !pa.trabajando
        width: pa.width
        height: colClave.implicitHeight + 20
        radius: 12
        color: Qt.rgba(1, 0.33, 0.33, 0.12)
        Column {
            id: colClave
            x: 12
            y: 10
            width: parent.width - 24
            spacing: 8
            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: pa.activo
                    ? "Se inventará una contraseña nueva y el punto de acceso se reiniciará: se desconectarán todos los dispositivos"
                      + (pa.dispositivos.length > 0 ? " (" + pa.dispositivos.length + ")" : "")
                      + ". Solo podrá volver quien escanee el QR nuevo. Tu Wi-Fi no se corta."
                    : "Se inventará una contraseña nueva para el punto de acceso."
                font.family: pa.s.fuente
                font.pixelSize: 11
                color: pa.tema.surfaceText
            }
            Row {
                spacing: 6
                BotonTexto { tema: pa.tema; fuente: pa.s.fuente; texto: "Cancelar"; onClic: pa.confirmarClave = false }
                BotonTexto {
                    tema: pa.tema
                    fuente: pa.s.fuente
                    texto: pa.activo ? "Cambiar y desconectar" : "Cambiar"
                    peligro: pa.activo
                    lleno: !pa.activo
                    onClic: { pa.confirmarClave = false; pa.lanzar("nueva-clave") }
                }
            }
        }
    }

    // QR y contraseña del punto de acceso (el mismo componente que las redes guardadas)
    Loader {
        width: pa.width
        active: pa.activo && (pa.verQr || pa.completo) && pa.st.uuid !== "" && pa.qrListo
        visible: active
        sourceComponent: VerClave {
            s: pa.s
            tema: pa.tema
            uuid: pa.st.uuid
            conQr: true
        }
    }

    // ===== Solo en Ajustes: nombre y contraseña =====
    Column {
        visible: pa.completo && pa.st !== null && pa.st.ap0
        width: pa.width
        spacing: 6

        Text {
            width: parent.width
            wrapMode: Text.Wrap
            text: pa.st && pa.st.perfil ? "Cambiar nombre o contraseña" : "Ponle un nombre. Si dejas la contraseña vacía, se inventa una de 12 caracteres."
            font.family: pa.s.fuente
            font.pixelSize: 11
            color: pa.s.alfa(pa.tema.surfaceText, 0.7)
        }
        Rectangle {
            width: parent.width
            height: 34
            radius: 12
            color: pa.s.alfa(pa.tema.surface, 0.9)
            border.color: campoNombre.activeFocus ? pa.tema.primary : pa.s.alfa(pa.tema.primary, 0.4)
            border.width: 1.5
            TextInput {
                id: campoNombre
                x: 12
                width: parent.width - 24
                anchors.verticalCenter: parent.verticalCenter
                clip: true
                maximumLength: 32
                text: pa.st && pa.st.ssid ? pa.st.ssid : ""
                font.family: pa.s.fuente
                font.pixelSize: 13
                color: pa.tema.surfaceText
                selectionColor: pa.tema.primary
                selectByMouse: true
                onAccepted: btnGuardar.guardar()
                Text {
                    visible: campoNombre.text === ""
                    text: "Nombre de la red"
                    font: campoNombre.font
                    color: pa.s.alfa(pa.tema.surfaceText, 0.4)
                }
            }
        }
        Row {
            width: parent.width
            spacing: 6
            Rectangle {
                width: parent.width - btnGuardar.width - 6
                height: 34
                radius: 12
                color: pa.s.alfa(pa.tema.surface, 0.9)
                border.color: campoClave.activeFocus ? pa.tema.primary : pa.s.alfa(pa.tema.primary, 0.4)
                border.width: 1.5
                TextInput {
                    id: campoClave
                    x: 12
                    width: parent.width - 48
                    anchors.verticalCenter: parent.verticalCenter
                    clip: true
                    maximumLength: 63
                    echoMode: pa.verNueva ? TextInput.Normal : TextInput.Password
                    passwordCharacter: "•"
                    inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                    font.family: pa.s.fuente
                    font.pixelSize: 13
                    color: pa.tema.surfaceText
                    selectionColor: pa.tema.primary
                    onAccepted: btnGuardar.guardar()
                    Text {
                        visible: campoClave.text === ""
                        text: pa.st && pa.st.perfil ? "Contraseña nueva (vacía = sin cambios)" : "Contraseña (8 a 63)"
                        font: campoClave.font
                        color: pa.s.alfa(pa.tema.surfaceText, 0.4)
                    }
                }
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    text: pa.s.ic(pa.verNueva ? 0xF0209 : 0xF0208)
                    font.family: pa.s.fuente
                    font.pixelSize: 16
                    color: pa.tema.primary
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -6
                        cursorShape: Qt.PointingHandCursor
                        onClicked: pa.verNueva = !pa.verNueva
                    }
                }
            }
            BotonTexto {
                id: btnGuardar
                anchors.verticalCenter: parent.verticalCenter
                tema: pa.tema
                fuente: pa.s.fuente
                texto: "Guardar"
                lleno: true
                function guardar() {
                    if (pGuardar.running) return
                    pGuardar.datos = JSON.stringify({ nombre: campoNombre.text, clave: campoClave.text })
                    campoClave.text = ""
                    pGuardar.running = true
                }
                onClic: guardar()
            }
        }
    }
}
