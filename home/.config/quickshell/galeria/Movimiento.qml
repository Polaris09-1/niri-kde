import Quickshell
import Quickshell.Io
import QtQuick
import QtMultimedia
import Qt.labs.folderlistmodel

// Pestaña «En movimiento» de la galería: fondos animados (mp4) de MotionBGS. La web no tiene API: todo pasa por
// ~/.local/bin/motionbgs.py (solo https a motionbgs.com, límite de consultas). Al pasar el cursor, la vista grande
// reproduce el vídeo corto de muestra. Descarga en HD a ~/Pictures/wallpapers/motionbgs/ (sale en Mis fondos);
// los de celular, a ~/Pictures/wallpapers/celular/ y nunca se aplican. Escritorio/Celular es el mismo interruptor
// que en Wallhaven y Mis fondos.
Item {
    id: mv
    required property var raiz          // el root de shell.qml
    required property var c             // colores que se muestran
    property bool activa: false
    readonly property bool celular: raiz.celular
    readonly property real u: raiz.u
    readonly property string script: Quickshell.env("HOME") + "/.local/bin/motionbgs.py"

    // ===== Vista: buscar | favoritos | descargados =====
    property string modo: "buscar"
    function cambiarModo(m) { mv.modo = m; mv.buscar() }
    readonly property var nombresModo: ({ buscar: "Buscar", favoritos: "★ Favoritos", descargados: "Descargados" })

    // ===== Favoritos (solo sus datos) =====
    property var favs: ({})
    FileView {
        path: Quickshell.env("HOME") + "/.local/state/galeria/motionbgs-favoritos.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { try { mv.favs = JSON.parse(text() || "{}") } catch (e) { mv.favs = ({}) } }
        onLoadFailed: mv.favs = ({})
    }
    function esFav(i) { return !!(i && mv.favs[i]) }
    property var colaFav: []
    function alternarFav(i) {
        if (!i) return
        var si = !mv.esFav(i)
        var f = Object.assign({}, mv.favs)
        if (si) f[i] = true; else delete f[i]
        mv.favs = f
        mv.colaFav = mv.colaFav.concat([[i, si ? "si" : "no"]])
        siguienteFav()
    }
    function siguienteFav() {
        if (pFav.running || mv.colaFav.length === 0) return
        var t = mv.colaFav[0]
        mv.colaFav = mv.colaFav.slice(1)
        pFav.command = [mv.script, "fav", t[0], t[1]]
        pFav.running = true
    }
    Process {
        id: pFav
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(text)
                    if (!d.ok) { mv.avisoError = true; mv.aviso = d.motivo || "No se pudo guardar el favorito."; quitarAviso.restart() }
                } catch (e) {}
            }
        }
        onExited: mv.siguienteFav()
    }

    // ===== Búsqueda =====
    readonly property var secciones: [
        { n: "Recientes", r: "/" }, { n: "4K", r: "/4k/" }, { n: "Anime", r: "/tag:anime/" },
        { n: "Juegos", r: "/tag:games/" }, { n: "Naturaleza", r: "/tag:nature/" }, { n: "Autos", r: "/tag:car/" },
        { n: "Espacio", r: "/tag:space/" }, { n: "Oscuros", r: "/tag:dark/" }, { n: "Cyberpunk", r: "/tag:cyberpunk/" }
    ]
    property string texto: ""
    property string ruta: "/"               // sección o etiqueta elegida
    property string etiqueta: ""            // nombre de la etiqueta (si se buscó por una)
    property string rutaActual: ""          // la que devolvió la web (para las páginas siguientes)
    property int pagina: 0
    property int ultima: 0
    property bool buscando: false
    property bool cargandoMas: false
    property string error: ""
    property bool yaBusco: false
    property int gen: 0
    property var datos: []
    property int cambios: 0
    ListModel { id: modelo }

    property int seleccion: -1
    property int sobre: -1
    readonly property int mostrado: sobre >= 0 ? sobre : seleccion
    readonly property var item: { mv.cambios; return mostrado >= 0 && mostrado < datos.length ? datos[mostrado] : null }
    readonly property var elegido: { mv.cambios; return seleccion >= 0 && seleccion < datos.length ? datos[seleccion] : null }
    readonly property string vistaRuta: item ? (item.grande || item.mini || "") : ""
    property var previas: ({})              // id -> {video, etiquetas, calidades, titulo}

    function activar() { if (!mv.yaBusco) mv.buscar() }
    onCelularChanged: if (mv.yaBusco) { esperaBuscar.interval = 250; esperaBuscar.restart() }
    // Descargados es por grupo: al cambiar de destino se vuelve a pedir (aunque la forma sea la misma)
    readonly property string grupo: raiz.formato
    onGrupoChanged: if (mv.yaBusco && mv.modo === "descargados") { esperaBuscar.interval = 250; esperaBuscar.restart() }

    function elegirSeccion(r) {
        campo.text = ""
        mv.texto = ""
        mv.etiqueta = ""
        mv.ruta = r
        mv.modo = "buscar"
        mv.buscar()
    }
    function cambiarTexto(t) {
        mv.modo = "buscar"
        mv.etiqueta = ""
        mv.texto = t
        if (t.trim() === "") mv.ruta = "/"
        esperaBuscar.interval = 700; esperaBuscar.restart()
    }
    function buscarEtiqueta(e) {
        mv.cerrarGrande()
        mv.modo = "buscar"
        campo.text = e.nombre
        mv.texto = ""
        mv.etiqueta = e.nombre
        mv.ruta = "/tag:" + e.slug + "/"
        mv.buscar()
    }
    Timer { id: esperaBuscar; interval: 700; onTriggered: mv.buscar() }

    function peticion(pag) {
        var conTexto = mv.texto.trim() !== "" && mv.etiqueta === ""
        return JSON.stringify({ q: pag === 1 && conTexto ? mv.texto : "",
                                ruta: pag > 1 ? mv.rutaActual : (conTexto ? "" : mv.ruta),
                                pagina: pag, formato: mv.celular ? "celular" : "escritorio" })
    }
    function buscar() {
        esperaBuscar.stop()
        mv.yaBusco = true
        mv.gen++
        mv.error = ""
        mv.buscando = true
        mv.cargandoMas = false
        mv.datos = []
        modelo.clear()
        mv.seleccion = -1
        mv.sobre = -1
        mv.cambios++
        mv.pagina = 0
        mv.rutaActual = ""
        cuadricula.contentY = 0
        lanzar(1)
    }
    function cargarMas() {
        if (mv.buscando || mv.cargandoMas || mv.pagina < 1 || mv.pagina >= mv.ultima || mv.error !== "") return
        if (mv.rutaActual === "") return
        mv.cargandoMas = true
        lanzar(mv.pagina + 1)
    }
    property var pendiente: null
    function lanzar(pag) {
        var cmd = mv.modo === "buscar" ? [mv.script, "buscar", mv.peticion(pag)]
                : [mv.script, "lista", JSON.stringify({ tipo: mv.modo, formato: mv.celular ? "celular" : "escritorio", grupo: mv.raiz.formato })]
        mv.pendiente = { gen: mv.gen, cmd: cmd }
        if (pBuscar.running) pBuscar.running = false
        else arrancarPendiente()
    }
    function arrancarPendiente() {
        if (!mv.pendiente) return
        pBuscar.gen = mv.pendiente.gen
        pBuscar.command = mv.pendiente.cmd
        mv.pendiente = null
        pBuscar.running = true
    }
    Process {
        id: pBuscar
        property int gen: -1
        onRunningChanged: {
            if (running) return
            if (pBuscar.gen === mv.gen) { mv.buscando = false; mv.cargandoMas = false }
            mv.arrancarPendiente()
        }
        stdout: SplitParser {
            onRead: linea => {
                if (pBuscar.gen !== mv.gen) return
                var d
                try { d = JSON.parse(linea) } catch (e) { return }
                if (d.tipo === "resultados") {
                    mv.pagina = d.pagina
                    mv.ultima = d.ultima
                    if (d.pagina === 1) mv.rutaActual = d.ruta || ""
                    var l = mv.datos.slice()
                    var vistos = {}
                    for (var j = 0; j < l.length; j++) vistos[l[j].id] = true
                    for (var i = 0; i < d.items.length; i++) {
                        if (vistos[d.items[i].id]) continue
                        l.push(d.items[i])
                        modelo.append({ wid: d.items[i].id, mini: "", calidad: d.items[i].calidad || "" })
                    }
                    mv.datos = l
                    mv.buscando = false
                    mv.cambios++
                } else if (d.tipo === "mini") {
                    for (var k = 0; k < mv.datos.length; k++) {
                        if (mv.datos[k].id !== d.id) continue
                        if (d.mini) { mv.datos[k].mini = d.mini; modelo.setProperty(k, "mini", "file://" + d.mini) }
                        if (d.grande) mv.datos[k].grande = d.grande
                        mv.cambios++
                        break
                    }
                } else if (d.tipo === "error") {
                    mv.error = d.motivo || "No se pudo leer MotionBGS."
                    mv.buscando = false
                    mv.cargandoMas = false
                }
            }
        }
    }

    // ----- Vídeo de muestra + etiquetas (al pasar el cursor o elegir) -----
    onItemChanged: esperaPrevia.restart()
    Timer {
        id: esperaPrevia
        interval: 300
        onTriggered: {
            var it = mv.item
            if (!it || mv.previas[it.id]) return
            if (pPrevia.running) { restart(); return }
            pPrevia.wid = it.id
            pPrevia.command = [mv.script, "previa", it.id]
            pPrevia.running = true
        }
    }
    Process {
        id: pPrevia
        property string wid: ""
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(text)
                    if (!d.ok) return
                    var p = Object.assign({}, mv.previas)
                    p[pPrevia.wid] = d
                    mv.previas = p
                } catch (e) {}
            }
        }
    }
    function previaDe(it) { return it ? mv.previas[it.id] || null : null }

    // ===== Descarga =====
    property string descargando: ""
    property bool aplicarAlTerminar: false
    property point puntoAplicar: Qt.point(-1, -1)
    property string aviso: ""
    property bool avisoError: false
    Timer { id: quitarAviso; interval: 4000; onTriggered: mv.aviso = "" }

    readonly property string carpetaCelular: Quickshell.env("HOME") + "/Pictures/wallpapers/celular"
    property var celulares: ({})            // slug -> ruta (celular/motionbgs-<slug>.mp4)
    property var extraCel: ({})
    property int versionCel: 0
    FolderListModel {
        id: celModelo
        folder: "file://" + mv.carpetaCelular
        nameFilters: ["motionbgs-*.mp4"]
        showDirs: false
        onCountChanged: mv.leerCelulares()
        onStatusChanged: mv.leerCelulares()
    }
    function leerCelulares() {
        var d = {}
        for (var j = 0; j < celModelo.count; j++) {
            var r = celModelo.get(j, "filePath")
            var m = /motionbgs-([a-z0-9-]+)\.mp4$/.exec(r)
            if (m) d[m[1]] = r
        }
        for (var k in mv.extraCel) if (!d[k]) d[k] = mv.extraCel[k]
        mv.celulares = d
        mv.versionCel++
    }
    function slugDe(i) { return i.indexOf("m.") === 0 ? i.slice(2) : i }
    function descargado(i) {
        mv.raiz.versionMb; mv.versionCel; mv.raiz.versionMon
        if (!i) return ""
        // Cualquiera de los dos puede estar también en monitores/ (grupo Monitores)
        return (i.indexOf("m.") === 0 ? (mv.celulares[mv.slugDe(i)] || "") : (mv.raiz.descargadosMb[i] || ""))
               || mv.raiz.descargadosMonMb[mv.slugDe(i)] || ""
    }
    function descargar(aplicar, x, y) {
        var it = mv.elegido
        if (!it || mv.descargando !== "") return
        if (!mv.raiz.puedeAplicar(it.movil ? 9 : 16, it.movil ? 16 : 9)) aplicar = false     // Celular: solo se guarda
        var ya = mv.descargado(it.id)
        if (ya) {
            if (aplicar) mv.raiz.aplicar(ya, x, y)
            return
        }
        mv.aplicarAlTerminar = aplicar
        mv.puntoAplicar = Qt.point(x, y)
        mv.aviso = ""
        mv.descargando = it.id
        // Al grupo del destino elegido (Escritorio · Monitores · Celular), sin preguntar
        pDescarga.command = [mv.script, "descargar", it.id, mv.raiz.formato]
        pDescarga.running = true
    }
    Process {
        id: pDescarga
        stdout: StdioCollector {
            onStreamFinished: {
                var d = null
                try { d = JSON.parse(text) } catch (e) {}
                var id = mv.descargando
                mv.descargando = ""
                if (!d || !d.ok) {
                    mv.avisoError = true
                    mv.aviso = d && d.motivo ? d.motivo : "No se pudo descargar."
                    return
                }
                if (mv.raiz.grupoDe(d.ruta) === "monitores") {
                    mv.raiz.refrescarMonitores(d.ruta)
                    if (mv.aplicarAlTerminar) { mv.raiz.aplicar(d.ruta, mv.puntoAplicar.x, mv.puntoAplicar.y); return }
                    mv.avisoError = false
                    mv.aviso = d.ya ? "Ya estaba en Mis fondos → Monitores" : "Guardado en Mis fondos → Monitores"
                    quitarAviso.restart()
                    return
                }
                if (d.celular) {
                    mv.raiz.refrescarCelular()
                    var e = Object.assign({}, mv.extraCel)
                    e[mv.slugDe(id)] = d.ruta
                    mv.extraCel = e
                    celModelo.folder = "file:///nonexistent/galeria"      // nunca "": listaría la carpeta de arranque
                    celModelo.folder = "file://" + mv.carpetaCelular
                    mv.leerCelulares()
                    if (mv.aplicarAlTerminar) { mv.raiz.aplicar(d.ruta, mv.puntoAplicar.x, mv.puntoAplicar.y); return }
                    mv.avisoError = false
                    mv.aviso = "Guardado en Imágenes → wallpapers → celular"
                    quitarAviso.restart()
                    return
                }
                mv.raiz.refrescarMotion(id, d.ruta)
                if (mv.aplicarAlTerminar) {
                    mv.raiz.aplicar(d.ruta, mv.puntoAplicar.x, mv.puntoAplicar.y)
                } else {
                    mv.avisoError = false
                    mv.aviso = "Guardado en Mis fondos"
                    quitarAviso.restart()
                }
            }
        }
        onRunningChanged: if (!running && mv.descargando !== "") {
            mv.descargando = ""
            mv.avisoError = true
            mv.aviso = "La descarga se cortó."
        }
    }

    // ----- Teclado -----
    function tecla(ev) {
        var cols = Math.max(1, Math.floor(cuadricula.width / cuadricula.cellWidth))
        var n = mv.datos.length
        var paso = 0
        if (ev.key === Qt.Key_Left) paso = -1
        else if (ev.key === Qt.Key_Right) paso = 1
        else if (ev.key === Qt.Key_Up) paso = -cols
        else if (ev.key === Qt.Key_Down) paso = cols
        if (paso !== 0) {
            if (n > 0) {
                mv.sobre = -1
                mv.seleccion = mv.seleccion < 0 ? 0 : Math.max(0, Math.min(n - 1, mv.seleccion + paso))
                cuadricula.positionViewAtIndex(mv.seleccion, GridView.Contain)
            }
            ev.accepted = true
            return true
        }
        if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
            if (mv.elegido) {
                var p = vista.mapToItem(mv.raiz.escenaItem, vista.width / 2, vista.height / 2)
                mv.descargar(true, p.x, p.y)
            }
            ev.accepted = true
            return true
        }
        if (!mv.celular && ev.text && ev.text.length === 1 && ev.text >= " " && !(ev.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
            campo.forceActiveFocus()
            if (ev.text !== "/") campo.insert(campo.cursorPosition, ev.text)
            ev.accepted = true
            return true
        }
        return false
    }
    property int sobrePedido: -1
    Timer { id: esperaSobre; interval: 140; onTriggered: mv.sobre = mv.sobrePedido }
    function pedirSobre(i) { mv.sobrePedido = i; esperaSobre.restart() }
    function ponerTexto(t) { campo.text = t; mv.cambiarTexto(t) }

    // =================== Interfaz ===================
    component Chip: Rectangle {
        id: chip
        property string texto: ""
        property bool activo: false
        signal elegir()
        width: textoChip.width + 24
        height: 30
        radius: 15
        color: activo ? mv.c.primary : mv.raiz.conAlfa(mv.c.surface, zona.containsMouse ? 0.9 : 0.7)
        border.color: mv.raiz.conAlfa(mv.c.primary, activo ? 1 : 0.5)
        Behavior on color { ColorAnimation { duration: 150 } }
        Text {
            id: textoChip
            anchors.centerIn: parent
            text: chip.texto
            color: chip.activo ? mv.c.primaryText : mv.c.surfaceText
            font.pixelSize: 12
            font.bold: chip.activo
        }
        MouseArea { id: zona; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: chip.elegir() }
    }
    component Boton: Rectangle {
        id: bt
        property string texto: ""
        property bool principal: false
        property bool habilitado: true
        signal pulsado(real x, real y)
        width: Math.min(textoBt.implicitWidth + 36, 300 * mv.u)
        height: 40
        radius: 20
        opacity: habilitado ? 1 : 0.5
        color: principal ? mv.c.primary : mv.raiz.conAlfa(mv.c.surface, zonaBt.containsMouse && habilitado ? 0.95 : 0.75)
        border.color: mv.raiz.conAlfa(mv.c.primary, principal ? 1 : 0.6)
        Behavior on color { ColorAnimation { duration: 150 } }
        Text {
            id: textoBt
            anchors.centerIn: parent
            width: parent.width - 24
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: bt.texto
            color: bt.principal ? mv.c.primaryText : mv.c.surfaceText
            font.pixelSize: 13
            font.bold: true
        }
        MouseArea {
            id: zonaBt
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: bt.habilitado ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: mouse => {
                if (!bt.habilitado) return
                var p = zonaBt.mapToItem(mv.raiz.escenaItem, mouse.x, mouse.y)
                bt.pulsado(p.x, p.y)
            }
        }
    }

    // ----- Contenido del desplegable «Filtros» (lo muestra la barra de arriba) -----
    readonly property int numFiltros: (mv.modo !== "buscar" ? 1 : 0) + (mv.raiz.formato !== "escritorio" ? 1 : 0)
        + (mv.modo === "buscar" && mv.texto.trim() === "" && mv.etiqueta === "" && mv.ruta !== "/" ? 1 : 0)
    function cerrarMenu() { mv.raiz.desplegable = "" }
    component Seccion: Column {
        property string titulo: ""
        default property alias chips: flujo.data
        width: parent ? parent.width : 300
        spacing: 8
        Text {
            text: parent.titulo
            color: mv.c.primary
            font.pixelSize: 11
            font.bold: true
            font.letterSpacing: 2
        }
        Flow { id: flujo; width: parent.width; spacing: 6 }
    }
    property Component menuFiltros: Component {
        Column {
            width: parent ? parent.width : 380
            spacing: 16
            Seccion {
                titulo: "MOSTRAR"
                Repeater {
                    model: [{ n: "Resultados", k: "buscar" }, { n: "★ Favoritos", k: "favoritos" }, { n: "Descargados", k: "descargados" }]
                    delegate: Chip {
                        required property var modelData
                        texto: modelData.n
                        activo: mv.modo === modelData.k
                        onElegir: { mv.cambiarModo(modelData.k); mv.cerrarMenu() }
                    }
                }
            }
            // A qué grupo va lo descargado (el mismo ajuste que los chips de Mis fondos y el chip del monitor)
            Seccion {
                titulo: "DESTINO"
                Repeater {
                    model: mv.raiz.formatos
                    delegate: Chip {
                        required property var modelData
                        texto: modelData.n
                        activo: mv.raiz.formato === modelData.k
                        onElegir: { mv.raiz.cambiarFormato(modelData.k); mv.cerrarMenu() }
                    }
                }
            }
            Seccion {
                visible: mv.modo === "buscar" && !mv.celular
                titulo: "SECCIÓN"
                Repeater {
                    model: mv.secciones
                    delegate: Chip {
                        required property var modelData
                        texto: modelData.n
                        activo: mv.texto.trim() === "" && mv.etiqueta === "" && mv.ruta === modelData.r
                        onElegir: { mv.elegirSeccion(modelData.r); mv.cerrarMenu() }
                    }
                }
            }
        }
    }

    Item {
        id: caja
        width: Math.min(mv.width - 80, 1760 * mv.u)
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: mv.raiz.bajoBarra + 4      // bajo la barra de arriba
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 96

        // Los filtros están en el desplegable «Filtros» de la barra de arriba (menuFiltros) y el buscador se cuelga
        // de su centro (raiz.huecoBuscador). «controles» queda vacío para no mover lo que se ancla a él.
        Item { id: controles; width: parent.width; height: 0 }

            Rectangle {
                id: buscador
                parent: mv.raiz.huecoBuscador
                anchors.fill: parent
                visible: mv.activa && parent !== null
                radius: 20
                opacity: mv.opacity * (mv.celular ? 0.5 : 1)
                color: mv.raiz.conAlfa(mv.c.surface, 0.85)
                border.color: mv.raiz.conAlfa(mv.c.primary, campo.activeFocus ? 1 : 0.5)
                border.width: campo.activeFocus ? 2 : 1
                Text {
                    id: lupa
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    text: "⌕"
                    color: mv.c.primary
                    font.pixelSize: 18
                    font.bold: true
                }
                TextInput {
                    id: campo
                    anchors.left: lupa.right
                    anchors.leftMargin: 10
                    anchors.right: borrar.left
                    anchors.rightMargin: mv.etiqueta !== "" ? textoEtq.width + 32 : 6
                    anchors.verticalCenter: parent.verticalCenter
                    enabled: !mv.celular
                    clip: true
                    color: mv.c.surfaceText
                    selectionColor: mv.c.primary
                    selectedTextColor: mv.c.primaryText
                    font.pixelSize: 14
                    maximumLength: 100
                    onTextEdited: mv.cambiarTexto(text)
                    Keys.onReturnPressed: { mv.buscar(); mv.raiz.soltarTeclado() }
                    Keys.onEnterPressed: { mv.buscar(); mv.raiz.soltarTeclado() }
                    Keys.onEscapePressed: mv.raiz.soltarTeclado()
                    Keys.onTabPressed: { mv.raiz.soltarTeclado(); mv.raiz.cambiarPestana(mv.raiz.siguientePestana(false)) }
                    Keys.onDownPressed: mv.raiz.soltarTeclado()
                    Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: campo.text === ""
                        elide: Text.ElideRight
                        text: mv.celular ? "En celular solo están los más recientes" : "Buscar fondos en movimiento (en inglés: naruto, rain…)"
                        color: mv.c.surfaceText
                        opacity: 0.5
                        font.pixelSize: 14
                    }
                }
                Text {
                    id: borrar
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    visible: campo.text !== ""
                    text: "✕"
                    color: mv.c.surfaceText
                    font.pixelSize: 13
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -8
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mv.elegirSeccion("/")
                    }
                }
                Rectangle {
                    visible: mv.etiqueta !== ""
                    anchors.right: borrar.left
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    width: textoEtq.width + 16; height: 22; radius: 11
                    color: mv.raiz.conAlfa(mv.c.primary, 0.2)
                    border.color: mv.c.primary
                    Text { id: textoEtq; anchors.centerIn: parent; text: "etiqueta"; color: mv.c.primary; font.pixelSize: 10; font.bold: true }
                }
            }


        // ----- Cuadrícula -----
        // ----- «N resultados ↻» (pequeño, sobre la cuadrícula): ↻ repite la búsqueda -----
        Row {
            visible: mv.yaBusco
            anchors.top: controles.bottom
            anchors.left: zonaRejilla.left
            anchors.leftMargin: 6
            height: 20
            spacing: 6
            z: 2
            Text {
                anchors.verticalCenter: parent.verticalCenter
                // MotionBGS no dice el total: los cargados, con «+» si hay más páginas
                text: mv.buscando ? "Buscando…"
                    : mv.datos.length + (mv.modo === "buscar" && mv.pagina < mv.ultima ? "+" : "") + (mv.datos.length === 1 ? " resultado" : " resultados")
                color: mv.c.surfaceText
                opacity: 0.6
                font.pixelSize: 11
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 20
                height: 20
                radius: 10
                color: zonaRecargarMv.containsMouse ? mv.raiz.conAlfa(mv.c.primary, 0.25) : "transparent"
                Text {
                    anchors.centerIn: parent
                    text: "↻"
                    color: zonaRecargarMv.containsMouse ? mv.c.primary : mv.c.surfaceText
                    opacity: zonaRecargarMv.containsMouse ? 1 : 0.6
                    font.pixelSize: 13
                    font.bold: true
                }
                MouseArea {
                    id: zonaRecargarMv
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: mv.buscar()
                }
            }
        }

        Item {
            id: zonaRejilla
            anchors.top: controles.bottom
            anchors.topMargin: 22
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            width: caja.width - panelVista.width - 36 * mv.u

            GridView {
                id: cuadricula
                anchors.fill: parent
                clip: true
                model: modelo
                readonly property int columnas: Math.max(2, Math.floor(width / ((mv.celular ? 165 : 250) * mv.u)))
                cellWidth: Math.floor(width / columnas)
                cellHeight: Math.round((cellWidth - 12) * (mv.celular ? 16 / 9 : 9 / 16)) + 12
                boundsBehavior: Flickable.StopAtBounds
                onAtYEndChanged: if (atYEnd && contentHeight > height) mv.cargarMas()
                onContentHeightChanged: if (contentHeight > 0 && contentHeight <= height) mv.cargarMas()

                delegate: Item {
                    id: celda
                    required property int index
                    required property string wid
                    required property string mini
                    required property string calidad
                    width: cuadricula.cellWidth
                    height: cuadricula.cellHeight
                    readonly property bool elegida: mv.seleccion === index
                    readonly property bool bajo: zonaCelda.containsMouse
                    readonly property bool ya: mv.descargado(wid) !== ""

                    Rectangle {
                        id: marco
                        anchors.fill: parent
                        anchors.margins: 6
                        radius: 14 * mv.u
                        color: mv.raiz.conAlfa(mv.c.surface, 0.6)
                        border.color: celda.elegida ? mv.c.primary : mv.raiz.conAlfa(mv.c.primary, celda.bajo ? 0.7 : 0.15)
                        border.width: celda.elegida ? 3 : 1.5
                        scale: celda.bajo ? 1.03 : 1
                        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Behavior on border.color { ColorAnimation { duration: 140 } }
                        Image {
                            id: foto
                            visible: false
                            asynchronous: true
                            mipmap: true
                            source: celda.mini
                            sourceSize.width: 320
                        }
                        Forma {
                            anchors.fill: parent
                            anchors.margins: marco.border.width
                            fuente: foto
                            radio: marco.radius - marco.border.width
                            relacion: foto.implicitHeight > 0 ? foto.implicitWidth / foto.implicitHeight : 16 / 9
                            opacity: foto.status === Image.Ready ? 1 : 0
                            visible: opacity > 0
                            Behavior on opacity { NumberAnimation { duration: 180 } }
                        }
                        // ▶ y calidad
                        Rectangle {
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.margins: 8
                            width: textoCal.width + 14; height: 20; radius: 10
                            color: mv.raiz.conAlfa(mv.c.surface, 0.85)
                            border.color: mv.c.primary
                            Text { id: textoCal; anchors.centerIn: parent; text: "▶" + (celda.calidad !== "" ? " " + celda.calidad : ""); color: mv.c.primary; font.pixelSize: 10; font.bold: true }
                        }
                        Rectangle {
                            visible: celda.ya
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.margins: 8
                            width: 22; height: 22; radius: 11
                            color: mv.c.primary
                            Text { anchors.centerIn: parent; text: "✓"; color: mv.c.primaryText; font.pixelSize: 12; font.bold: true }
                        }
                        Rectangle {
                            visible: mv.descargando === celda.wid
                            anchors.centerIn: parent
                            width: textoBajando.width + 20; height: 26; radius: 13
                            color: mv.raiz.conAlfa(mv.c.surface, 0.85)
                            Text { id: textoBajando; anchors.centerIn: parent; text: "Descargando…"; color: mv.c.primary; font.pixelSize: 11; font.bold: true }
                        }
                    }
                    MouseArea {
                        id: zonaCelda
                        anchors.fill: parent
                        anchors.margins: 6
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: mv.pedirSobre(containsMouse ? celda.index : -1)
                        onClicked: { mv.seleccion = celda.index; mv.sobre = -1; mv.raiz.soltarTeclado() }
                        onDoubleClicked: mouse => {
                            mv.seleccion = celda.index
                            var p = zonaCelda.mapToItem(mv.raiz.escenaItem, mouse.x, mouse.y)
                            mv.descargar(true, p.x, p.y)
                        }
                    }
                    Rectangle {
                        readonly property bool fav: mv.esFav(celda.wid)
                        visible: fav || celda.bajo || zonaEstrella.containsMouse
                        anchors.bottom: parent.bottom
                        anchors.right: parent.right
                        anchors.margins: 14
                        width: 28; height: 28; radius: 14
                        color: fav ? mv.c.primary : mv.raiz.conAlfa(mv.c.surface, zonaEstrella.containsMouse ? 0.95 : 0.8)
                        border.color: mv.c.primary
                        Text { anchors.centerIn: parent; text: parent.fav ? "★" : "☆"; color: parent.fav ? mv.c.primaryText : mv.c.primary; font.pixelSize: 15 }
                        MouseArea {
                            id: zonaEstrella
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onContainsMouseChanged: if (containsMouse) mv.pedirSobre(celda.index)
                            onClicked: mv.alternarFav(celda.wid)
                        }
                    }
                }

                footer: Item {
                    width: cuadricula.width
                    height: mv.cargandoMas || (mv.pagina > 0 && mv.pagina < mv.ultima) ? 50 : 10
                    Text {
                        anchors.centerIn: parent
                        visible: mv.cargandoMas
                        text: "Cargando más…"
                        color: mv.c.surfaceText
                        opacity: 0.7
                        font.pixelSize: 12
                    }
                }
            }
            Rectangle {
                visible: cuadricula.contentHeight > cuadricula.height
                anchors.right: parent.right
                anchors.rightMargin: -10
                width: 4
                radius: 2
                color: mv.raiz.conAlfa(mv.c.primary, 0.5)
                y: cuadricula.visibleArea.yPosition * cuadricula.height
                height: Math.max(30, cuadricula.visibleArea.heightRatio * cuadricula.height)
            }
            Column {
                anchors.centerIn: parent
                width: Math.min(parent.width - 40, 520)
                spacing: 14
                visible: mv.buscando || (mv.error !== "" && mv.datos.length === 0) || (mv.yaBusco && !mv.buscando && mv.error === "" && mv.datos.length === 0)
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: mv.buscando ? (mv.modo === "buscar" ? "Buscando en MotionBGS…" : "Cargando…")
                          : mv.error !== "" ? mv.error
                          : mv.modo === "favoritos" ? "Aún no tienes favoritos en movimiento" + (mv.celular ? " de celular" : " de escritorio") + ". Marca la ☆ de un fondo para guardarlo aquí sin descargarlo."
                          : mv.modo === "descargados" ? "Aún no descargaste fondos en movimiento" + (mv.celular ? " de celular" : " de escritorio") + "."
                          : "Sin resultados. Prueba con otra palabra (en inglés) o con una de las secciones."
                    color: mv.error !== "" && !mv.buscando ? mv.c.primary : mv.c.surfaceText
                    font.pixelSize: 15
                    font.bold: mv.error !== "" && !mv.buscando
                }
                Boton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: !mv.buscando && mv.error !== ""
                    texto: "Reintentar"
                    onPulsado: mv.buscar()
                }
            }
            Text {
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width - 40
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                visible: mv.error !== "" && mv.datos.length > 0
                text: mv.error
                color: mv.c.primary
                font.pixelSize: 12
                font.bold: true
            }
        }

        // ----- Vista grande con el vídeo de muestra -----
        Column {
            id: panelVista
            anchors.top: controles.bottom
            anchors.topMargin: 28
            anchors.right: parent.right
            width: 640 * mv.u
            spacing: 16

            Rectangle {
                id: vista
                readonly property bool dePie: mv.item ? !!mv.item.movil : mv.celular
                height: dePie ? Math.round(560 * mv.u) : Math.round(parent.width * 9 / 16)
                width: dePie ? Math.round(height * 9 / 16) : parent.width
                radius: 24 * mv.u
                color: mv.raiz.conAlfa(mv.c.surface, 0.6)
                border.color: mv.c.primary
                border.width: 3
                // Vídeo: el descargado si ya está, si no la muestra de la web
                readonly property string video: {
                    var it = mv.item
                    if (!it) return ""
                    var p = mv.previaDe(it)
                    return mv.descargado(it.id) || (p && p.video ? p.video : "")
                }
                property bool listo: false
                onVideoChanged: listo = false

                Image {
                    id: poster
                    visible: false
                    asynchronous: true
                    mipmap: true
                    sourceSize.width: 960
                    source: mv.item && (mv.item.grande || mv.item.mini) ? "file://" + (mv.item.grande || mv.item.mini) : ""
                }
                Forma {
                    anchors.fill: parent
                    anchors.margins: vista.border.width
                    fuente: poster
                    radio: vista.radius - vista.border.width
                    relacion: poster.implicitHeight > 0 ? poster.implicitWidth / poster.implicitHeight : 16 / 9
                    visible: poster.status === Image.Ready && !vista.listo
                }
                MediaPlayer {
                    id: reproductor
                    loops: MediaPlayer.Infinite
                    videoOutput: salidaVista
                    // Sin audioOutput: nunca suena
                    source: mv.activa && mv.raiz.abierto && !mv.verGrande && vista.video !== "" ? "file://" + vista.video : ""
                    onSourceChanged: if (source.toString() !== "") play()
                }
                VideoOutput {
                    id: salidaVista
                    anchors.fill: parent
                    anchors.margins: vista.border.width
                    fillMode: VideoOutput.PreserveAspectCrop
                    Connections {
                        target: salidaVista.videoSink
                        function onVideoFrameChanged() {
                            if (!vista.listo && reproductor.playbackState === MediaPlayer.PlayingState) vista.listo = true
                        }
                    }
                }
                ShaderEffectSource {
                    id: fuenteVideo
                    sourceItem: salidaVista
                    hideSource: true
                    live: true
                    visible: false
                }
                Forma {
                    anchors.fill: parent
                    anchors.margins: vista.border.width
                    fuente: fuenteVideo
                    radio: vista.radius - vista.border.width
                    relacion: width / Math.max(1, height)
                    visible: vista.listo && reproductor.source.toString() !== ""
                }
                MouseArea {
                    id: zonaVista
                    anchors.fill: parent
                    enabled: mv.item !== null
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: mv.abrirGrande()
                }
                Rectangle {
                    visible: mv.item !== null
                    opacity: zonaVista.containsMouse ? 1 : 0.75
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    anchors.margins: 14
                    width: textoAmpliar.width + 22; height: 26; radius: 13
                    color: mv.raiz.conAlfa(mv.c.surface, 0.85)
                    border.color: mv.c.primary
                    Text { id: textoAmpliar; anchors.centerIn: parent; text: "⤢ Clic para verlo en grande"; color: mv.c.primary; font.pixelSize: 11; font.bold: true }
                }
                Rectangle {
                    visible: mv.item !== null && !vista.listo
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.margins: 14
                    width: textoCargaVid.width + 22; height: 26; radius: 13
                    color: mv.raiz.conAlfa(mv.c.surface, 0.85)
                    Text { id: textoCargaVid; anchors.centerIn: parent; text: "Cargando el vídeo…"; color: mv.c.surfaceText; font.pixelSize: 11 }
                }
                Text {
                    anchors.centerIn: parent
                    width: parent.width - 60
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    visible: !mv.item
                    text: mv.datos.length > 0 ? "Pasa el cursor por un fondo para verlo moverse.\nClic para elegirlo." : ""
                    color: mv.c.surfaceText
                    opacity: 0.7
                    font.pixelSize: 14
                }
                Rectangle {
                    visible: mv.sobre >= 0 && mv.sobre !== mv.seleccion && mv.seleccion >= 0
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.margins: 14
                    width: textoVistaPrevia.width + 20; height: 26; radius: 13
                    color: mv.raiz.conAlfa(mv.c.surface, 0.85)
                    Text { id: textoVistaPrevia; anchors.centerIn: parent; text: "Vista previa · clic para elegir"; color: mv.c.surfaceText; font.pixelSize: 11 }
                }
                Rectangle {
                    visible: mv.item !== null && mv.descargado(mv.item ? mv.item.id : "") !== ""
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: 14
                    width: textoYa.width + 22; height: 26; radius: 13
                    color: mv.c.primary
                    Text { id: textoYa; anchors.centerIn: parent; text: { var g = mv.item ? mv.raiz.grupoDe(mv.descargado(mv.item.id)) : ""; return g === "celular" ? "✓ Guardado (celular)" : g === "monitores" ? "✓ En Monitores" : "✓ En Mis fondos" } color: mv.c.primaryText; font.pixelSize: 11; font.bold: true }
                }
            }

            // Título y calidades
            Text {
                width: parent.width
                elide: Text.ElideRight
                visible: mv.item !== null
                text: mv.item ? mv.item.titulo : ""
                color: mv.c.surfaceText
                font.pixelSize: 15
                font.bold: true
            }
            Text {
                width: parent.width
                elide: Text.ElideRight
                visible: mv.item !== null
                text: {
                    var p = mv.previaDe(mv.item)
                    if (!p) return "Vídeo · " + (mv.item && mv.item.calidad ? mv.item.calidad : "…")
                    var l = (p.calidades || []).map(q => q.q.replace(/^m/, "").toUpperCase() + (q.ancho ? " " + q.ancho + "×" + q.alto : "") + (q.mb ? " (" + String(q.mb).replace(".", ",") + " MB)" : ""))
                    return "Vídeo mp4 · " + (l.length ? l.join("  ·  ") : "sin descarga")
                }
                color: mv.c.surfaceText
                opacity: 0.8
                font.pixelSize: 13
            }

            // Etiquetas: clic = buscar más de esa
            Item {
                width: parent.width
                visible: mv.item !== null
                height: Math.min(flujoEtq.implicitHeight, 2 * 32 - 6)
                clip: true
                Flow {
                    id: flujoEtq
                    width: parent.width
                    spacing: 6
                    Text {
                        visible: mv.item !== null && !mv.previaDe(mv.item)
                        height: 26
                        verticalAlignment: Text.AlignVCenter
                        text: "Cargando etiquetas…"
                        color: mv.c.surfaceText
                        opacity: 0.6
                        font.pixelSize: 12
                    }
                    Repeater {
                        model: { var p = mv.previaDe(mv.item); return p ? p.etiquetas || [] : [] }
                        delegate: Rectangle {
                            id: etq
                            required property var modelData
                            width: Math.min(textoE.implicitWidth + 22, panelVista.width)
                            height: 26
                            radius: 13
                            color: zonaE.containsMouse ? mv.c.primary : mv.raiz.conAlfa(mv.c.primary, 0.2)
                            border.color: mv.raiz.conAlfa(mv.c.primary, 0.8)
                            Text {
                                id: textoE
                                anchors.centerIn: parent
                                width: parent.width - 22
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: etq.modelData.nombre
                                color: zonaE.containsMouse ? mv.c.primaryText : mv.c.primary
                                font.pixelSize: 11
                                font.bold: true
                            }
                            MouseArea {
                                id: zonaE
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: mv.buscarEtiqueta(etq.modelData)
                            }
                        }
                    }
                }
            }

            // Paleta (de la imagen del vídeo)
            Row {
                spacing: 14
                visible: mv.item !== null
                Repeater {
                    model: [{ n: "Primario", k: "primary" }, { n: "Secundario", k: "secondary" },
                            { n: "Terciario", k: "tertiary" }, { n: "Superficie", k: "surface" },
                            { n: "Texto", k: "surfaceText" }]
                    delegate: Column {
                        required property var modelData
                        spacing: 4
                        opacity: mv.raiz.pal ? 1 : 0.35
                        Behavior on opacity { NumberAnimation { duration: 250 } }
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 30; height: 30; radius: 15
                            color: mv.c[modelData.k]
                            border.color: mv.raiz.conAlfa(mv.c.surfaceText, 0.5)
                            border.width: 1.5
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: modelData.n
                            color: mv.c.surfaceText
                            opacity: 0.75
                            font.pixelSize: 10
                        }
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: mv.raiz.pal ? "Colores de tu escritorio con este fondo" : "Calculando colores…"
                    color: mv.c.surfaceText
                    opacity: 0.7
                    font.pixelSize: 11
                    leftPadding: 6
                    width: Math.max(0, panelVista.width - 5 * 44 - 20)
                    wrapMode: Text.WordWrap
                }
            }

            Row {
                spacing: 10
                visible: mv.elegido !== null
                readonly property string ya: mv.elegido ? mv.descargado(mv.elegido.id) : ""
                readonly property bool deCelular: mv.elegido !== null && !!mv.elegido.movil
                Boton {
                    visible: mv.elegido !== null && mv.raiz.puedeAplicar(mv.elegido.movil ? 9 : 16, mv.elegido.movil ? 16 : 9)
                    principal: true
                    habilitado: mv.descargando === ""
                    texto: mv.descargando !== "" && mv.aplicarAlTerminar ? "Descargando…"
                           : parent.ya !== "" ? "Aplicar" : "Descargar y aplicar"
                    onPulsado: (x, y) => mv.descargar(true, x, y)
                }
                Boton {
                    visible: parent.ya === ""
                    principal: mv.raiz.formato === "celular"
                    habilitado: mv.descargando === ""
                    texto: mv.descargando !== "" && !mv.aplicarAlTerminar ? "Descargando…" : "Descargar"
                    onPulsado: mv.descargar(false, 0, 0)
                }
                Boton {
                    texto: mv.elegido && mv.esFav(mv.elegido.id) ? "★ En favoritos" : "☆ Favorito"
                    onPulsado: if (mv.elegido) mv.alternarFav(mv.elegido.id)
                }
                Boton {
                    texto: "Ver en la web"
                    onPulsado: {
                        if (!mv.elegido) return
                        var i = mv.elegido.id
                        var url = "https://motionbgs.com/" + (i.indexOf("m.") === 0 ? "mobile/" + i.slice(2) : i)
                        Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/abrir-web.sh", url])
                        mv.raiz.cerrar()
                    }
                }
            }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                visible: mv.aviso !== ""
                text: mv.aviso
                color: mv.avisoError ? mv.c.primary : mv.c.surfaceText
                font.pixelSize: 13
                font.bold: true
            }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                visible: mv.elegido === null && mv.datos.length > 0
                text: mv.raiz.formato === "monitores" && mv.raiz.selMon ? "Fondos " + (mv.raiz.selMon.vertical ? "verticales" : "horizontales") + " para «" + mv.raiz.nombreClaro(mv.raiz.selMon) + "» (" + mv.raiz.selMon.ancho + "×" + mv.raiz.selMon.alto + "). «Descargar y aplicar» lo pone solo en ese monitor."
                      : mv.raiz.formato === "celular" ? "Fondos para celular: se guardan en Imágenes → wallpapers → celular y no se usan en el escritorio. Clic para elegir; doble clic para descargar."
                                 : "Clic en un fondo para elegirlo; doble clic para descargarlo y aplicarlo. Se baja en HD (1920×1080)."
                color: mv.c.surfaceText
                opacity: 0.6
                font.pixelSize: 12
            }
        }
    }

    // ===== Visor a pantalla completa =====
    property bool verGrande: false
    function abrirGrande() {
        if (!mv.item) return
        mv.seleccion = mv.mostrado
        mv.sobre = -1
        mv.verGrande = true
    }
    function cerrarGrande() { mv.verGrande = false }
    function moverGrande(paso) {
        var n = mv.datos.length
        if (n === 0) return
        mv.seleccion = Math.max(0, Math.min(n - 1, mv.seleccion + paso))
        cuadricula.positionViewAtIndex(mv.seleccion, GridView.Contain)
    }
    function teclaGrande(ev) {
        if (ev.key === Qt.Key_Escape) mv.cerrarGrande()
        else if (ev.key === Qt.Key_Left) mv.moverGrande(-1)
        else if (ev.key === Qt.Key_Right) mv.moverGrande(1)
        ev.accepted = true
    }
    Item {
        id: visor
        anchors.fill: parent
        z: 100
        opacity: mv.verGrande ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        readonly property var it: mv.elegido
        readonly property string propio: it ? mv.descargado(it.id) : ""
        readonly property string video: {
            if (!visor.it) return ""
            var p = mv.previaDe(visor.it)
            return visor.propio || (p && p.video ? p.video : "")
        }
        Rectangle { anchors.fill: parent; color: "#000000"; opacity: 0.97 }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mv.cerrarGrande()
        }
        Image {
            anchors.fill: parent
            anchors.topMargin: 64
            anchors.bottomMargin: 40
            anchors.leftMargin: 40
            anchors.rightMargin: 40
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            visible: !visorListo.listo
            source: visor.it && (visor.it.grande || visor.it.mini) ? "file://" + (visor.it.grande || visor.it.mini) : ""
        }
        MediaPlayer {
            id: reproductorGrande
            loops: MediaPlayer.Infinite
            videoOutput: salidaGrande
            source: mv.verGrande && visor.video !== "" ? "file://" + visor.video : ""
            onSourceChanged: { visorListo.listo = false; if (source.toString() !== "") play() }
        }
        VideoOutput {
            id: salidaGrande
            anchors.fill: parent
            anchors.topMargin: 64
            anchors.bottomMargin: 40
            anchors.leftMargin: 40
            anchors.rightMargin: 40
            fillMode: VideoOutput.PreserveAspectFit
            Connections {
                id: visorListo
                property bool listo: false
                target: salidaGrande.videoSink
                function onVideoFrameChanged() {
                    if (!visorListo.listo && reproductorGrande.playbackState === MediaPlayer.PlayingState) visorListo.listo = true
                }
            }
        }
        Rectangle {
            anchors.top: parent.top
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.topMargin: 14
            width: Math.min(parent.width - 40, filaVisor.implicitWidth + 32)
            height: 38
            radius: 19
            color: mv.raiz.conAlfa(mv.c.surface, 0.88)
            border.color: mv.raiz.conAlfa(mv.c.primary, 0.6)
            Row {
                id: filaVisor
                anchors.centerIn: parent
                spacing: 14
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: visor.it ? visor.it.titulo : ""
                    color: mv.c.surfaceText
                    font.pixelSize: 13
                    font.bold: true
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: visor.video === "" ? "Cargando…"
                          : visor.propio !== "" ? "Tu archivo descargado" : "Vista previa (calidad reducida; se descarga en HD)"
                    color: mv.c.primary
                    font.pixelSize: 12
                    font.bold: true
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "← → otro  ·  Esc cerrar"
                    color: mv.c.surfaceText
                    opacity: 0.7
                    font.pixelSize: 12
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 26; height: 26; radius: 13
                    color: zonaCerrarVisor.containsMouse ? mv.c.primary : "transparent"
                    border.color: mv.c.primary
                    Text { anchors.centerIn: parent; text: "✕"; color: zonaCerrarVisor.containsMouse ? mv.c.primaryText : mv.c.primary; font.pixelSize: 12; font.bold: true }
                    MouseArea { id: zonaCerrarVisor; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: mv.cerrarGrande() }
                }
            }
        }
    }
}
