import QtQuick
import Quickshell

// Dock y escritorio: accesos (Personalizar escritorio, Cambiar fondo) y apps fijadas del dock (ordenar, quitar,
// añadir accesos a páginas del panel). Tamaño y ola del dock y opciones del escritorio los pinta el catálogo debajo.
// Las fijadas viven en dock/fijadas.json (root.fijadas / root.ponerFijadas); el dock lo vigila y se actualiza solo.
Column {
    id: c

    property var raiz
    spacing: 8

    readonly property var tema: c.raiz.tema
    // Los mismos accesos especiales que conoce el dock (dock/shell.qml, "especiales")
    readonly property var especiales: [
        { v: "@sistema", t: "Sistema", icono: "utilities-system-monitor" },
        { v: "@audio", t: "Audio", icono: "multimedia-volume-control" },
        { v: "@wifi", t: "Wi-Fi", icono: "network-wireless" },
        { v: "@bluetooth", t: "Bluetooth", icono: "bluetooth" },
        { v: "@energia", t: "Energía", icono: "system-shutdown" }
    ]
    function datos(n) {
        if (n.startsWith("@")) {
            var e = c.especiales.find(x => x.v === n)
            return { t: e ? "Panel: " + e.t : n, icono: e ? e.icono : "", falta: !e }
        }
        var a = DesktopEntries.applications.values.find(x => x.name === n)
        return { t: n, icono: a ? a.icon : "", falta: !a }
    }
    function mover(i, d) {
        var l = c.raiz.fijadas.slice()
        var j = i + d
        if (j < 0 || j >= l.length) return
        var x = l[i]; l[i] = l[j]; l[j] = x
        c.raiz.ponerFijadas(l, "Dock: mover " + c.datos(x).t)
    }
    function quitar(i) {
        var l = c.raiz.fijadas.slice()
        var x = l.splice(i, 1)[0]
        c.raiz.ponerFijadas(l, "Dock: quitar " + c.datos(x).t)
    }

    // ===== Accesos =====
    Etiqueta { s: c.raiz; tema: c.tema; texto: "Accesos" }
    Ancla {
        raiz: c.raiz
        opId: "escritorio.personalizar"
        FilaSimple {
            raiz: c.raiz
            t: "Personalizar escritorio"
            a: "Mover y cambiar de tamaño el reloj, los widgets y los iconos. También con Super+Shift+D."
            BotonTexto {
                tema: c.tema
                fuente: c.raiz.fuente
                texto: "Personalizar…"
                onClic: c.raiz.ejecutar(["qs", "-c", "escritorio", "ipc", "call", "escritorio", "personalizar"])
            }
        }
    }
    Ancla {
        raiz: c.raiz
        opId: "escritorio.cambiarFondo"
        FilaSimple {
            raiz: c.raiz
            t: "Cambiar fondo"
            a: "Abre la galería de fondos. También con Super+Shift+W."
            BotonTexto {
                tema: c.tema
                fuente: c.raiz.fuente
                texto: "Abrir galería…"
                onClic: c.raiz.ejecutar([c.raiz.bin + "galeria-abrir.sh"])
            }
        }
    }

    // ===== Apps fijadas =====
    Etiqueta { s: c.raiz; tema: c.tema; texto: "Apps fijadas en el dock" }
    Ancla {
        raiz: c.raiz
        opId: "dock.fijadas"
        Column {
            width: parent.width
            spacing: 4
            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: "En este orden salen en el dock. Para fijar otra app: clic derecho sobre ella en el dock → Fijar."
                font.family: c.raiz.fuente
                font.pixelSize: 10
                color: c.raiz.alfa(c.tema.surfaceText, 0.62)
                bottomPadding: 4
            }
            Text {
                visible: c.raiz.fijadas.length === 0
                width: parent.width
                wrapMode: Text.Wrap
                text: "No hay nada fijado."
                font.family: c.raiz.fuente
                font.pixelSize: 12
                color: c.raiz.alfa(c.tema.surfaceText, 0.65)
            }
            Repeater {
                model: c.raiz.fijadas
                delegate: Rectangle {
                    id: fila
                    required property string modelData
                    required property int index
                    readonly property var d: c.datos(modelData)
                    width: parent.width
                    height: 40
                    radius: 12
                    color: c.raiz.alfa(c.tema.surfaceText, maFila.containsMouse ? 0.07 : 0.03)
                    MouseArea { id: maFila; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                    Image {
                        id: icono
                        x: 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: 24; height: 24
                        sourceSize: Qt.size(48, 48)
                        source: fila.d.icono !== "" ? Quickshell.iconPath(fila.d.icono, "application-x-executable") : ""
                    }
                    Text {
                        anchors.left: icono.right
                        anchors.leftMargin: 10
                        anchors.right: botones.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight
                        text: fila.d.t + (fila.d.falta ? "  (no está instalada: el dock no la muestra)" : "")
                        font.family: c.raiz.fuente
                        font.pixelSize: 12
                        color: c.raiz.alfa(c.tema.surfaceText, fila.d.falta ? 0.55 : 1)
                    }
                    Row {
                        id: botones
                        anchors.right: parent.right
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Boton {
                            tema: c.tema
                            icono: c.raiz.ic(0xF005D)          // subir
                            opacity: fila.index > 0 ? 1 : 0.3
                            onClic: c.mover(fila.index, -1)
                        }
                        Boton {
                            tema: c.tema
                            icono: c.raiz.ic(0xF0045)          // bajar
                            opacity: fila.index < c.raiz.fijadas.length - 1 ? 1 : 0.3
                            onClic: c.mover(fila.index, 1)
                        }
                        Boton {
                            tema: c.tema
                            icono: c.raiz.ic(0xF0156)          // quitar
                            colorIcono: "#ff8a80"
                            onClic: c.quitar(fila.index)
                        }
                    }
                }
            }
            // Accesos a páginas del panel que aún no están
            Item { width: 1; height: 4 }
            Text {
                visible: accesosLibres.count > 0
                width: parent.width
                wrapMode: Text.Wrap
                text: "Añadir un acceso a una página del panel:"
                font.family: c.raiz.fuente
                font.pixelSize: 11
                color: c.raiz.alfa(c.tema.surfaceText, 0.75)
            }
            Flow {
                width: parent.width
                spacing: 6
                Repeater {
                    id: accesosLibres
                    model: c.especiales.filter(e => c.raiz.fijadas.indexOf(e.v) < 0)
                    delegate: Chip {
                        required property var modelData
                        s: c.raiz; tema: c.tema
                        texto: "+ " + modelData.t
                        onClic: c.raiz.ponerFijadas(c.raiz.fijadas.concat([modelData.v]), "Dock: añadir " + modelData.t)
                    }
                }
            }
        }
    }
}
