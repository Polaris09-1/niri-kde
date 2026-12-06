import QtQuick

// Contenido del desplegable del chip del monitor (barra de arriba):
// mapa pequeño de los monitores en su posición real (cada uno con su fondo y «Principal» debajo del principal),
// una fila por monitor, «Mismo fondo en todos» y «Girar o mover en Ajustes ›».
// El principal lleva a Escritorio; los demás, a Monitores con ese monitor (forma de las miniaturas, qué fondos
// se ven y dónde se aplica). Celular no sale aquí: se elige en los chips de Mis fondos o en Filtros → Destino
// (y entonces este chip se oculta).
// Por ahora el mapa solo se mira: arrastrar y girar llegan en la fase 1b-2 (el mismo mapa que Ajustes).
Column {
    id: mm
    required property var raiz
    required property var c
    width: parent ? parent.width : 400
    spacing: 14

    readonly property var monBarra: mm.raiz.monBarra

    // ----- Mapa -----
    Item {
        id: mapa
        width: parent.width
        height: 150
        readonly property var rects: mm.raiz.monitores.map((m, i) => {
            var s = mm.raiz.salidasNiri[m.conector]
            var l = s && s.logical ? s.logical : null
            return l ? { m: m, i: i, x: l.x, y: l.y, w: l.width, h: l.height } : null
        }).filter(r => r !== null)
        readonly property real minX: rects.length ? Math.min.apply(null, rects.map(r => r.x)) : 0
        readonly property real minY: rects.length ? Math.min.apply(null, rects.map(r => r.y)) : 0
        readonly property real anchoT: rects.length ? Math.max.apply(null, rects.map(r => r.x + r.w)) - minX : 1
        readonly property real altoT: rects.length ? Math.max.apply(null, rects.map(r => r.y + r.h)) - minY : 1
        readonly property real escala: Math.min((width - 16) / anchoT, (height - 26) / altoT)
        readonly property real ox: (width - anchoT * escala) / 2
        readonly property real oy: 4 + (height - 26 - altoT * escala) / 2

        Rectangle {
            anchors.fill: parent
            radius: 14
            color: mm.raiz.conAlfa(mm.c.surfaceText, 0.05)
        }
        Repeater {
            model: mapa.rects
            delegate: Item {
                id: pieza
                required property var modelData
                readonly property var m: modelData.m
                readonly property bool elegido: mm.monBarra !== null && mm.monBarra.conector === m.conector
                x: mapa.ox + (modelData.x - mapa.minX) * mapa.escala
                y: mapa.oy + (modelData.y - mapa.minY) * mapa.escala
                width: modelData.w * mapa.escala
                height: modelData.h * mapa.escala
                Rectangle {
                    id: marco
                    anchors.fill: parent
                    anchors.margins: 2
                    radius: 6
                    color: mm.c.surface
                    border.color: pieza.elegido ? mm.c.primary : mm.raiz.conAlfa(mm.c.surfaceText, zonaPieza.containsMouse ? 0.7 : 0.35)
                    border.width: pieza.elegido ? 2.5 : 1.5
                    clip: true
                    Image {
                        anchors.fill: parent
                        anchors.margins: parent.border.width
                        source: mm.raiz.urlDe(mm.raiz.rutaDeMonitor(pieza.m))
                        fillMode: Image.PreserveAspectCrop
                        sourceSize.width: 240
                        asynchronous: true
                        opacity: pieza.elegido ? 1 : 0.7
                    }
                    // Número del atajo
                    Rectangle {
                        x: 5; y: 5
                        width: 18; height: 18; radius: 9
                        color: pieza.elegido ? mm.c.primary : mm.raiz.conAlfa(mm.c.surface, 0.85)
                        Text { anchors.centerIn: parent; text: pieza.modelData.i + 1; color: pieza.elegido ? mm.c.primaryText : mm.c.surfaceText; font.pixelSize: 11; font.bold: true }
                    }
                }
                Text {
                    visible: pieza.m.principal
                    anchors.top: parent.bottom
                    anchors.topMargin: 3
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "Principal"
                    color: mm.c.primary
                    font.pixelSize: 11
                    font.bold: true
                }
                MouseArea {
                    id: zonaPieza
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { mm.raiz.elegirMonitor(pieza.m); mm.raiz.desplegable = "" }
                }
            }
        }
    }

    // ----- Filas: un monitor por fila -----
    component Fila: Rectangle {
        id: fila
        property string titulo: ""
        property string detalle: ""
        property string etiqueta: ""
        property string atajo: ""
        property real prop: 16 / 9
        property bool activo: false
        signal elegir()
        width: parent ? parent.width : 300
        height: 50
        radius: 14
        color: fila.activo ? mm.raiz.conAlfa(mm.c.primary, 0.2) : zonaFila.containsMouse ? mm.raiz.conAlfa(mm.c.surfaceText, 0.07) : "transparent"
        border.color: fila.activo ? mm.c.primary : "transparent"
        Behavior on color { ColorAnimation { duration: mm.raiz.dur(120) } }
        // Icono con la forma del monitor
        Item {
            id: icono
            x: 12
            width: 26
            height: parent.height
            Rectangle {
                anchors.centerIn: parent
                width: fila.prop >= 1 ? 24 : Math.round(20 * fila.prop)
                height: fila.prop >= 1 ? Math.round(24 / fila.prop) : 20
                radius: 3
                color: "transparent"
                border.color: fila.activo ? mm.c.primary : mm.c.surfaceText
                border.width: 1.5
            }
        }
        Column {
            anchors.left: icono.right
            anchors.leftMargin: 12
            anchors.right: lado.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Text {
                width: parent.width
                text: fila.titulo
                color: mm.c.surfaceText
                font.pixelSize: 13
                font.bold: true
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: fila.detalle
                color: mm.c.surfaceText
                opacity: 0.65
                font.pixelSize: 11
                elide: Text.ElideRight
            }
        }
        Row {
            id: lado
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            Rectangle {
                visible: fila.etiqueta !== ""
                anchors.verticalCenter: parent.verticalCenter
                width: textoEtq.implicitWidth + 14
                height: 20
                radius: 10
                color: mm.raiz.conAlfa(mm.c.primary, 0.2)
                border.color: mm.c.primary
                Text { id: textoEtq; anchors.centerIn: parent; text: fila.etiqueta; color: mm.c.primary; font.pixelSize: 10; font.bold: true }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: fila.atajo
                color: mm.c.surfaceText
                opacity: 0.5
                font.pixelSize: 11
            }
        }
        MouseArea {
            id: zonaFila
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: { fila.elegir(); mm.raiz.desplegable = "" }
        }
    }

    Column {
        width: parent.width
        spacing: 2
        Repeater {
            model: mm.raiz.monitores
            delegate: Fila {
                required property var modelData
                required property int index
                titulo: mm.raiz.nombreClaro(modelData)
                detalle: modelData.ancho + " × " + modelData.alto + " · " + (modelData.vertical ? "Vertical" : "Horizontal")
                         + (modelData.propio ? " · fondo propio" : "")
                etiqueta: modelData.principal ? "Principal" : ""
                atajo: "Alt+" + (index + 1)
                prop: modelData.ancho / Math.max(1, modelData.alto)
                activo: mm.monBarra !== null && mm.monBarra.conector === modelData.conector
                onElegir: mm.raiz.elegirMonitor(modelData)
            }
        }
    }

    // Qué se ve y por qué
    Text {
        width: parent.width
        wrapMode: Text.WordWrap
        text: !mm.monBarra ? "No hay monitores encendidos."
              : mm.monBarra.principal ? "El principal usa los fondos de Escritorio."
              : "Se ven los fondos " + (mm.monBarra.vertical ? "verticales" : "horizontales") + " de Monitores para «"
                + mm.raiz.nombreClaro(mm.monBarra) + "». Si lo giras, cambia sola."
        color: mm.c.surfaceText
        opacity: 0.7
        font.pixelSize: 12
    }

    Rectangle { width: parent.width; height: 1; color: mm.raiz.conAlfa(mm.c.surfaceText, 0.15) }

    // ----- Acciones -----
    component Accion: Rectangle {
        id: acc
        property string texto: ""
        property bool habilitado: true
        signal pulsado()
        width: textoAcc.implicitWidth + 28
        height: 34
        radius: 17
        opacity: acc.habilitado ? 1 : 0.45
        color: mm.raiz.conAlfa(mm.c.surface, zonaAcc.containsMouse && acc.habilitado ? 0.95 : 0.6)
        border.color: mm.raiz.conAlfa(mm.c.primary, 0.6)
        Text { id: textoAcc; anchors.centerIn: parent; text: acc.texto; color: mm.c.surfaceText; font.pixelSize: 12; font.bold: true }
        MouseArea {
            id: zonaAcc
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: acc.habilitado ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: if (acc.habilitado) acc.pulsado()
        }
    }
    Flow {
        width: parent.width
        spacing: 8
        Accion {
            texto: "Mismo fondo en todos"
            habilitado: mm.raiz.monitores.some(m => !m.principal && m.propio)
            onPulsado: { mm.raiz.mismoFondoEnTodos(); mm.raiz.desplegable = "" }
        }
        Accion {
            texto: "Girar o mover en Ajustes ›"
            onPulsado: mm.raiz.abrirAjustesPantalla()
        }
    }
}
