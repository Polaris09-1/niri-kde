import QtQuick
import Quickshell
import Quickshell.Io
import "rueda-circulos.js" as C

// Teclado → Rueda del teclado (Attack Shark X66). Lo que hace la rueda vive en osd/Rueda.qml; los modos y los
// círculos, en osd/rueda-circulos.js (enlace aquí). Se guarda en ajustes.json:
//   rueda.modos (modos de la doble pulsación) · rueda.appsApagadas (apps sin círculo propio) ·
//   rueda.ocultos (elementos quitados del círculo). «Restablecer la rueda» vuelve a fábrica las tres.
Column {
    id: c

    property var raiz
    spacing: 4

    readonly property var tema: c.raiz.tema
    readonly property var modos: c.raiz.valor("rueda.modos") || []
    readonly property var appsApagadas: c.raiz.valor("rueda.appsApagadas") || []
    readonly property var ocultos: c.raiz.valor("rueda.ocultos") || []
    property string abierta: ""          // app desplegada ("general" = opciones generales)
    property bool verCirculos: false

    // ¿Está instalada la regla hwdb? (sin ella, la rueda sigue siendo el volumen de siempre)
    property bool reglaInstalada: false
    FileView {
        path: "/etc/udev/hwdb.d/61-rueda-x66.hwdb"
        printErrors: false
        onLoaded: c.reglaInstalada = true
        onLoadFailed: c.reglaInstalada = false
    }

    function alternar(clave, lista, id) {
        var l = lista.slice()
        var i = l.indexOf(id)
        if (i >= 0) l.splice(i, 1)
        else l.push(id)
        c.raiz.cambiar(clave, l)
    }
    function elementos(lista) {
        var r = []
        function rec(l, nivel) { l.forEach(x => { r.push({ id: x.id, t: x.t, nivel: nivel, sub: x.tipo === "sub" }); if (x.hijos && x.id !== "g.modos") rec(x.hijos, nivel + 1) }) }
        rec(lista, 0)
        return r
    }

    Etiqueta { s: c.raiz; tema: c.tema; texto: "Rueda del teclado" }
    Ancla {
        raiz: c.raiz
        opId: "rueda.modos"
        Column {
            width: parent.width
            spacing: 6
            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: "Girar: lo que diga el modo (Volumen de fábrica). Pulsar: silenciar o volver a Volumen. "
                    + "Doble pulsación: siguiente modo. Mantener (~0,5 s): menú circular, con las opciones de la app "
                    + "enfocada primero. Mod+pulsar: silenciar. Mod+Mayús+pulsar: menú circular."
                font.family: c.raiz.fuente
                font.pixelSize: 10
                color: c.raiz.alfa(c.tema.surfaceText, 0.62)
            }
            Text {
                visible: !c.reglaInstalada
                width: parent.width
                wrapMode: Text.Wrap
                text: "Falta un paso con contraseña de administrador (regla hwdb que separa la rueda del X66 de las "
                    + "teclas de volumen de la laptop). Mientras tanto, la rueda sigue cambiando el volumen como siempre."
                font.family: c.raiz.fuente
                font.pixelSize: 10
                color: "#ffb4ab"
            }
            Text {
                width: parent.width
                text: "Modos de la doble pulsación"
                font.family: c.raiz.fuente
                font.pixelSize: 11
                font.bold: true
                color: c.tema.surfaceText
                topPadding: 4
            }
            Flow {
                width: parent.width
                spacing: 6
                Repeater {
                    model: C.modos
                    delegate: Chip {
                        required property var modelData
                        s: c.raiz; tema: c.tema
                        texto: modelData.t
                        elegido: c.modos.indexOf(modelData.id) >= 0
                        onClic: c.alternar("rueda.modos", c.modos, modelData.id)
                    }
                }
            }
            Chip {
                s: c.raiz; tema: c.tema
                texto: (c.verCirculos ? "▾ " : "▸ ") + "Círculos por app (" + C.apps.length + " apps)"
                onClic: c.verCirculos = !c.verCirculos
            }
            Text {
                visible: c.verCirculos
                width: parent.width
                wrapMode: Text.Wrap
                text: "Usan los atajos de fábrica de cada app. Toca una para ver y quitar sus opciones."
                font.family: c.raiz.fuente
                font.pixelSize: 10
                color: c.raiz.alfa(c.tema.surfaceText, 0.62)
            }
            Repeater {
                model: c.verCirculos ? [{ id: "general", t: "General (todas las apps)", items: C.generales }].concat(C.apps) : []
                delegate: Column {
                    id: grupoApp
                    required property var modelData
                    readonly property bool esGeneral: grupoApp.modelData.id === "general"
                    readonly property bool encendida: grupoApp.esGeneral || c.appsApagadas.indexOf(grupoApp.modelData.id) < 0
                    width: parent.width
                    spacing: 4
                    Rectangle {
                        width: parent.width
                        height: 38
                        radius: 12
                        color: c.raiz.alfa(c.tema.surfaceText, maApp.containsMouse ? 0.07 : 0.03)
                        MouseArea {
                            id: maApp
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: c.abierta = c.abierta === grupoApp.modelData.id ? "" : grupoApp.modelData.id
                        }
                        Text {
                            x: 12
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 120
                            elide: Text.ElideRight
                            text: (c.abierta === grupoApp.modelData.id ? "▾ " : "▸ ") + grupoApp.modelData.t
                                + "  · " + grupoApp.modelData.items.length + " opciones"
                            font.family: c.raiz.fuente
                            font.pixelSize: 12
                            color: c.raiz.alfa(c.tema.surfaceText, grupoApp.encendida ? 1 : 0.5)
                        }
                        Chip {
                            visible: !grupoApp.esGeneral
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            s: c.raiz; tema: c.tema
                            texto: grupoApp.encendida ? "Activo" : "Apagado"
                            elegido: grupoApp.encendida
                            onClic: c.alternar("rueda.appsApagadas", c.appsApagadas, grupoApp.modelData.id)
                        }
                    }
                    Flow {
                        visible: c.abierta === grupoApp.modelData.id
                        width: parent.width
                        leftPadding: 14
                        spacing: 6
                        Repeater {
                            model: c.abierta === grupoApp.modelData.id ? c.elementos(grupoApp.modelData.items) : []
                            delegate: Chip {
                                required property var modelData
                                s: c.raiz; tema: c.tema
                                texto: (modelData.nivel > 0 ? "↳ " : "") + modelData.t + (modelData.sub ? " ›" : "")
                                elegido: c.ocultos.indexOf(modelData.id) < 0
                                onClic: c.alternar("rueda.ocultos", c.ocultos, modelData.id)
                            }
                        }
                    }
                }
            }
            Item { width: 1; height: 4 }
            BotonTexto {
                tema: c.tema
                texto: "Restablecer la rueda"
                onClic: c.raiz.aplicar({ "rueda.modos": undefined, "rueda.appsApagadas": undefined, "rueda.ocultos": undefined }, "Rueda: restablecer")
            }
        }
    }
}
