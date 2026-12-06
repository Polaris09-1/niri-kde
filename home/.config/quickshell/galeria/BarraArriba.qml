import QtQuick

// Barra de arriba de la galería, la misma en todas las pestañas:
// izquierda, pestañas como texto con subrayado (Mis fondos · Wallhaven · En movimiento · +18);
// centro, el buscador (el de Mis fondos vive aquí; los de Wallhaven y En movimiento se cuelgan de `hueco`);
// derecha, Filtros ▾ (su contenido lo pone cada pestaña: menuFiltros), Personalizar y cerrar.
// Si no cabe todo en una línea (monitor estrecho o de pie), el buscador baja a una segunda línea.
Item {
    id: barra
    required property var raiz
    required property var c
    required property var wh            // Wallhaven.qml (también es la pestaña +18)
    required property var mv            // Movimiento.qml
    readonly property real u: raiz.u
    property alias hueco: hueco
    readonly property bool enLinea: barra.width - pestanas.width - derecha.width - 48 >= 280
    height: barra.enLinea ? 40 : 90

    // Escribir en Mis fondos (lo llama el teclado de shell.qml)
    function escribir(t) {
        campoFondos.forceActiveFocus()
        if (t !== "/") campoFondos.insert(campoFondos.cursorPosition, t)
    }

    // ----- Pestañas -----
    Row {
        id: pestanas
        y: 0
        height: 40
        spacing: 22
        Repeater {
            model: barra.raiz.pestanasVisibles
            delegate: Item {
                id: pest
                required property var modelData
                readonly property bool activa: barra.raiz.pestana === modelData.k
                width: textoPest.implicitWidth
                height: 40
                Text {
                    id: textoPest
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: -2
                    text: pest.modelData.n
                    color: pest.activa || zonaPest.containsMouse ? barra.c.surfaceText : barra.raiz.conAlfa(barra.c.surfaceText, 0.6)
                    font.pixelSize: 15
                    font.bold: pest.activa
                    Behavior on color { ColorAnimation { duration: barra.raiz.dur(150) } }
                }
                // Subrayado del color primario: crece desde el centro
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: textoPest.bottom
                    anchors.topMargin: 5
                    height: 3
                    radius: 1.5
                    width: pest.activa ? parent.width : (zonaPest.containsMouse ? parent.width * 0.4 : 0)
                    color: pest.activa ? barra.c.primary : barra.raiz.conAlfa(barra.c.primary, 0.5)
                    Behavior on width { NumberAnimation { duration: barra.raiz.dur(180); easing.type: Easing.OutCubic } }
                }
                MouseArea {
                    id: zonaPest
                    anchors.fill: parent
                    anchors.margins: -6
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: barra.raiz.cambiarPestana(pest.modelData.k)
                }
            }
        }
    }

    // ----- Buscador (centro) -----
    Item {
        id: hueco
        readonly property real izq: pestanas.width + 24
        readonly property real der: derecha.x - 24
        readonly property real ancho: barra.enLinea ? Math.min(Math.max(300, 520 * barra.u), der - izq) : barra.width
        width: ancho
        height: 40
        x: barra.enLinea ? Math.max(izq, Math.min(der - ancho, barra.width / 2 - ancho / 2)) : 0
        y: barra.enLinea ? 0 : 50

        // El de Mis fondos: filtra la ruleta por el nombre
        Rectangle {
            anchors.fill: parent
            visible: barra.raiz.enFondos
            radius: 20
            color: barra.raiz.conAlfa(barra.c.surface, 0.85)
            border.color: barra.raiz.conAlfa(barra.c.primary, campoFondos.activeFocus ? 1 : 0.5)
            border.width: campoFondos.activeFocus ? 2 : 1
            Text {
                id: lupa
                anchors.left: parent.left
                anchors.leftMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                text: "⌕"
                color: barra.c.primary
                font.pixelSize: 18
                font.bold: true
            }
            TextInput {
                id: campoFondos
                anchors.left: lupa.right
                anchors.leftMargin: 10
                anchors.right: borrarFondos.left
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                clip: true
                color: barra.c.surfaceText
                selectionColor: barra.c.primary
                selectedTextColor: barra.c.primaryText
                font.pixelSize: 14
                maximumLength: 100
                text: barra.raiz.filtroNombre
                onTextEdited: barra.raiz.filtroNombre = text
                Keys.onReturnPressed: barra.raiz.soltarTeclado()
                Keys.onEnterPressed: barra.raiz.soltarTeclado()
                Keys.onEscapePressed: barra.raiz.soltarTeclado()
                Keys.onDownPressed: barra.raiz.soltarTeclado()
                Keys.onTabPressed: { barra.raiz.soltarTeclado(); barra.raiz.cambiarPestana(barra.raiz.siguientePestana(false)) }
                Text {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    visible: campoFondos.text === ""
                    text: "Buscar en tus fondos por el nombre"
                    color: barra.c.surfaceText
                    opacity: 0.5
                    font.pixelSize: 14
                    elide: Text.ElideRight
                }
            }
            Text {
                id: borrarFondos
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                visible: campoFondos.text !== ""
                text: "✕"
                color: barra.c.surfaceText
                font.pixelSize: 13
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -8
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { barra.raiz.filtroNombre = ""; barra.raiz.soltarTeclado() }
                }
            }
        }
    }

    // ----- Derecha: Filtros ▾, Personalizar, cerrar -----
    component BotonBarra: Rectangle {
        id: bb
        property string icono: ""
        property string texto: ""
        property int numero: 0
        property bool activo: false
        signal pulsado()
        width: filaBb.width + (bb.texto !== "" ? 30 : 0)
        height: 40
        implicitWidth: width
        radius: 20
        color: bb.activo ? barra.raiz.conAlfa(barra.c.primary, 0.25)
                         : barra.raiz.conAlfa(barra.c.surface, zonaBb.containsMouse ? 0.95 : 0.75)
        border.color: barra.raiz.conAlfa(barra.c.primary, bb.activo ? 1 : 0.5)
        Behavior on color { ColorAnimation { duration: barra.raiz.dur(150) } }
        Row {
            id: filaBb
            anchors.centerIn: parent
            spacing: 8
            leftPadding: bb.texto === "" ? 11 : 0
            rightPadding: bb.texto === "" ? 11 : 0
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: bb.icono !== ""
                text: bb.icono
                color: barra.c.primary
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 17
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: bb.texto !== ""
                text: bb.texto
                color: barra.c.surfaceText
                font.pixelSize: 13
                font.bold: true
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: bb.numero > 0
                width: Math.max(20, textoNum.implicitWidth + 10)
                height: 20
                radius: 10
                color: barra.c.primary
                Text { id: textoNum; anchors.centerIn: parent; text: bb.numero; color: barra.c.primaryText; font.pixelSize: 11; font.bold: true }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: bb.texto !== ""
                text: "▾"
                color: barra.c.surfaceText
                opacity: 0.7
                font.pixelSize: 12
                rotation: bb.activo ? 180 : 0
                Behavior on rotation { NumberAnimation { duration: barra.raiz.dur(150) } }
            }
        }
        MouseArea {
            id: zonaBb
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: bb.pulsado()
        }
    }
    function alternar(nombre) { barra.raiz.desplegable = barra.raiz.desplegable === nombre ? "" : nombre }

    readonly property var pestanaFiltros: barra.raiz.pestana === "movimiento" ? barra.mv : barra.raiz.pestana === "fondos" ? null : barra.wh
    // En una pantalla estrecha (o de pie), el chip del monitor y Filtros solo con su icono
    readonly property bool compacto: barra.width < 900
    Row {
        id: derecha
        anchors.right: parent.right
        y: 0
        spacing: 8
        // Chip del monitor: icono con su forma + nombre ▾
        Rectangle {
            id: chipMonitor
            readonly property var m: barra.raiz.monBarra
            readonly property bool cel: barra.raiz.formato === "celular"
            visible: !cel                 // Celular no es una pantalla: sin chip
            readonly property real prop: cel ? 9 / 16 : m ? m.ancho / Math.max(1, m.alto) : 16 / 9
            readonly property bool activo: barra.raiz.desplegable === "monitor"
            width: filaChip.width + 28
            height: 40
            radius: 20
            color: activo ? barra.raiz.conAlfa(barra.c.primary, 0.25)
                          : barra.raiz.conAlfa(barra.c.surface, zonaChip.containsMouse ? 0.95 : 0.75)
            border.color: barra.raiz.conAlfa(barra.c.primary, activo ? 1 : 0.5)
            Behavior on color { ColorAnimation { duration: barra.raiz.dur(150) } }
            Row {
                id: filaChip
                anchors.centerIn: parent
                spacing: 9
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: chipMonitor.prop >= 1 ? 20 : Math.round(17 * chipMonitor.prop)
                    height: chipMonitor.prop >= 1 ? Math.round(20 / chipMonitor.prop) : 17
                    radius: 3
                    color: "transparent"
                    border.color: barra.c.primary
                    border.width: 1.8
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !barra.compacto
                    width: Math.min(implicitWidth, 220 * Math.max(1, barra.u))
                    elide: Text.ElideRight
                    text: chipMonitor.cel ? "Celular" : chipMonitor.m ? barra.raiz.nombreClaro(chipMonitor.m) : "Sin monitor"
                    color: barra.c.surfaceText
                    font.pixelSize: 13
                    font.bold: true
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "▾"
                    color: barra.c.surfaceText
                    opacity: 0.7
                    font.pixelSize: 12
                    rotation: chipMonitor.activo ? 180 : 0
                    Behavior on rotation { NumberAnimation { duration: barra.raiz.dur(150) } }
                }
            }
            MouseArea {
                id: zonaChip
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: barra.alternar("monitor")
            }
        }
        BotonBarra {
            id: botonFiltros
            visible: barra.pestanaFiltros !== null
            icono: "\u{F0236}"           // nf-md-filter_variant
            texto: barra.compacto ? "" : "Filtros"
            numero: barra.pestanaFiltros ? barra.pestanaFiltros.numFiltros : 0
            activo: barra.raiz.desplegable === "filtros"
            onPulsado: barra.alternar("filtros")
        }
        BotonBarra {
            id: botonPersonalizar
            icono: "\u{F062E}"           // nf-md-tune (deslizadores)
            activo: barra.raiz.desplegable === "personalizar"
            onPulsado: barra.alternar("personalizar")
        }
        BotonBarra {
            icono: "\u{F0156}"           // nf-md-close
            onPulsado: barra.raiz.cerrar()
        }
    }

    // ----- Desplegables -----
    Desplegable {
        raiz: barra.raiz
        c: barra.c
        ancho: 420
        abierto: barra.raiz.desplegable === "filtros" && barra.pestanaFiltros !== null
        contenido: barra.pestanaFiltros ? barra.pestanaFiltros.menuFiltros : null
        x: Math.max(-barra.x + 16, derecha.x + botonFiltros.x + botonFiltros.width - width)
        y: 48
    }
    Desplegable {
        raiz: barra.raiz
        c: barra.c
        ancho: 440
        abierto: barra.raiz.desplegable === "monitor"
        contenido: menuMonitor
        x: Math.max(-barra.x + 16, derecha.x + chipMonitor.x + chipMonitor.width - width)
        y: 48
    }
    Component {
        id: menuMonitor
        MenuMonitor { raiz: barra.raiz; c: barra.c }
    }
    Desplegable {
        raiz: barra.raiz
        c: barra.c
        ancho: 360
        abierto: barra.raiz.desplegable === "personalizar"
        contenido: menuPersonalizar
        x: Math.max(-barra.x + 16, derecha.x + botonPersonalizar.x + botonPersonalizar.width - width)
        y: 48
    }

    Component {
        id: menuPersonalizar
        Column {
            width: parent ? parent.width : 300
            spacing: 14
            Text {
                text: "PERSONALIZAR"
                color: barra.c.primary
                font.pixelSize: 11
                font.bold: true
                font.letterSpacing: 3
            }
            FilaInterruptor {
                titulo: "Sección +18"
                detalle: "Muestra la pestaña +18, aparte de las demás. Para entrar pide la contraseña del equipo."
                encendido: barra.wh.seccion18
                onCambiar: { barra.raiz.ponerSeccion18(!encendido); barra.raiz.desplegable = "" }
            }
            FilaInterruptor {
                titulo: "Difuminar al grabar o compartir pantalla"
                detalle: "Mientras grabas o compartes la pantalla, lo +18 sale siempre difuminado y no se usa de fondo. Apagado, queda el difuminado normal de Filtros."
                encendido: barra.wh.difuminarExpuesto
                onCambiar: barra.wh.difuminarExpuesto = !encendido
            }
        }
    }

    // Fila de Personalizar: título, explicación y un interruptor a la derecha
    component FilaInterruptor: Item {
        id: fila
        property string titulo: ""
        property string detalle: ""
        property bool encendido: false
        signal cambiar()
        width: parent ? parent.width : 300
        height: Math.max(colInt.implicitHeight, 26)
        Column {
            id: colInt
            anchors.left: parent.left
            anchors.right: interruptor.left
            anchors.rightMargin: 14
            spacing: 3
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: fila.titulo
                color: barra.c.surfaceText
                font.pixelSize: 14
                font.bold: true
            }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: fila.detalle
                color: barra.c.surfaceText
                opacity: 0.7
                font.pixelSize: 12
            }
        }
        Rectangle {
            id: interruptor
            anchors.right: parent.right
            anchors.top: parent.top
            width: 46
            height: 26
            radius: 13
            color: fila.encendido ? barra.c.primary : barra.raiz.conAlfa(barra.c.surfaceText, 0.2)
            Behavior on color { ColorAnimation { duration: barra.raiz.dur(150) } }
            Rectangle {
                width: 20
                height: 20
                radius: 10
                y: 3
                x: fila.encendido ? 23 : 3
                color: fila.encendido ? barra.c.primaryText : barra.c.surface
                Behavior on x { NumberAnimation { duration: barra.raiz.dur(150); easing.type: Easing.OutCubic } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: fila.cambiar()
            }
        }
    }
}
