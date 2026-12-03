import QtQuick
import Quickshell
import Quickshell.Io

// Terminal (Alacritty): tipo de letra y vista previa. El resto (tamaño, opacidad, margen, cursor, historial, prompt,
// fastfetch) lo pinta el catálogo debajo. Cada cambio pasa por root.cambiar → efectosFuera → ajustes-terminal.py,
// que escribe ~/.config/alacritty/ajustes.toml (Alacritty lo recarga solo) y ~/.config/bash/ajustes.sh.
Column {
    id: c

    property var raiz
    spacing: 8

    readonly property var tema: c.raiz.tema
    function v(id) { return c.raiz.valor(id) }

    // Fuentes de ancho fijo instaladas (fc-list), las Nerd Font primero
    property var fuentes: []
    Process {
        running: true
        command: [c.raiz.bin + "ajustes-terminal.py", "fuentes"]
        stdout: StdioCollector { onStreamFinished: { try { c.fuentes = JSON.parse(text) } catch (e) {} } }
    }
    readonly property var listaFuentes: {
        var l = c.fuentes.slice()
        // La elegida siempre aparece, aunque ya no esté instalada
        if (!l.some(f => f.v === c.v("terminal.fuente"))) l.unshift({ v: c.v("terminal.fuente"), nerd: false, falta: true })
        return l
    }
    readonly property var elegida: c.listaFuentes.find(f => f.v === c.v("terminal.fuente")) || null

    // ===== Vista previa =====
    Etiqueta { s: c.raiz; tema: c.tema; texto: "Vista previa" }
    Rectangle {
        id: marco
        width: parent.width
        height: Math.max(150, ventana.height + 28)
        radius: 14
        clip: true
        // Detrás, unas franjas de color para que se note la transparencia
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: c.raiz.alfa(c.tema.primary, 0.85) }
            GradientStop { position: 0.5; color: c.raiz.alfa(c.tema.surfaceText, 0.35) }
            GradientStop { position: 1; color: c.raiz.alfa(c.tema.primary, 0.55) }
        }

        Rectangle {
            id: ventana
            anchors.centerIn: parent
            width: parent.width - 48
            height: lineas.implicitHeight + 2 * margen
            radius: 12
            readonly property real margen: Math.max(4, c.v("terminal.margen"))
            color: c.raiz.alfa(c.tema.surface, c.v("terminal.opacidad") / 100)
            border.width: 1
            border.color: c.raiz.alfa(c.tema.primary, 0.35)

            Column {
                id: lineas
                x: ventana.margen
                y: ventana.margen
                width: parent.width - 2 * ventana.margen
                spacing: 2
                readonly property real px: c.v("terminal.tamano") * 4 / 3   // pt → px (96 ppp)

                // Línea 1: prompt (píldoras de starship o el de bash) + orden
                Row {
                    spacing: 0
                    Repeater {
                        model: c.v("terminal.prompt")
                            ? [{ t: " " + c.raiz.ic(0xF08C7) + " ", fondo: true }, { t: " ~/Documentos ", fondo: false },
                               { t: " " + c.raiz.ic(0xE725) + " main ", fondo: true }, { t: " ❯ ", sin: true }]
                            : [{ t: "[tú@equipo ~]$ ", sin: true }]
                        delegate: Rectangle {
                            required property var modelData
                            width: tx.implicitWidth
                            height: tx.implicitHeight
                            radius: height / 2
                            color: modelData.sin ? "transparent" : modelData.fondo ? c.tema.primary : c.raiz.alfa(c.tema.primary, 0.3)
                            Text {
                                id: tx
                                text: modelData.t
                                font.family: c.v("terminal.fuente")
                                font.pixelSize: lineas.px
                                color: modelData.fondo ? c.tema.primaryText : modelData.sin && c.v("terminal.prompt") ? c.tema.primary : c.tema.surfaceText
                            }
                        }
                    }
                    Text {
                        text: "ls"
                        font.family: c.v("terminal.fuente")
                        font.pixelSize: lineas.px
                        color: c.tema.surfaceText
                    }
                }
                Text {
                    width: parent.width
                    elide: Text.ElideRight
                    text: "Descargas  Documentos  Imágenes  Música  notas.txt"
                    font.family: c.v("terminal.fuente")
                    font.pixelSize: lineas.px
                    color: c.tema.surfaceText
                }
                // Línea 3: prompt vacío con el cursor
                Row {
                    Text {
                        id: prompt2
                        text: c.v("terminal.prompt") ? "❯ " : "[tú@equipo ~]$ "
                        font.family: c.v("terminal.fuente")
                        font.pixelSize: lineas.px
                        color: c.v("terminal.prompt") ? c.tema.primary : c.tema.surfaceText
                    }
                    Item {
                        width: medida.width
                        height: prompt2.height
                        Text { id: medida; text: "M"; visible: false; font: prompt2.font }
                        Rectangle {
                            id: cursor
                            readonly property string forma: c.v("terminal.cursor")
                            width: forma === "Beam" ? Math.max(2, lineas.px / 8) : parent.width
                            height: forma === "Underline" ? Math.max(2, lineas.px / 8) : parent.height
                            y: forma === "Underline" ? parent.height - height : 0
                            color: c.tema.primary
                            SequentialAnimation on opacity {
                                running: c.v("terminal.parpadeo") === true
                                loops: Animation.Infinite
                                onRunningChanged: if (!running) cursor.opacity = 1
                                NumberAnimation { to: 1; duration: 0 }
                                PauseAnimation { duration: 530 }
                                NumberAnimation { to: 0; duration: 0 }
                                PauseAnimation { duration: 530 }
                            }
                        }
                    }
                }
            }
        }
    }

    // ===== Tipo de letra =====
    Etiqueta { s: c.raiz; tema: c.tema; texto: "Tipo de letra" }
    Ancla {
        raiz: c.raiz
        opId: "terminal.fuente"
        Flow {
            width: parent.width
            spacing: 6
            Repeater {
                model: c.listaFuentes
                delegate: Rectangle {
                    id: chip
                    required property var modelData
                    readonly property bool sel: c.v("terminal.fuente") === modelData.v
                    width: nombre.implicitWidth + 24
                    height: 30
                    radius: 15
                    color: chip.sel ? c.tema.primary : c.raiz.alfa(c.tema.primary, ma.containsMouse ? 0.2 : 0.1)
                    Behavior on color { ColorAnimation { duration: 150 } }
                    Text {
                        id: nombre
                        anchors.centerIn: parent
                        // Cada nombre con su propia letra, para compararlas sin aplicarlas
                        text: chip.modelData.v.replace(" Nerd Font", "") + (chip.modelData.falta ? " (no instalada)" : "")
                        font.family: chip.modelData.v
                        font.pixelSize: 12
                        font.bold: chip.sel
                        color: chip.sel ? c.tema.primaryText : c.tema.surfaceText
                    }
                    MouseArea {
                        id: ma
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (!chip.sel) c.raiz.cambiar("terminal.fuente", chip.modelData.v)
                    }
                }
            }
        }
        Text {
            width: parent.width
            wrapMode: Text.Wrap
            text: c.elegida && c.elegida.falta ? "Esa letra no está instalada: la terminal usa otra parecida."
                : c.elegida && !c.elegida.nerd ? "Sin iconos propios: los del prompt los toma prestados de JetBrainsMono Nerd Font."
                : "Nerd Font: trae los iconos del prompt y de fastfetch."
            font.family: c.raiz.fuente
            font.pixelSize: 10
            color: c.raiz.alfa(c.tema.surfaceText, 0.62)
        }
    }

    Ancla {
        raiz: c.raiz
        opId: "terminal.abrir"
        FilaSimple {
            raiz: c.raiz
            t: "Probar en una terminal"
            a: "Las que ya están abiertas también cambian. El prompt y el resumen del equipo solo cambian en las nuevas."
            BotonTexto {
                tema: c.tema
                fuente: c.raiz.fuente
                texto: "Abrir terminal"
                // Igual que Super+T: ESCRITORIO_TERMINAL=1 permite fastfetch si es la primera de la sesión
                onClic: c.raiz.ejecutar(["env", "ESCRITORIO_TERMINAL=1", "alacritty"])
            }
        }
    }
}
