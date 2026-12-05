import QtQuick
import Quickshell
import Quickshell.Io

// Contraseña y QR de una red Wi-Fi guardada (panel Wi-Fi y Ajustes → Red; en ajustes/ es un enlace).
// La pide a ~/.local/bin/wifi-compartir.py solo al crearse (al desplegar la fila) y la borra
// de memoria al destruirse. Oculta por defecto: "••••••••" siempre con 10 puntos (no delata el largo).
// El QR (formato WIFI:T:WPA;S:…;P:…;;) llega como PNG en base64: no se escribe en disco.
Column {
    id: v

    property var s                  // fuente, ic, alfa
    property var tema
    property string uuid: ""
    property bool conQr: false      // false = contraseña; true = además el QR

    property var datos: null        // {ssid, tipo, clave, oculta, qr, nota}
    property string error: ""
    property bool ver: false
    property string copiado: ""     // "" | "ok" | texto de error

    readonly property string script: Quickshell.env("HOME") + "/.local/bin/wifi-compartir.py"
    readonly property bool tieneClave: v.datos !== null && v.datos.clave !== ""

    spacing: 8

    function cargar() {
        v.limpiar()
        if (v.uuid === "") return
        pClave.command = [v.script, "clave", v.uuid]
        pClave.running = true
    }
    function limpiar() {
        v.datos = null
        v.ver = false
        v.error = ""
        v.copiado = ""
    }
    onUuidChanged: cargar()
    Component.onCompleted: cargar()
    Component.onDestruction: limpiar()

    Process {
        id: pClave
        environment: ({ LC_ALL: "C.UTF-8" })
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(text)
                    if (d.ok) v.datos = d
                    else v.error = d.error || "No se pudo leer la contraseña"
                } catch (e) {
                    v.error = "No se pudo leer la contraseña"
                }
            }
        }
    }
    Process {
        id: pCopiar
        environment: ({ LC_ALL: "C.UTF-8" })
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(text)
                    v.copiado = d.ok ? "ok" : (d.error || "No se pudo copiar")
                } catch (e) {
                    v.copiado = "No se pudo copiar"
                }
                finCopiado.restart()
            }
        }
    }
    Timer { id: finCopiado; interval: 2500; onTriggered: v.copiado = "" }

    Text {
        visible: pClave.running && v.datos === null
        text: "Leyendo…"
        font.family: v.s.fuente
        font.pixelSize: 11
        color: v.s.alfa(v.tema.surfaceText, 0.6)
    }
    Text {
        visible: v.error !== "" || (v.datos !== null && (v.datos.nota || "") !== "")
        width: v.width
        wrapMode: Text.Wrap
        text: v.error !== "" ? v.error : (v.datos ? v.datos.nota || "" : "")
        font.family: v.s.fuente
        font.pixelSize: 11
        color: v.error !== "" ? "#ff8a80" : v.s.alfa(v.tema.surfaceText, 0.7)
    }
    Text {
        visible: v.datos !== null && v.datos.tipo === "abierta"
        text: "Red abierta: no tiene contraseña"
        font.family: v.s.fuente
        font.pixelSize: 11
        color: v.s.alfa(v.tema.surfaceText, 0.7)
    }

    // Contraseña: puntos / texto + ojito + Copiar
    Row {
        visible: v.tieneClave
        width: v.width
        spacing: 6

        Rectangle {
            width: parent.width - btnCopiar.width - 6
            height: 34
            radius: 12
            color: v.s.alfa(v.tema.surface, 0.9)
            border.color: v.s.alfa(v.tema.primary, 0.4)
            border.width: 1.5

            // Text y no TextInput: un campo con foco haría creer a la barra que se está escribiendo
            Text {
                x: 12
                width: parent.width - 48
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: v.ver && v.datos ? v.datos.clave : "••••••••••"
                font.family: v.s.fuente
                font.pixelSize: 13
                color: v.tema.surfaceText
            }
            Text {
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                text: v.s.ic(v.ver ? 0xF0209 : 0xF0208)
                font.family: v.s.fuente
                font.pixelSize: 16
                color: v.tema.primary
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -6
                    cursorShape: Qt.PointingHandCursor
                    onClicked: v.ver = !v.ver
                }
            }
        }
        BotonTexto {
            id: btnCopiar
            anchors.verticalCenter: parent.verticalCenter
            tema: v.tema
            fuente: v.s.fuente
            texto: v.copiado === "ok" ? "✓ Copiada" : "Copiar"
            onClic: {
                if (pCopiar.running) return
                pCopiar.command = [v.script, "copiar", v.uuid]
                pCopiar.running = true
            }
        }
    }
    Text {
        visible: v.copiado !== "" && v.copiado !== "ok"
        width: v.width
        wrapMode: Text.Wrap
        text: v.copiado
        font.family: v.s.fuente
        font.pixelSize: 11
        color: "#ff8a80"
    }

    // QR (fondo blanco y margen: la cámara lo lee mejor)
    Item {
        visible: v.conQr && v.datos !== null && v.datos.qr !== ""
        width: v.width
        height: visible ? tarjetaQr.height : 0

        Rectangle {
            id: tarjetaQr
            anchors.horizontalCenter: parent.horizontalCenter
            width: 212
            height: colQr.implicitHeight + 20
            radius: 16
            color: "white"

            Column {
                id: colQr
                anchors.horizontalCenter: parent.horizontalCenter
                y: 10
                spacing: 4
                Image {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 192
                    height: 192
                    smooth: false            // módulos nítidos
                    fillMode: Image.PreserveAspectFit
                    source: v.conQr && v.datos && v.datos.qr ? "data:image/png;base64," + v.datos.qr : ""
                }
                Text {
                    width: 192
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: v.datos ? v.datos.ssid : ""
                    textFormat: Text.PlainText
                    font.family: v.s.fuente
                    font.pixelSize: 12
                    font.bold: true
                    color: "#202020"
                }
                Text {
                    width: 192
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: "Escanéalo con la cámara del celular"
                    font.family: v.s.fuente
                    font.pixelSize: 10
                    color: "#606060"
                }
            }
        }
    }
}
