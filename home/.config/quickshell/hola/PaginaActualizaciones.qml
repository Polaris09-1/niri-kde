import QtQuick
import Quickshell
import Quickshell.Io

// Página Actualizaciones del panel de estado. Estado en Actualizaciones.qml; el trabajo, en actualizaciones.py.
// Actualizar todo: pide confirmación, luego la contraseña (diálogo de permisos); corre aparte y sigue aunque se
// cierre el panel o se recargue la barra. Con batería baja y sin cargador no deja empezar.
Item {
    id: p

    property var s
    property var tema
    property var act               // Actualizaciones.qml
    property bool activa: false
    signal atras()

    implicitHeight: col.implicitHeight

    property bool confirmar: false             // segundo paso de "Actualizar todo"
    property bool confirmarFw: false
    property bool verRegistro: false
    property int resultadoVisto: 0             // inicio del trabajo cuyo resultado ya se cerró
    onActivaChanged: {
        if (!activa) { p.confirmar = false; p.confirmarFw = false; p.verRegistro = false; return }
        p.act.leer()
        // Al abrir la página, si la última revisión tiene más de 15 min, se vuelve a buscar
        if (!p.act.revision.fecha || Date.now() / 1000 - p.act.revision.fecha > 900) p.act.buscar()
    }

    readonly property var rev: p.act.revision
    readonly property var trab: p.act.trabajo
    readonly property bool bateriaBaja: p.s.bateria < 30 && !p.s.cargando
    readonly property bool hayResultado: ["terminado", "fallo", "cancelado"].indexOf(p.trab.estado) >= 0
                                         && p.trab.inicio !== p.resultadoVisto
    readonly property var desc: p.trab.descarga || ({})
    readonly property bool descargando: p.trab.fase === "Descargando paquetes" && (p.desc.total || 0) > 0
    function mb(b) { return ((b || 0) / 1048576).toFixed(1).replace(".", ",") }
    function velocidad(b) {
        return b >= 1048576 ? (b / 1048576).toFixed(1).replace(".", ",") + " MB/s" : Math.round(b / 1024) + " KB/s"
    }
    function lista(l) {
        if (!l || l.length === 0) return ""
        if (l.length === 1) return l[0]
        return l.slice(0, -1).join(", ") + " y " + l[l.length - 1]
    }

    // Registro (las últimas líneas, en inglés: es la salida de pacman)
    property string textoRegistro: ""
    Process {
        id: pRegistro
        command: ["tail", "-n", "40", p.trab.registro || "/dev/null"]
        stdout: StdioCollector { onStreamFinished: p.textoRegistro = text }
    }
    Timer {
        interval: 1000
        repeat: true
        running: p.activa && p.verRegistro
        triggeredOnStart: true
        onTriggered: if (p.trab.registro && !pRegistro.running) pRegistro.running = true
    }

    // Tarjeta redondeada como las del panel
    component Tarjeta: Rectangle {
        default property alias dentro: cuerpo.data
        property color fondo: p.s.alfa(p.tema.primary, 0.1)
        width: col.width
        height: cuerpo.implicitHeight + 24
        radius: 14
        color: fondo
        Column {
            id: cuerpo
            x: 14
            y: 12
            width: parent.width - 28
            spacing: 8
        }
    }
    component Texto: Text {
        width: parent ? parent.width : 300
        wrapMode: Text.Wrap
        font.family: p.s.fuente
        font.pixelSize: 12
        color: p.tema.surfaceText
    }
    component Detalle: Texto {
        font.pixelSize: 10
        color: p.s.alfa(p.tema.surfaceText, 0.65)
    }

    Column {
        id: col
        width: parent.width
        spacing: 10

        Encabezado {
            tema: p.tema
            fuente: p.s.fuente
            titulo: "Actualizaciones"
            onAtras: p.atras()
            Boton {
                id: btnBuscar
                tema: p.tema
                icono: p.s.ic(0xF0450)
                opacity: p.act.trabajando ? 0.4 : 1
                onClic: p.act.buscar()
                RotationAnimation on rotation {
                    running: p.act.buscando
                    from: 0; to: 360; duration: 900
                    loops: Animation.Infinite
                    onRunningChanged: if (!running) btnBuscar.rotation = 0
                }
            }
        }

        // ===== Hay que reiniciar =====
        Tarjeta {
            visible: p.act.hayQueReiniciar && !p.act.trabajando
            fondo: p.s.alfa(p.tema.primary, 0.22)
            Row {
                width: parent.width
                spacing: 10
                Text {
                    id: icReinicio
                    anchors.verticalCenter: parent.verticalCenter
                    text: p.s.ic(0xF0709)
                    font.family: p.s.fuente
                    font.pixelSize: 24
                    color: p.tema.primary
                }
                Column {
                    width: parent.width - icReinicio.width - 10
                    spacing: 2
                    Texto { text: "Reinicia para terminar"; font.bold: true; font.pixelSize: 13 }
                    Detalle {
                        text: "Se actualizó " + p.lista(p.act.reiniciar) + ". Hasta que reinicies sigues usando la versión anterior."
                            + (p.act.reinicioSimulado ? " (Esto viene de una prueba simulada.)" : "")
                    }
                }
            }
            BotonTexto {
                tema: p.tema
                fuente: p.s.fuente
                lleno: true
                texto: "Reiniciar…"
                onClic: p.s.pagina = "energia"      // allí está el reinicio con su cuenta atrás de 5 s
            }
        }

        // ===== Actualizando =====
        Tarjeta {
            visible: p.act.trabajando
            Texto {
                text: (p.trab.tipo === "firmware" ? "Firmware · " : "") + (p.trab.fase || "Empezando") + (p.trab.simulado ? " (prueba)" : "")
                font.bold: true
                font.pixelSize: 13
            }
            Rectangle {
                width: parent.width
                height: 8
                radius: 4
                color: p.s.alfa(p.tema.surfaceText, 0.12)
                Rectangle {
                    width: Math.max(8, parent.width * (p.trab.progreso || 0) / 100)
                    height: parent.height
                    radius: 4
                    color: p.tema.primary
                    Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                }
            }
            // Descarga: lo lee actualizaciones.py de la barra «Total» de pacman (corre en una pseudoterminal)
            Texto {
                visible: p.descargando
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
                text: p.descargando ? p.mb(p.desc.bajado) + " de " + p.mb(p.desc.total) + " MB  ·  "
                    + Math.min(100, Math.floor(100 * p.desc.bajado / Math.max(1, p.desc.total))) + " %" : ""
            }
            Detalle {
                visible: p.descargando && text !== ""
                text: {
                    if (!p.descargando) return ""
                    var t = []
                    if (p.desc.velocidad > 0) t.push(p.velocidad(p.desc.velocidad))
                    if (p.desc.restante && p.desc.restante !== "00:00") t.push("faltan " + p.desc.restante.replace(/^0(\d):/, "$1:"))
                    if (p.desc.deArchivos > 1) t.push(p.desc.archivos + " de " + p.desc.deArchivos + " paquetes")
                    return t.join("  ·  ")
                }
            }
            Texto {
                visible: !p.descargando && text !== ""
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
                text: p.trab.paquete ? p.trab.paquete + (p.trab.total && p.trab.hecho && p.trab.paquete.indexOf("Paso") !== 0
                    ? "  ·  " + p.trab.hecho + " de " + p.trab.total : "") : ""
            }
            Detalle {
                text: p.trab.estado === "clave" ? "Escribe tu contraseña en el diálogo para empezar."
                    : "Puedes cerrar el panel: sigue aunque se recargue la barra. No apagues el equipo hasta que termine."
            }
        }

        // ===== Resultado de la última =====
        Tarjeta {
            visible: p.hayResultado && !p.act.trabajando
            fondo: p.trab.estado === "fallo" ? Qt.rgba(1, 0.35, 0.35, 0.18) : p.s.alfa(p.tema.primary, 0.1)
            Item {
                width: parent.width
                height: Math.max(txtResultado.implicitHeight, 26)
                Texto {
                    id: txtResultado
                    width: parent.width - 34
                    text: (p.trab.estado === "terminado" ? "✓  " : p.trab.estado === "fallo" ? "✕  " : "")
                        + (p.trab.mensaje || "") + (p.trab.simulado ? " (prueba)" : "")
                }
                Boton {
                    anchors.right: parent.right
                    anchors.top: parent.top
                    tema: p.tema
                    icono: p.s.ic(0xF0156)
                    onClic: p.resultadoVisto = p.trab.inicio
                }
            }
        }

        // ===== Resumen =====
        Column {
            visible: !p.act.trabajando
            width: parent.width
            spacing: 10

            Texto {
                visible: !!p.rev.error
                text: p.rev.error || ""
                color: "#ff6b6b"
            }
            Row {
                width: parent.width
                spacing: 10
                Text {
                    id: icGrande
                    anchors.verticalCenter: parent.verticalCenter
                    text: p.s.ic(p.act.cuenta > 0 ? 0xF06B0 : 0xF05E0)
                    font.family: p.s.fuente
                    font.pixelSize: 30
                    color: p.tema.primary
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - icGrande.width - 10
                    Texto {
                        text: p.act.cuenta === 0 ? "Todo al día"
                            : p.act.cuenta === 1 ? "1 actualización" : p.act.cuenta + " actualizaciones"
                        font.pixelSize: 18
                        font.bold: true
                    }
                    Detalle {
                        text: (p.act.buscando ? "Buscando…" : "Revisado " + p.act.hace(p.rev.fecha))
                            + (p.rev.ultima ? " · última actualización: " + p.rev.ultima : "")
                    }
                }
            }

            Texto {
                visible: (p.rev.reiniciaran || []).length > 0
                text: p.s.ic(0xF0709) + "  Pedirán reiniciar: " + p.lista(p.rev.reiniciaran || [])
                font.pixelSize: 11
                color: p.tema.primary
            }

            // Noticias de Arch desde la última actualización: a veces hay que hacer algo a mano
            Tarjeta {
                visible: (p.rev.noticias || []).length > 0
                fondo: Qt.rgba(1, 0.75, 0.2, 0.16)
                Texto { text: "Léelo antes de actualizar (noticias de Arch)"; font.bold: true }
                Repeater {
                    model: p.rev.noticias || []
                    delegate: Texto {
                        required property var modelData
                        text: "• " + modelData.titulo + "  (" + modelData.fecha + ")"
                        font.pixelSize: 11
                        font.underline: maNoticia.containsMouse
                        MouseArea {
                            id: maNoticia
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Quickshell.execDetached(["xdg-open", modelData.enlace])
                        }
                    }
                }
            }

            // Lista de paquetes
            Rectangle {
                visible: p.act.cuenta > 0
                width: parent.width
                height: Math.min(200, filas.implicitHeight + 12)
                radius: 12
                color: p.s.alfa(p.tema.surfaceText, 0.05)
                clip: true
                Flickable {
                    anchors.fill: parent
                    anchors.margins: 6
                    contentHeight: filas.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    Column {
                        id: filas
                        width: parent.width
                        Repeater {
                            model: p.rev.pacman || []
                            delegate: Item {
                                required property var modelData
                                width: filas.width
                                height: 20
                                Text {
                                    id: nombre
                                    width: Math.min(implicitWidth, parent.width * 0.55)
                                    anchors.verticalCenter: parent.verticalCenter
                                    elide: Text.ElideRight
                                    text: modelData.n
                                    font.family: p.s.fuente
                                    font.pixelSize: 11
                                    font.bold: (p.rev.reiniciaran || []).indexOf(modelData.n) >= 0
                                    color: p.tema.surfaceText
                                }
                                Text {
                                    anchors.left: nombre.right
                                    anchors.leftMargin: 8
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    horizontalAlignment: Text.AlignRight
                                    elide: Text.ElideLeft
                                    text: modelData.de + " → " + modelData.a
                                    font.family: p.s.fuente
                                    font.pixelSize: 10
                                    color: p.s.alfa(p.tema.surfaceText, 0.55)
                                }
                            }
                        }
                    }
                }
            }

            // AUR: solo se cuenta; se actualiza aparte con el propio helper
            Detalle {
                visible: !!(p.rev.aur && (p.rev.aur.helper || p.rev.aur.fuera > 0))
                text: !p.rev.aur ? "" : p.rev.aur.helper
                    ? "AUR (" + p.rev.aur.helper + "): " + (p.act.cuentaAur === 0 ? "al día" : p.act.cuentaAur + " por actualizar")
                      + ". Se actualizan aparte con " + p.rev.aur.helper + "."
                    : p.rev.aur.fuera + " paquetes vienen de fuera de los repositorios: instala yay o paru para revisarlos."
            }

            // ===== Actualizar todo =====
            Column {
                visible: p.act.cuenta > 0
                width: parent.width
                spacing: 8
                Detalle {
                    visible: p.bateriaBaja
                    text: "Conecta el cargador para actualizar: queda " + p.s.bateria + " %. Si se apaga a medias el sistema puede quedar roto."
                    color: "#ff6b6b"
                }
                Detalle {
                    visible: p.confirmar
                    text: "Se pedirá tu contraseña. Mientras dura, el equipo no se suspenderá ni se apagará. Cuando termine, la barra te avisará."
                }
                Row {
                    spacing: 8
                    BotonTexto {
                        tema: p.tema
                        fuente: p.s.fuente
                        lleno: true
                        opacity: p.bateriaBaja ? 0.4 : 1
                        texto: p.confirmar ? "Sí, actualizar" : "Actualizar todo (" + p.act.cuenta + ")"
                        onClic: {
                            if (p.bateriaBaja) return
                            if (!p.confirmar) { p.confirmar = true; return }
                            p.confirmar = false
                            p.act.iniciar("sistema")
                        }
                    }
                    BotonTexto {
                        visible: p.confirmar
                        tema: p.tema
                        fuente: p.s.fuente
                        texto: "Cancelar"
                        onClic: p.confirmar = false
                    }
                }
            }

            // ===== Firmware =====
            Detalle {
                visible: p.act.cuentaFirmware === 0
                text: p.s.ic(0xF0697) + "  Firmware al día (fwupd)."
            }
            Tarjeta {
                visible: p.act.cuentaFirmware > 0
                Texto { text: "Firmware: " + p.act.cuentaFirmware + (p.act.cuentaFirmware === 1 ? " actualización" : " actualizaciones"); font.bold: true }
                Repeater {
                    model: p.rev.firmware || []
                    delegate: Detalle {
                        required property var modelData
                        text: "• " + modelData.n + "  " + modelData.de + " → " + modelData.a
                    }
                }
                Detalle {
                    visible: p.confirmarFw
                    text: "Con el cargador conectado. Algunos firmwares se instalan al reiniciar: no apagues el equipo durante ese reinicio."
                }
                Row {
                    spacing: 8
                    BotonTexto {
                        tema: p.tema
                        fuente: p.s.fuente
                        opacity: p.bateriaBaja ? 0.4 : 1
                        texto: p.confirmarFw ? "Sí, actualizar el firmware" : "Actualizar firmware"
                        onClic: {
                            if (p.bateriaBaja) return
                            if (!p.confirmarFw) { p.confirmarFw = true; return }
                            p.confirmarFw = false
                            p.act.iniciar("firmware")
                        }
                    }
                    BotonTexto {
                        visible: p.confirmarFw
                        tema: p.tema
                        fuente: p.s.fuente
                        texto: "Cancelar"
                        onClic: p.confirmarFw = false
                    }
                }
            }
        }

        // ===== Registro =====
        Row {
            visible: !!p.trab.registro
            spacing: 8
            BotonTexto {
                tema: p.tema
                fuente: p.s.fuente
                texto: p.verRegistro ? "Ocultar registro" : "Ver registro"
                onClic: p.verRegistro = !p.verRegistro
            }
            BotonTexto {
                tema: p.tema
                fuente: p.s.fuente
                texto: "Carpeta"
                onClic: Quickshell.execDetached(["dolphin", "--select", p.trab.registro])
            }
        }
        Rectangle {
            visible: p.verRegistro && !!p.trab.registro
            width: parent.width
            height: 180
            radius: 12
            color: Qt.rgba(0, 0, 0, 0.35)
            clip: true
            Flickable {
                id: flRegistro
                anchors.fill: parent
                anchors.margins: 8
                contentHeight: txtRegistro.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                // Siempre al final, como una terminal
                onContentHeightChanged: contentY = Math.max(0, contentHeight - height)
                Text {
                    id: txtRegistro
                    width: parent.width
                    wrapMode: Text.WrapAnywhere
                    text: p.textoRegistro
                    textFormat: Text.PlainText
                    font.family: p.s.fuente
                    font.pixelSize: 9
                    color: p.s.alfa(p.tema.surfaceText, 0.8)
                }
            }
        }
    }
}
