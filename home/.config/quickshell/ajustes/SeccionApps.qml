import QtQuick
import Quickshell
import Quickshell.Io

// Aplicaciones: predeterminadas (xdg-mime) y apps al iniciar sesión (~/.config/autostart, las arranca systemd).
// Todo pasa por ~/.local/bin/ajustes-apps.py (raiz.correrApps encola las escrituras; al terminar avisa con
// appsCambiadas y aquí se vuelve a leer). Cada cambio entra en el historial (ext.mime, ext.inicio).
Column {
    id: c

    property var raiz
    spacing: 8

    readonly property var tema: c.raiz.tema
    readonly property string script: c.raiz.bin + "ajustes-apps.py"

    // ----- Lectura -----
    property var predet: []
    property var inicio: []
    property bool leido: false
    function releer() { pPredet.running = true; pInicio.running = true }
    Component.onCompleted: releer()
    Connections { target: c.raiz; function onAppsCambiadas() { c.releer() } }
    Process {
        id: pPredet
        command: [c.script, "predeterminadas"]
        stdout: StdioCollector { onStreamFinished: { try { c.predet = JSON.parse(text); c.leido = true } catch (e) {} } }
    }
    Process {
        id: pInicio
        command: [c.script, "inicio"]
        stdout: StdioCollector { onStreamFinished: { try { c.inicio = JSON.parse(text) } catch (e) {} } }
    }

    // ----- Cambios -----
    property string abierta: ""         // categoría con la lista de opciones desplegada
    function elegirPredet(cat, op) {
        c.abierta = ""
        if (cat.actualId === op.id) return
        // "antes" = las líneas exactas de ~/.config/mimeapps.list para esa categoría (null = no había): Deshacer las repone
        c.raiz.registrar(cat.t + ": " + op.nombre, [{ clave: "ext.mime", cat: cat.id, antes: JSON.stringify(cat.lineas || {}) }])
        c.raiz.correrApps(["poner", cat.id, op.id])
    }
    function estadoInicio(x) { return x.activo ? "activo" : "apagado" }
    function activarInicio(x, si) {
        c.raiz.registrar((si ? "Al inicio: " : "No al inicio: ") + x.nombre, [{ clave: "ext.inicio", id: x.id, antes: c.estadoInicio(x) }])
        c.raiz.correrApps(["inicio-activar", x.id, si ? "si" : "no"])
    }
    function quitarInicio(x) {
        c.raiz.registrar("Quitar del inicio: " + x.nombre, [{ clave: "ext.inicio", id: x.id, antes: c.estadoInicio(x) }])
        c.raiz.correrApps(["inicio-quitar", x.id])
    }
    property bool anadiendo: false
    function anadirInicio(entrada) {
        c.anadiendo = false
        var id = entrada.id + ".desktop"
        c.raiz.registrar("Al inicio: " + entrada.name, [{ clave: "ext.inicio", id: id, antes: "ninguno" }])
        c.raiz.correrApps(["inicio-anadir", id])
    }

    // ===== Predeterminadas =====
    Etiqueta { s: c.raiz; tema: c.tema; texto: "Abrir con" }
    Ancla {
        raiz: c.raiz
        opId: "apps.predeterminadas"
        Column {
            width: parent.width
            spacing: 4
            Text {
                visible: !c.leido
                width: parent.width
                text: "Leyendo…"
                font.family: c.raiz.fuente
                font.pixelSize: 12
                color: c.raiz.alfa(c.tema.surfaceText, 0.6)
            }
            Repeater {
                model: c.predet
                delegate: Column {
                    id: cat
                    required property var modelData
                    width: parent.width
                    spacing: 4
                    readonly property bool abierta: c.abierta === modelData.id
                    Rectangle {
                        width: parent.width
                        height: 42
                        radius: 12
                        color: c.raiz.alfa(c.tema.surfaceText, maCat.containsMouse || cat.abierta ? 0.07 : 0.03)
                        Text {
                            id: tCat
                            x: 12
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, parent.width * 0.4)
                            elide: Text.ElideRight
                            text: cat.modelData.t
                            font.family: c.raiz.fuente
                            font.pixelSize: 13
                            color: c.tema.surfaceText
                        }
                        Row {
                            anchors.right: flecha.left
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8
                            width: Math.min(implicitWidth, parent.width - tCat.width - 70)
                            layoutDirection: Qt.RightToLeft
                            Text {
                                width: Math.min(implicitWidth, parent.parent.width - tCat.width - 110)
                                elide: Text.ElideRight
                                anchors.verticalCenter: parent.verticalCenter
                                text: cat.modelData.actual ? cat.modelData.actual.nombre
                                    : cat.modelData.actualId !== "" ? cat.modelData.actualId + " (no instalada)" : "Sin elegir"
                                font.family: c.raiz.fuente
                                font.pixelSize: 12
                                color: c.raiz.alfa(c.tema.surfaceText, cat.modelData.actual ? 0.9 : 0.55)
                            }
                            Image {
                                visible: !!cat.modelData.actual
                                anchors.verticalCenter: parent.verticalCenter
                                width: 22; height: 22
                                sourceSize: Qt.size(44, 44)
                                source: cat.modelData.actual ? Quickshell.iconPath(cat.modelData.actual.icono || "", "application-x-executable") : ""
                            }
                        }
                        Text {
                            id: flecha
                            anchors.right: parent.right
                            anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            text: c.raiz.ic(cat.abierta ? 0xF0143 : 0xF0140)
                            font.family: c.raiz.fuente
                            font.pixelSize: 14
                            color: c.tema.primary
                        }
                        MouseArea {
                            id: maCat
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: c.abierta = cat.abierta ? "" : cat.modelData.id
                        }
                    }
                    // Opciones: apps que dicen saber abrir este tipo
                    Flow {
                        visible: cat.abierta
                        width: parent.width
                        leftPadding: 12
                        bottomPadding: 6
                        spacing: 6
                        Repeater {
                            model: cat.abierta ? cat.modelData.opciones : []
                            delegate: Rectangle {
                                id: op
                                required property var modelData
                                readonly property bool elegida: cat.modelData.actualId === modelData.id
                                width: Math.min(tOp.implicitWidth + 48, 280)
                                height: 32
                                radius: 16
                                color: elegida ? c.tema.primary : c.raiz.alfa(c.tema.primary, maOp.containsMouse ? 0.2 : 0.08)
                                Image {
                                    id: icOp
                                    x: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 18; height: 18
                                    sourceSize: Qt.size(36, 36)
                                    source: Quickshell.iconPath(op.modelData.icono || "", "application-x-executable")
                                }
                                Text {
                                    id: tOp
                                    anchors.left: icOp.right
                                    anchors.leftMargin: 6
                                    anchors.right: parent.right
                                    anchors.rightMargin: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    elide: Text.ElideRight
                                    text: op.modelData.nombre
                                    font.family: c.raiz.fuente
                                    font.pixelSize: 11
                                    color: op.elegida ? c.tema.primaryText : c.tema.surfaceText
                                }
                                MouseArea {
                                    id: maOp
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: c.elegirPredet(cat.modelData, op.modelData)
                                }
                            }
                        }
                        Text {
                            visible: cat.modelData.opciones.length === 0
                            text: "No hay ninguna app instalada que diga abrir esto."
                            font.family: c.raiz.fuente
                            font.pixelSize: 11
                            color: c.raiz.alfa(c.tema.surfaceText, 0.6)
                        }
                    }
                }
            }
        }
    }

    // ===== Al iniciar sesión =====
    Etiqueta { s: c.raiz; tema: c.tema; texto: "Al iniciar sesión" }
    Ancla {
        raiz: c.raiz
        opId: "apps.inicio"
        Column {
            width: parent.width
            spacing: 4
            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: "Valen desde el próximo inicio de sesión. La barra, el dock y el resto del escritorio arrancan siempre y no salen aquí."
                font.family: c.raiz.fuente
                font.pixelSize: 10
                color: c.raiz.alfa(c.tema.surfaceText, 0.62)
                bottomPadding: 4
            }
            Repeater {
                model: c.inicio
                delegate: Rectangle {
                    id: fila
                    required property var modelData
                    width: parent.width
                    height: Math.max(textosIni.implicitHeight + 16, 44)
                    radius: 12
                    color: c.raiz.alfa(c.tema.surfaceText, 0.03)
                    Image {
                        id: icIni
                        x: 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: 24; height: 24
                        sourceSize: Qt.size(48, 48)
                        source: Quickshell.iconPath(fila.modelData.icono || "", "application-x-executable")
                    }
                    Column {
                        id: textosIni
                        anchors.left: icIni.right
                        anchors.leftMargin: 10
                        anchors.right: controlesIni.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            text: fila.modelData.nombre
                            font.family: c.raiz.fuente
                            font.pixelSize: 12
                            color: c.tema.surfaceText
                        }
                        Text {
                            visible: text !== ""
                            width: parent.width
                            elide: Text.ElideRight
                            text: fila.modelData.sistema ? "Del sistema" + (fila.modelData.comentario ? " · " + fila.modelData.comentario : "")
                                                        : fila.modelData.comentario
                            font.family: c.raiz.fuente
                            font.pixelSize: 10
                            color: c.raiz.alfa(c.tema.surfaceText, 0.6)
                        }
                    }
                    Row {
                        id: controlesIni
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        Boton {
                            visible: !fila.modelData.sistema
                            anchors.verticalCenter: parent.verticalCenter
                            tema: c.tema
                            icono: c.raiz.ic(0xF0156)
                            colorIcono: "#ff8a80"
                            onClic: c.quitarInicio(fila.modelData)
                        }
                        Interruptor {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 46; height: 26
                            tema: c.tema
                            activo: fila.modelData.activo
                            onCambiado: v => c.activarInicio(fila.modelData, v)
                        }
                    }
                }
            }
            Item { width: 1; height: 4 }
            BotonTexto {
                visible: !c.anadiendo
                tema: c.tema
                fuente: c.raiz.fuente
                texto: "+ Añadir una app"
                onClic: { c.anadiendo = true; Qt.callLater(() => elegirIni.enfocar()) }
            }
            Column {
                visible: c.anadiendo
                width: parent.width
                spacing: 6
                ElegirApp {
                    id: elegirIni
                    raiz: c.raiz
                    width: parent.width
                    excluir: c.inicio.map(x => x.id.replace(/\.desktop$/, ""))
                    onElegida: entrada => c.anadirInicio(entrada)
                }
                BotonTexto {
                    tema: c.tema
                    fuente: c.raiz.fuente
                    texto: "Cancelar"
                    onClic: c.anadiendo = false
                }
            }
        }
    }
}
