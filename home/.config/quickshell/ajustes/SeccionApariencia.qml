import QtQuick
import Quickshell
import Quickshell.Io

// Apariencia → Colores. Se elige un borrador (modo, estilo, contraste) con vista previa calculada por matugen
// sin aplicar nada (--dry-run, colores-matugen.sh); "Aplicar colores" lo guarda y colores-aplicar.sh lo pone en
// todo el escritorio (recarga la barra y los paneles un instante). Ventanas, cursor y animaciones los pinta el
// catálogo debajo.
Column {
    id: c

    property var raiz
    spacing: 8

    readonly property var tema: c.raiz.tema
    // Los colores de matugen llegan como texto "#rrggbb": raiz.alfa() espera un color de Qt (con .r .g .b)
    function ah(hex, a) {
        var h = String(hex || "#000000").replace("#", "")
        return Qt.rgba(parseInt(h.substr(0, 2), 16) / 255, parseInt(h.substr(2, 2), 16) / 255, parseInt(h.substr(4, 2), 16) / 255, a)
    }
    readonly property var estilos: [
        { v: "scheme-fidelity", t: "Fiel", a: "Respeta los colores del fondo" },
        { v: "scheme-tonal-spot", t: "Tonal", a: "Suave, el de Android" },
        { v: "scheme-content", t: "Contenido", a: "Como Fiel, con más variedad" },
        { v: "scheme-vibrant", t: "Vibrante", a: "Colores intensos" },
        { v: "scheme-expressive", t: "Expresivo", a: "Mezcla tonos lejanos" },
        { v: "scheme-fruit-salad", t: "Macedonia", a: "Tonos vecinos alegres" },
        { v: "scheme-rainbow", t: "Arcoíris", a: "Acentos de colores, fondo gris" },
        { v: "scheme-neutral", t: "Neutro", a: "Casi sin color" },
        { v: "scheme-monochrome", t: "Monocromo", a: "Blanco, negro y grises" }
    ]

    // ----- Guardado y borrador -----
    readonly property string gModo: c.raiz.valor("colores.modo")
    readonly property string gEstilo: c.raiz.valor("colores.esquema")
    readonly property real gContraste: c.raiz.valor("colores.contraste")
    property string bModo: gModo
    property string bEstilo: gEstilo
    property real bContraste: gContraste
    readonly property bool pendiente: bModo !== gModo || bEstilo !== gEstilo || bContraste !== gContraste
    // Si lo guardado cambia (deshacer, restablecer) y no había nada a medias, el borrador lo sigue
    property var ultimo: [gModo, gEstilo, gContraste]
    function seguirGuardado() {
        var u = c.ultimo
        if (!u) { c.ultimo = [c.gModo, c.gEstilo, c.gContraste]; return }
        if (c.bModo === u[0] && c.bEstilo === u[1] && c.bContraste === u[2]) {
            c.bModo = c.gModo; c.bEstilo = c.gEstilo; c.bContraste = c.gContraste
        }
        c.ultimo = [c.gModo, c.gEstilo, c.gContraste]
    }
    onGModoChanged: seguirGuardado()
    onGEstiloChanged: seguirGuardado()
    onGContrasteChanged: seguirGuardado()

    function aplicarBorrador() {
        var cambios = { "colores.modo": c.bModo, "colores.esquema": c.bEstilo, "colores.contraste": c.bContraste }
        var est = c.estilos.find(x => x.v === c.bEstilo)
        c.raiz.aplicar(cambios, "Colores: " + (c.bModo === "light" ? "claro" : "oscuro") + ", " + (est ? est.t : c.bEstilo)
                       + (c.bContraste !== 0 ? ", contraste " + c.textoContraste(c.bContraste) : ""))
    }
    function descartar() { c.bModo = c.gModo; c.bEstilo = c.gEstilo; c.bContraste = c.gContraste }
    function textoContraste(v) { return v === 0 ? "normal" : (v > 0 ? "+" : "") + v }

    // ----- Paletas: una tanda de matugen --dry-run por modo + contraste (9 estilos en paralelo) -----
    property var paletas: ({})          // "modo|contraste" -> { estilo: {surface, on_surface, …} }
    property string imagen: ""
    readonly property string claveActual: c.bModo + "|" + c.bContraste
    readonly property var actuales: c.paletas[c.claveActual] || null
    readonly property var previa: c.actuales ? c.actuales[c.bEstilo] || null : null

    FileView {
        path: Quickshell.env("HOME") + "/.cache/wallpaper-imagen"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            var r = text().trim()
            if (r !== c.imagen) { c.imagen = r; c.paletas = ({}); calcular.restart() }
        }
    }
    onClaveActualChanged: calcular.restart()
    Timer {
        id: calcular
        interval: 200
        onTriggered: {
            if (c.imagen === "" || c.paletas[c.claveActual]) return
            if (pPaletas.running) { calcular.restart(); return }
            pPaletas.clave = c.claveActual
            pPaletas.modo = c.bModo
            pPaletas.contraste = c.bContraste
            pPaletas.running = true
        }
    }
    Process {
        id: pPaletas
        property string clave: ""
        property string modo: "dark"
        property real contraste: 0
        // Imagen y valores van como argumentos ($1…), nunca dentro del texto del guion
        command: ["bash", "-c", `img="$1"; m="$2"; k="$3"; shift 3
            for e in "$@"; do
              ( COLORES_ESQUEMA="$e" COLORES_MODO="$m" COLORES_CONTRASTE="$k" "$HOME/.local/bin/colores-matugen.sh" "$img" --dry-run --json hex 2>/dev/null \
                | jq -c --arg e "$e" \'{e: $e, c: (.colors | with_entries(.value = .value.default.color))}\' ) &
            done; wait`, "paletas", c.imagen, pPaletas.modo, String(pPaletas.contraste)].concat(c.estilos.map(x => x.v))
        stdout: StdioCollector {
            onStreamFinished: {
                var r = {}
                text.split("\n").forEach(l => { try { var o = JSON.parse(l); r[o.e] = o.c } catch (e) {} })
                if (Object.keys(r).length === 0) return
                var copia = Object.assign({}, c.paletas)
                copia[pPaletas.clave] = r
                c.paletas = copia
            }
        }
        onRunningChanged: if (!running && !c.paletas[c.claveActual]) calcular.restart()
    }

    // ===== Modo =====
    Etiqueta { s: c.raiz; tema: c.tema; texto: "Colores" }
    Ancla {
        raiz: c.raiz
        opId: "colores.modo"
        FilaSimple {
            raiz: c.raiz
            t: "Modo"
            a: "Claro también cambia las apps GTK y Qt, la terminal y la pantalla de inicio de sesión."
            Row {
                spacing: 6
                Repeater {
                    model: [{ v: "dark", t: "Oscuro" }, { v: "light", t: "Claro" }]
                    delegate: Chip {
                        required property var modelData
                        s: c.raiz; tema: c.tema
                        texto: modelData.t
                        elegido: c.bModo === modelData.v
                        onClic: c.bModo = modelData.v
                    }
                }
            }
        }
    }

    // ===== Estilo: una tarjeta por esquema con su paleta =====
    Ancla {
        raiz: c.raiz
        opId: "colores.esquema"
        Column {
            width: parent.width
            spacing: 8
            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: "Estilo"
                font.family: c.raiz.fuente
                font.pixelSize: 13
                color: c.tema.surfaceText
            }
            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: "Cómo convierte matugen el fondo en colores. Las muestras son de tu fondo actual."
                font.family: c.raiz.fuente
                font.pixelSize: 10
                color: c.raiz.alfa(c.tema.surfaceText, 0.62)
            }
            Grid {
                id: rejilla
                width: parent.width
                columns: Math.max(1, Math.min(3, Math.floor((width + 8) / 168)))   // 9 estilos: 3 × 3
                spacing: 8
                readonly property real anchoTarjeta: (width - (columns - 1) * spacing) / columns
                Repeater {
                    model: c.estilos
                    delegate: Rectangle {
                        id: tarjeta
                        required property var modelData
                        readonly property var p: c.actuales ? c.actuales[modelData.v] || null : null
                        readonly property bool elegida: c.bEstilo === modelData.v
                        width: rejilla.anchoTarjeta
                        height: 92
                        radius: 14
                        color: p ? p.surface : c.raiz.alfa(c.tema.surfaceText, 0.06)
                        border.width: elegida ? 2.5 : 1
                        border.color: elegida ? c.tema.primary : c.raiz.alfa(c.tema.surfaceText, maTarjeta.containsMouse ? 0.4 : 0.15)
                        Behavior on color { ColorAnimation { duration: 150 } }
                        Row {
                            x: 12; y: 12
                            spacing: 5
                            Repeater {
                                model: ["primary", "secondary", "tertiary", "primary_container"]
                                delegate: Rectangle {
                                    required property string modelData
                                    width: 18; height: 18; radius: 9
                                    color: tarjeta.p ? tarjeta.p[modelData] : c.raiz.alfa(c.tema.surfaceText, 0.12)
                                    border.width: 1
                                    border.color: tarjeta.p ? c.ah(tarjeta.p.on_surface, 0.15) : "transparent"
                                }
                            }
                        }
                        Text {
                            x: 12
                            y: 40
                            width: parent.width - 24
                            elide: Text.ElideRight
                            text: tarjeta.modelData.t
                            font.family: c.raiz.fuente
                            font.pixelSize: 13
                            font.bold: tarjeta.elegida
                            color: tarjeta.p ? tarjeta.p.on_surface : c.tema.surfaceText
                        }
                        Text {
                            x: 12
                            y: 60
                            width: parent.width - 24
                            elide: Text.ElideRight
                            text: tarjeta.modelData.a
                            font.family: c.raiz.fuente
                            font.pixelSize: 10
                            color: (tarjeta.p ? c.ah(tarjeta.p.on_surface, 0.65) : c.raiz.alfa(c.tema.surfaceText, 0.65))
                        }
                        MouseArea {
                            id: maTarjeta
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: c.bEstilo = tarjeta.modelData.v
                        }
                    }
                }
            }
        }
    }

    // ===== Contraste =====
    Ancla {
        raiz: c.raiz
        opId: "colores.contraste"
        FilaSimple {
            raiz: c.raiz
            t: "Contraste"
            a: "Más contraste separa mejor el texto del fondo."
            Item {
                width: 270
                height: 24
                Deslizador {
                    id: barraContraste
                    anchors.left: parent.left
                    anchors.right: numContraste.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    tema: c.tema
                    conRueda: false
                    valor: (c.bContraste + 1) / 2
                    onSoltado: v => c.bContraste = Math.round((v * 2 - 1) * 4) / 4      // pasos de 0,25
                }
                Text {
                    id: numContraste
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 58
                    horizontalAlignment: Text.AlignRight
                    elide: Text.ElideRight
                    text: c.textoContraste(barraContraste.arrastrando ? Math.round((barraContraste.vista * 2 - 1) * 4) / 4 : c.bContraste)
                    font.family: c.raiz.fuente
                    font.pixelSize: 11
                    color: c.tema.surfaceText
                }
            }
        }
    }

    // ===== Vista previa: maqueta de la barra y de un panel con los colores del borrador =====
    Rectangle {
        id: previa
        readonly property var p: c.previa
        width: parent.width
        height: 168
        radius: 14
        color: p ? p.surface_dim || p.surface : c.raiz.alfa(c.tema.surfaceText, 0.05)
        border.width: 1
        border.color: c.raiz.alfa(c.tema.surfaceText, 0.15)
        clip: true
        Behavior on color { ColorAnimation { duration: 150 } }

        Text {
            visible: !previa.p
            anchors.centerIn: parent
            width: parent.width - 40
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: c.imagen === "" ? "No se encontró la imagen del fondo actual." : "Calculando colores…"
            font.family: c.raiz.fuente
            font.pixelSize: 12
            color: c.raiz.alfa(c.tema.surfaceText, 0.6)
        }

        Item {
            visible: !!previa.p
            anchors.fill: parent
            anchors.margins: 14
            // Barra: tres islas
            Row {
                id: islas
                width: parent.width
                spacing: 8
                Repeater {
                    model: [{ t: "1  2  3   Firefox", w: 0.38 }, { t: "12:30  mié 3 dic", w: 0.3 }, { t: "󰖩  󰕾  󰁹 80 %", w: 0.3 }]
                    delegate: Rectangle {
                        required property var modelData
                        width: (islas.width - 16) * modelData.w
                        height: 28
                        radius: 14
                        color: previa.p ? previa.p.surface : "transparent"
                        border.width: 1
                        border.color: previa.p ? c.ah(previa.p.primary, 0.35) : "transparent"
                        Text {
                            anchors.centerIn: parent
                            width: parent.width - 20
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            text: modelData.t
                            font.family: c.raiz.fuente
                            font.pixelSize: 11
                            color: previa.p ? previa.p.on_surface : "transparent"
                        }
                    }
                }
            }
            // Panel
            Rectangle {
                anchors.top: islas.bottom
                anchors.topMargin: 10
                anchors.right: parent.right
                width: parent.width * 0.62
                height: parent.height - islas.height - 10
                radius: 18
                color: previa.p ? previa.p.surface : "transparent"
                border.width: 1
                border.color: previa.p ? c.ah(previa.p.primary, 0.5) : "transparent"
                Column {
                    x: 14; y: 12
                    width: parent.width - 28
                    spacing: 8
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: "Panel de estado"
                        font.family: c.raiz.fuente
                        font.pixelSize: 13
                        font.bold: true
                        color: previa.p ? previa.p.on_surface : "transparent"
                    }
                    Row {
                        spacing: 6
                        Rectangle {
                            width: chipA.implicitWidth + 20; height: 26; radius: 13
                            color: previa.p ? previa.p.primary : "transparent"
                            Text { id: chipA; anchors.centerIn: parent; text: "Equilibrado"; font.family: c.raiz.fuente; font.pixelSize: 11
                                   color: previa.p ? previa.p.on_primary : "transparent" }
                        }
                        Rectangle {
                            width: chipB.implicitWidth + 20; height: 26; radius: 13
                            color: previa.p ? c.ah(previa.p.primary, 0.12) : "transparent"
                            Text { id: chipB; anchors.centerIn: parent; text: "Ahorro"; font.family: c.raiz.fuente; font.pixelSize: 11
                                   color: previa.p ? previa.p.on_surface : "transparent" }
                        }
                    }
                    Rectangle {
                        width: parent.width; height: 8; radius: 4
                        color: previa.p ? c.ah(previa.p.on_surface, 0.12) : "transparent"
                        Rectangle { width: parent.width * 0.6; height: parent.height; radius: 4; color: previa.p ? previa.p.primary : "transparent" }
                    }
                }
            }
            // Dos tarjetas de acento a la izquierda
            Column {
                anchors.top: islas.bottom
                anchors.topMargin: 10
                anchors.left: parent.left
                width: parent.width * 0.38 - 10
                spacing: 8
                Repeater {
                    model: [["secondary", "Secundario"], ["tertiary", "Terciario"]]
                    delegate: Rectangle {
                        required property var modelData
                        width: parent.width; height: 40; radius: 12
                        color: previa.p ? c.ah(previa.p[modelData[0]], 0.18) : "transparent"
                        Rectangle { x: 10; anchors.verticalCenter: parent.verticalCenter; width: 18; height: 18; radius: 9
                                    color: previa.p ? previa.p[modelData[0]] : "transparent" }
                        Text {
                            x: 36; anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 46
                            elide: Text.ElideRight
                            text: modelData[1]
                            font.family: c.raiz.fuente
                            font.pixelSize: 11
                            color: previa.p ? previa.p.on_surface : "transparent"
                        }
                    }
                }
            }
        }
    }

    // ===== Aplicar =====
    Item {
        width: parent.width
        height: Math.max(estadoTexto.implicitHeight, botones.height)
        Text {
            id: estadoTexto
            anchors.left: parent.left
            anchors.right: botones.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            wrapMode: Text.Wrap
            text: c.raiz.coloresAplicando ? "Aplicando colores… la barra y los paneles se recargan un instante."
                : c.pendiente ? "Aún no se ha aplicado. Al aplicar, la barra y los paneles se recargan un instante."
                : "Estos son los colores que tienes ahora."
            font.family: c.raiz.fuente
            font.pixelSize: 11
            color: c.raiz.alfa(c.tema.surfaceText, 0.65)
        }
        Row {
            id: botones
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            BotonTexto {
                visible: c.pendiente
                tema: c.tema
                fuente: c.raiz.fuente
                texto: "Descartar"
                onClic: c.descartar()
            }
            BotonTexto {
                visible: c.pendiente
                tema: c.tema
                fuente: c.raiz.fuente
                lleno: true
                texto: "Aplicar colores"
                onClic: c.aplicarBorrador()
            }
        }
    }
}
