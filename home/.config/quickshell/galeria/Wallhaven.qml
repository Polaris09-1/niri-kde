import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam
import QtQuick
import QtQuick.Effects
import Qt.labs.folderlistmodel

// Pestaña Wallhaven de la galería: buscador, categorías, orden, cuadrícula de resultados y vista grande con la
// paleta de matugen. Por defecto solo fotos aptas para todos (lo impone ~/.local/bin/wallhaven.py). El chip «+18»
// solo aparece con la clave de Wallhaven guardada (botón Cuenta), empieza apagado en cada apertura y no se recuerda;
// sus miniaturas salen difuminadas hasta pasar el cursor. Descarga en ~/Pictures/wallpapers/wallhaven/.
Item {
    id: wh
    required property var raiz          // el root de shell.qml
    required property var c             // colores que se muestran (los del fondo a la vista)
    property bool activa: false         // pestaña a la vista
    property string minimo: ""          // "1920x1080": resolución de la pantalla
    readonly property real u: raiz.u
    readonly property string script: Quickshell.env("HOME") + "/.local/bin/wallhaven.py"

    // ===== +18 (con la clave del usuario) =====
    property bool hayClave: false
    property bool adultos: false        // nunca se guarda: cada apertura empieza en apto para todos
    property bool cuentaAbierta: false
    property string motivoClave: ""
    property bool guardandoClave: false
    Component.onCompleted: { pEstado.running = true; revisar18() }
    // La contraseña del +18 vale 2 h (o hasta suspender o bloquearse por inactividad): lo decide wallhaven.py
    function revisar18() { if (!p18Estado.running) { p18Estado.command = [wh.script, "desbloqueo", "estado"]; p18Estado.running = true } }
    Process {
        id: p18Estado
        stdout: StdioCollector {
            onStreamFinished: {
                var v = false
                try { v = JSON.parse(text).vigente === true } catch (e) {}
                if (wh.desbloqueado18 && !v) {          // caducó con la galería abierta
                    wh.desbloqueado18 = false
                    if (wh.adultos) { wh.adultos = false; if (wh.yaBusco) wh.buscar() }
                }
                wh.desbloqueado18 = v
            }
        }
    }
    Process { id: p18Marcar; command: [wh.script, "desbloqueo", "marcar"] }
    Timer { interval: 60000; repeat: true; running: wh.desbloqueado18; onTriggered: wh.revisar18() }
    Process {
        id: pEstado
        command: [wh.script, "estado"]
        stdout: StdioCollector {
            onStreamFinished: { try { wh.hayClave = JSON.parse(text).clave === true } catch (e) {} }
        }
    }
    // Encender +18 pide la contraseña del equipo (PAM, la misma que la pantalla de bloqueo); vale 2 h
    property bool desbloqueado18: false
    property bool pidiendoClave18: false
    property bool verificando18: false
    property string error18: ""
    property string pendiente18: ""
    property string mensajePam: ""
    function cambiarAdultos() {
        if (!wh.adultos && !wh.desbloqueado18) {
            wh.error18 = ""
            wh.pidiendoClave18 = true
            campo18.text = ""
            campo18.forceActiveFocus()
            return
        }
        wh.adultos = !wh.adultos
        esperaBuscar.interval = 250; esperaBuscar.restart()
    }
    function cancelar18() {
        wh.pidiendoClave18 = false
        campo18.text = ""
        wh.raiz.soltarTeclado()
        if (wh.en18 && !wh.adultos) wh.raiz.cambiarPestana("wallhaven")
    }
    // La pestaña +18 es esta misma con +18 encendido; la de Wallhaven, siempre sin +18.
    // Sin la clave abre la Cuenta; sin la contraseña de las últimas 2 h, la pide. Mientras, no se ve nada.
    property bool en18: false
    readonly property bool bloqueada: wh.en18 && !wh.adultos
    function entrar18() {
        wh.en18 = true
        if (wh.modo === "favoritos") wh.modo = "buscar"         // en +18: Wallhaven o Descargados
        if (!wh.hayClave) { wh.motivoClave = ""; wh.cuentaAbierta = true; wh.enfocarClave(); return }
        if (!wh.adultos) wh.cambiarAdultos()
        else wh.buscar()
    }
    function salir18() {
        wh.en18 = false
        wh.pidiendoClave18 = false
        wh.cuentaAbierta = false
        campo18.text = ""
        if (wh.adultos) { wh.adultos = false; wh.buscar() }
    }
    // Filtros activos (distintos de los de fábrica), para el número del botón «Filtros»
    readonly property int numFiltros: (wh.modo !== "buscar" ? 1 : 0) + (wh.formato !== "escritorio" ? 1 : 0)
        + (wh.modo === "buscar" ? (aj.whCategorias !== "110" ? 1 : 0) + (aj.whOrden !== "date_added" ? 1 : 0) + (wh.tamano !== "monitor" ? 1 : 0) : 0)
        + (wh.en18 && !aj.whDifuminar ? 1 : 0)
    function cerrarMenu() { wh.raiz.desplegable = "" }
    // «1 resultado» · «2.147 resultados»
    function textoTotal(n) {
        var t = String(n).replace(/\B(?=(\d{3})+(?!\d))/g, ".")
        return t + (n === 1 ? " resultado" : " resultados")
    }
    // Dónde está ya descargado (su grupo)
    function textoYa(r) {
        var g = r !== "" ? wh.raiz.grupoDe(r) : ""
        return g === "celular" ? "✓ Guardado (celular)" : g === "monitores" ? "✓ En Monitores" : "✓ En Mis fondos"
    }
    function comprobar18(t) {
        if (wh.verificando18 || t.length === 0) return
        wh.error18 = ""
        wh.mensajePam = ""
        wh.pendiente18 = t
        campo18.text = ""                  // el campo se vacía en cada intento
        wh.verificando18 = true
        if (!pam18.start()) {
            wh.pendiente18 = ""
            wh.verificando18 = false
            wh.error18 = "No se pudo comprobar la contraseña"
        }
    }
    // Al cerrar la galería: +18 se apaga (el chip empieza apagado), pero la contraseña sigue valiendo 2 h
    // (la contraseña sigue valiendo: dura 2 h, ver revisar18)
    function bloquear18() {
        wh.pidiendoClave18 = false
        campo18.text = ""
        if (wh.adultos) { wh.adultos = false; if (wh.yaBusco) wh.buscar() }
    }
    PamContext {
        id: pam18
        config: "swaylock"
        onPamMessage: {
            if (this.responseRequired) {
                this.respond(wh.pendiente18)
                wh.pendiente18 = ""
            } else if (this.message) {
                wh.mensajePam = this.message
            }
        }
        onCompleted: result => {
            wh.pendiente18 = ""
            wh.verificando18 = false
            if (result === PamResult.Success) {
                wh.desbloqueado18 = true
                p18Marcar.running = true
                wh.pidiendoClave18 = false
                wh.raiz.soltarTeclado()
                wh.adultos = true
                wh.buscar()
                return
            }
            var m = wh.mensajePam.toLowerCase()
            if (result === PamResult.MaxTries || m.indexOf("locked") >= 0 || m.indexOf("bloque") >= 0)
                wh.error18 = "Demasiados intentos: espera unos minutos"
            else if (result === PamResult.Failed)
                wh.error18 = "Contraseña incorrecta"
            else
                wh.error18 = "No se pudo comprobar la contraseña"
            campo18.forceActiveFocus()
        }
        onError: err => {
            wh.pendiente18 = ""
            wh.verificando18 = false
            wh.error18 = "No se pudo comprobar la contraseña"
        }
    }
    function guardarClave(k) {
        if (wh.guardandoClave) return
        k = k.trim()
        if (k === "") { wh.motivoClave = "Pega la clave primero."; return }
        wh.motivoClave = ""
        wh.guardandoClave = true
        pClave.clave = k
        pClave.command = [wh.script, "clave"]
        pClave.running = true
    }
    function quitarClave() {
        pQuitarClave.running = true
    }
    Process {
        id: pClave
        property string clave: ""
        stdinEnabled: true
        onStarted: {
            // La clave solo viaja por stdin y se borra de memoria enseguida
            pClave.write(pClave.clave + "\n")
            pClave.clave = ""
            pClave.stdinEnabled = false
        }
        stdout: StdioCollector {
            onStreamFinished: {
                wh.guardandoClave = false
                var d = null
                try { d = JSON.parse(text) } catch (e) {}
                if (d && d.ok) {
                    wh.hayClave = true
                    wh.cuentaAbierta = false
                    campoClave.text = ""
                    wh.raiz.soltarTeclado()
                } else {
                    wh.motivoClave = d && d.motivo ? d.motivo : "No se pudo guardar la clave."
                }
            }
        }
        onExited: { pClave.stdinEnabled = true; wh.guardandoClave = false }
    }
    Process {
        id: pQuitarClave
        command: [wh.script, "quitar-clave"]
        onExited: {
            wh.hayClave = false
            if (wh.adultos) { wh.adultos = false; wh.buscar() }
            wh.cuentaAbierta = false
            wh.raiz.soltarTeclado()
        }
    }

    // ===== Vista: buscar | favoritos | descargados =====
    property string modo: "buscar"
    function cambiarModo(m) {
        wh.modo = m
        wh.buscar()
    }

    // ===== Favoritos (solo sus datos; los guarda wallhaven.py en un archivo privado) =====
    readonly property string archivoFavs: Quickshell.env("HOME") + "/.local/state/galeria/wallhaven-favoritos.json"
    property var favs: ({})
    FileView {
        path: wh.archivoFavs
        printErrors: false          // sin favoritos todavía el archivo no existe
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { try { wh.favs = JSON.parse(text() || "{}") } catch (e) { wh.favs = ({}) } }
        onLoadFailed: wh.favs = ({})
    }
    function esFav(i) { return !!(i && wh.favs[i]) }
    property var colaFav: []
    function alternarFav(i) {
        if (!i) return
        var si = !wh.esFav(i)
        // Se marca al instante; si falla, el archivo (vigilado) lo deja como estaba
        var f = Object.assign({}, wh.favs)
        if (si) f[i] = true; else delete f[i]
        wh.favs = f
        wh.colaFav = wh.colaFav.concat([[i, si ? "si" : "no"]])
        siguienteFav()
    }
    function siguienteFav() {
        if (pFav.running || wh.colaFav.length === 0) return
        var t = wh.colaFav[0]
        wh.colaFav = wh.colaFav.slice(1)
        pFav.command = [wh.script, "fav", t[0], t[1]]
        pFav.running = true
    }
    Process {
        id: pFav
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(text)
                    if (!d.ok) { wh.avisoError = true; wh.aviso = d.motivo || "No se pudo guardar el favorito."; quitarAviso.restart() }
                } catch (e) {}
            }
        }
        onExited: wh.siguienteFav()
    }

    // ===== Búsqueda =====
    property string texto: ""
    property int pagina: 0
    property int ultima: 0
    property int total: 0
    property string semilla: ""
    property bool buscando: false       // primera página
    property bool cargandoMas: false
    property string error: ""
    property bool yaBusco: false
    property int gen: 0                 // descarta líneas de una búsqueda vieja

    // Resultados: datos en un arreglo (detalles) y un ListModel con lo que pinta la cuadrícula
    property var datos: []
    property int cambios: 0
    ListModel { id: modelo }

    // ===== Selección =====
    property int seleccion: -1          // clic (o flechas): sobre ella actúan los botones
    property int sobre: -1              // bajo el cursor (con una pequeña espera)
    property int ultimoSobre: -1        // el último que pasó bajo el cursor (la vista no queda vacía al salir)
    onSobreChanged: if (sobre >= 0) ultimoSobre = sobre
    readonly property int mostrado: sobre >= 0 ? sobre : seleccion >= 0 ? seleccion
                                    : ultimoSobre >= 0 && ultimoSobre < datos.length ? ultimoSobre : datos.length > 0 ? 0 : -1
    readonly property var item: { wh.cambios; return mostrado >= 0 && mostrado < datos.length ? datos[mostrado] : null }
    readonly property var elegido: { wh.cambios; return seleccion >= 0 && seleccion < datos.length ? datos[seleccion] : null }
    // Para el fondo difuminado y la paleta: la miniatura grande (rápida de leer y de pasar por matugen)
    // Grabando o compartiendo la pantalla: lo +18 (o de pureza desconocida) se difumina siempre y no se usa de fondo.
    // Se puede apagar en Personalizar («Difuminar al grabar o compartir pantalla», aj.whDifuminarExpuesto) o, solo
    // mientras dure, con «Mostrar igual» del aviso (mostrarIgual: no se guarda y se olvida al dejar de grabar/compartir).
    // Apagado, queda el difuminado normal («Difuminar» de Filtros → Contenido).
    property bool mostrarIgual: false
    readonly property bool expuestoReal: wh.raiz.expuesto
    onExpuestoRealChanged: if (!expuestoReal) mostrarIgual = false
    readonly property bool expuesto: wh.expuestoReal && aj.whDifuminarExpuesto && !wh.mostrarIgual
    property alias difuminarExpuesto: aj.whDifuminarExpuesto
    // «Mostrar igual»: deja de difuminar a la fuerza hasta que se deje de grabar o compartir
    function mostrarIgualAhora() {
        wh.mostrarIgual = true
        wh.raiz.avisar("Se muestra lo +18 hasta que dejes de grabar o compartir la pantalla")
    }
    function oculto18(it) { return wh.expuesto && it !== null && it !== undefined && it.pureza !== "sfw" }
    // wh.cambios: las miniaturas llegan después y se apuntan en el mismo objeto (item no cambia)
    readonly property string vistaRuta: { wh.cambios; return item && !wh.oculto18(item) ? (item.grande || item.mini || "") : "" }
    property var previas: ({})          // id -> imagen completa (vista nítida)

    // ===== Descarga =====
    property string descargando: ""     // id en curso
    property bool aplicarAlTerminar: false
    property point puntoAplicar: Qt.point(-1, -1)
    property string aviso: ""
    property bool avisoError: false

    function descargado(i) {
        wh.raiz.versionWh; wh.versionCel; wh.raiz.versionMon
        if (!i) return ""
        return wh.raiz.descargados[i] || wh.celulares[i] || wh.raiz.descargadosMonWh[i] || ""
    }
    // Fondos de celular descargados: carpeta aparte, no salen en "Mis fondos" del escritorio
    readonly property string carpetaCelular: Quickshell.env("HOME") + "/Pictures/wallpapers/celular"
    property var celulares: ({})
    property int versionCel: 0
    // Formato: escritorio (horizontales) | monitores (la forma del monitor elegido arriba) | celular (para el teléfono)
    readonly property string formato: ["escritorio", "monitores", "celular"].indexOf(aj.whFormato) >= 0 ? aj.whFormato : "escritorio"
    readonly property bool monitores: wh.formato === "monitores"
    // De pie (tarjetas 9:16, búsqueda de verticales): celular, o un monitor vertical en Monitores
    readonly property bool celular: wh.formato === "celular" || (wh.monitores && wh.raiz.monSelVertical)
    // En Monitores: la resolución y la forma de ese monitor
    readonly property var monitor: wh.monitores ? wh.raiz.selMon : null
    // Forma (ancho / alto) de las tarjetas y de la vista: la del sitio donde iría el fondo, recortado como lo
    // rellenaría. Monitores: el elegido; Celular: 9:16 (como el «Mínimo» de pie); Escritorio: la pantalla principal
    readonly property real propTarjeta: {
        if (wh.monitor) return wh.monitor.ancho / Math.max(1, wh.monitor.alto)
        if (wh.formato === "celular") return 9 / 16
        var p = wh.raiz.monitores.find(m => m.principal)
        return p ? p.ancho / Math.max(1, p.alto) : 16 / 9
    }
    readonly property bool dePie: wh.propTarjeta < 1
    // Qué se busca: Horizontales (panorámicos) o Verticales según cómo esté el monitor elegido; si se gira, cambia sola
    readonly property string formaBusqueda: wh.monitor ? (wh.monitor.vertical ? "celular" : "escritorio") : wh.formato
    onFormaBusquedaChanged: if (wh.yaBusco) { esperaBuscar.interval = 250; esperaBuscar.restart() }
    readonly property string claveMonitor: wh.monitor ? wh.monitor.conector + " " + wh.minimoAqui : ""
    onClaveMonitorChanged: if (wh.yaBusco) { esperaBuscar.interval = 250; esperaBuscar.restart() }
    readonly property string minimoAqui: wh.monitor ? wh.monitor.ancho + "x" + wh.monitor.alto : wh.minimo
    FolderListModel {
        id: celModelo
        folder: "file://" + wh.carpetaCelular
        nameFilters: ["wallhaven-*.jpg", "wallhaven-*.png"]
        showDirs: false
        onCountChanged: wh.leerCelulares()
        onStatusChanged: wh.leerCelulares()
    }
    function leerCelulares() {
        var d = {}
        for (var j = 0; j < celModelo.count; j++) {
            var r = celModelo.get(j, "filePath")
            var m = /wallhaven-([a-z0-9]+)\.(jpg|png)$/.exec(r)
            if (m) d[m[1]] = r
        }
        for (var k in wh.extraCel) if (!d[k]) d[k] = wh.extraCel[k]
        wh.celulares = d
        wh.versionCel++
    }
    property var extraCel: ({})
    function tam(b) {
        if (!b) return ""
        return b >= 1048576 ? (b / 1048576).toFixed(1).replace(".", ",") + " MB" : Math.round(b / 1024) + " KB"
    }
    readonly property var nombreCategoria: ({ general: "General", anime: "Anime", people: "Personas" })

    // ===== Ajustes recordados (sin el texto buscado) =====
    FileView {
        path: Quickshell.env("HOME") + "/.config/quickshell/galeria/ajustes.json"
        onAdapterUpdated: writeAdapter()
        onLoadFailed: err => { if (err === FileViewError.FileNotFound) writeAdapter() }
        JsonAdapter {
            id: aj
            property string whCategorias: "110"
            property string whOrden: "date_added"       // ver «ordenes» (Todos = date_added); "top" usa whPeriodo
            property string whPeriodo: "1w"             // Top: 1d | 1w | 1M
            property string whTamano: ""                // cualquiera | monitor | 2k | 4k ("" = aún sin elegir: sale de whSoloGrandes)
            property bool whSoloGrandes: true           // el interruptor viejo «Mínimo …»: solo para pasarlo a whTamano
            property string whFormato: "escritorio"     // escritorio | monitores | celular
            property bool whDifuminar: true             // miniaturas +18 difuminadas hasta pasar el cursor
            property bool whDifuminarExpuesto: true     // grabando o compartiendo: +18 siempre difuminado (Personalizar)
            property bool seccion18: false              // Personalizar → «Sección +18» (pestaña aparte)
        }
        // Valores guardados por versiones viejas: cada uno a su equivalente (nunca todo a Destacados)
        onLoaded: {
            var o = wh.equivalenteOrden[aj.whOrden]
            if (o === undefined) o = wh.ordenes.some(x => x.k === aj.whOrden) ? aj.whOrden : "date_added"
            if (o !== aj.whOrden) aj.whOrden = o
            if (["1d", "1w", "1M"].indexOf(aj.whPeriodo) < 0) aj.whPeriodo = "1w"
            if (["cualquiera", "monitor", "2k", "4k"].indexOf(aj.whTamano) < 0) aj.whTamano = aj.whSoloGrandes ? "monitor" : "cualquiera"
        }
    }
    property alias seccion18: aj.seccion18

    // ===== Orden, periodo y tamaño =====
    // Las claves son las de la API de Wallhaven, salvo "top" (toplist con periodo elegible; "toplist" = Destacados, 1 año).
    // «Todos» (predeterminado) = todos los que cumplan los filtros, sin periodo, los más nuevos primero (date_added)
    readonly property var ordenes: [
        { n: "Todos", k: "date_added" }, { n: "Destacados", k: "toplist" }, { n: "Aleatorio", k: "random" },
        { n: "Más vistos", k: "views" }, { n: "Más favoritos", k: "favorites" }, { n: "Top", k: "top" },
        { n: "Tendencia", k: "hot" }, { n: "Relevancia", k: "relevance" }]
    // Valores viejos → los de ahora («favorites» se llamó «Todos» hasta el 2026-12-05: hoy es Más favoritos;
    // «Recientes» (date_added) se llama ahora «Todos»)
    readonly property var equivalenteOrden: ({ favorites: "favorites", todos: "date_added", recientes: "date_added", relevance: "relevance",
                                               toplist: "toplist", date_added: "date_added", random: "random" })
    readonly property var periodos: [{ n: "Día", k: "1d" }, { n: "Semana", k: "1w" }, { n: "Mes", k: "1M" }]
    readonly property string tamano: ["cualquiera", "monitor", "2k", "4k"].indexOf(aj.whTamano) >= 0 ? aj.whTamano : "monitor"
    // Mínimo que se pide a Wallhaven (wallhaven.py lo pone de pie si se buscan verticales)
    readonly property string minimoElegido: wh.tamano === "cualquiera" ? "" : wh.tamano === "2k" ? "2560x1440"
                                          : wh.tamano === "4k" ? "3840x2160" : wh.minimoAqui
    function cambiarTamano(t) { aj.whTamano = t; esperaBuscar.interval = 250; esperaBuscar.restart() }
    function cambiarPeriodo(p) { aj.whPeriodo = p; if (aj.whOrden !== "top") aj.whOrden = "top"; esperaBuscar.interval = 250; esperaBuscar.restart() }
    function todasCategorias() { aj.whCategorias = "111"; esperaBuscar.interval = 250; esperaBuscar.restart() }

    function activar() {
        if (!wh.yaBusco) wh.buscar()
    }

    function cambiarCategoria(k) {
        var l = aj.whCategorias.split("")
        l[k] = l[k] === "1" ? "0" : "1"
        if (l.join("") === "000") return        // al menos una
        aj.whCategorias = l.join("")
        esperaBuscar.interval = 250; esperaBuscar.restart()
    }
    function cambiarOrden(o) { aj.whOrden = o; esperaBuscar.interval = 250; esperaBuscar.restart() }
    function cambiarFormato(f) {
        if (aj.whFormato === f) return
        aj.whFormato = f
        // El interruptor es común con "Mis fondos": solo se busca si ya se usó esta pestaña
        if (wh.yaBusco) { esperaBuscar.interval = 250; esperaBuscar.restart() }
    }
    function cambiarTexto(t) {
        if (t === wh.texto && wh.etiquetaId === 0) return
        wh.etiquetaId = 0           // escribir a mano deja de buscar por etiqueta
        wh.modo = "buscar"          // escribir siempre lleva a la búsqueda
        wh.texto = t
        esperaBuscar.interval = 700; esperaBuscar.restart()
    }

    Timer { id: esperaBuscar; interval: 700; onTriggered: wh.buscar() }

    // ===== Etiquetas (personaje, serie, persona, cosplay, tema…): clic = buscar más de esa =====
    property int etiquetaId: 0
    property var etiquetas: ({})            // id del fondo -> [{id, nombre, categoria}]
    // Lo que más interesa va primero y resaltado
    readonly property var gruposDestacados: ["Characters", "Series", "Anime & Manga", "Celebrities", "Models", "Actresses",
                                             "Actors", "Cosplay", "Games", "Video Games", "Movies", "TV Series", "Musicians", "Artists"]
    function etiquetasDe(it) {
        if (!it) return []
        var l = (wh.etiquetas[it.id] || []).slice()
        l.sort((a, b) => {
            var pa = wh.gruposDestacados.indexOf(a.categoria), pb = wh.gruposDestacados.indexOf(b.categoria)
            return (pa < 0 ? 99 : pa) - (pb < 0 ? 99 : pb)
        })
        return l
    }
    function buscarEtiqueta(t) {
        wh.cerrarGrande()
        wh.modo = "buscar"
        campo.text = t.nombre
        wh.texto = t.nombre
        wh.etiquetaId = t.id
        wh.buscar()
    }
    // Se piden para el elegido (clic) y para el que está bajo el cursor si se queda quieto: cada una es una
    // consulta a Wallhaven (límite 45/min) y se guardan durante la sesión
    property string pidiendoEtq: ""
    Timer {
        id: esperaEtiquetas
        interval: 450
        onTriggered: {
            var it = wh.item
            if (!it || wh.etiquetas[it.id] || pEtiquetas.running) { if (pEtiquetas.running) restart(); return }
            wh.pidiendoEtq = it.id
            pEtiquetas.command = [wh.script, "etiquetas", it.id]
            pEtiquetas.running = true
        }
    }
    onItemChanged: esperaEtiquetas.restart()
    Process {
        id: pEtiquetas
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(text)
                    if (d.ok) {
                        var e = Object.assign({}, wh.etiquetas)
                        e[d.id] = d.etiquetas
                        wh.etiquetas = e
                    }
                } catch (err) {}
                wh.pidiendoEtq = ""
            }
        }
    }

    function peticion(pag) {
        var orden = aj.whOrden === "relevance" && wh.texto.trim() === "" && wh.etiquetaId === 0 ? "date_added" : aj.whOrden
        // Por etiqueta: exactamente esa (id:N de Wallhaven), no el texto suelto
        return JSON.stringify({ q: wh.etiquetaId > 0 ? "id:" + wh.etiquetaId : wh.texto, categorias: aj.whCategorias, orden: orden,
                                periodo: aj.whPeriodo, minimo: wh.minimoElegido, pagina: pag,
                                semilla: pag > 1 ? wh.semilla : "", adultos: wh.adultos && wh.hayClave && wh.desbloqueado18,
                                formato: wh.formaBusqueda, proporcion: 0,
                                // Huellas de lo ya mostrado: wallhaven.py no repite una foto subida otra vez
                                huellas: pag > 1 ? wh.datos.map(d => d.huella || "").filter(h => h !== "") : [] })
    }

    function buscar() {
        esperaBuscar.stop()
        wh.yaBusco = true
        wh.gen++
        wh.error = ""
        wh.buscando = true
        wh.cargandoMas = false
        wh.datos = []
        modelo.clear()
        wh.seleccion = -1
        wh.sobre = -1
        wh.ultimoSobre = -1
        wh.cambios++
        wh.pagina = 0
        cuadricula.contentY = 0
        lanzar(1)
    }
    function cargarMas() {
        if (wh.buscando || wh.cargandoMas || wh.pagina < 1 || wh.pagina >= wh.ultima || wh.error !== "") return
        wh.cargandoMas = true
        lanzar(wh.pagina + 1)
    }
    property var pendiente: null
    function lanzar(pag) {
        var cmd = wh.modo === "buscar" ? [wh.script, "buscar", wh.peticion(pag)]
                : [wh.script, "lista", JSON.stringify({ tipo: wh.modo, formato: wh.formaBusqueda, proporcion: 0, grupo: wh.formato,
                                                         adultos: wh.adultos && wh.hayClave && wh.desbloqueado18 })]
        wh.pendiente = { gen: wh.gen, cmd: cmd }
        if (pBuscar.running) pBuscar.running = false      // al terminar arranca la pendiente
        else arrancarPendiente()
    }
    function arrancarPendiente() {
        if (!wh.pendiente) return
        pBuscar.gen = wh.pendiente.gen
        pBuscar.command = wh.pendiente.cmd
        wh.pendiente = null
        pBuscar.running = true
    }

    Process {
        id: pBuscar
        property int gen: -1
        onRunningChanged: {
            if (running) return
            if (pBuscar.gen === wh.gen) { wh.buscando = false; wh.cargandoMas = false }
            wh.arrancarPendiente()
        }
        stdout: SplitParser {
            onRead: linea => {
                if (pBuscar.gen !== wh.gen) return
                var d
                try { d = JSON.parse(linea) } catch (e) { return }
                if (d.tipo === "resultados") {
                    wh.pagina = d.pagina
                    wh.ultima = d.ultima
                    wh.total = d.total
                    if (d.semilla) wh.semilla = d.semilla
                    var l = wh.datos.slice()
                    // Repetidos: el mismo id (el orden puede repetir entre páginas) o el mismo archivo subido
                    // dos veces (mismas medidas y mismos bytes)
                    var vistos = {}
                    function huella(t) { return t.tam ? t.ancho + "x" + t.alto + ":" + t.tam : "" }
                    for (var j = 0; j < l.length; j++) { vistos[l[j].id] = true; if (huella(l[j])) vistos[huella(l[j])] = true }
                    for (var i = 0; i < d.items.length; i++) {
                        var h = huella(d.items[i])
                        if (vistos[d.items[i].id] || (h && vistos[h])) continue
                        vistos[d.items[i].id] = true
                        if (h) vistos[h] = true
                        l.push(d.items[i])
                        modelo.append({ wid: d.items[i].id, mini: "", pureza: d.items[i].pureza || "sfw" })
                    }
                    wh.datos = l
                    wh.buscando = false
                    wh.cambios++
                } else if (d.tipo === "mini") {
                    for (var k = 0; k < wh.datos.length; k++) {
                        if (wh.datos[k].id !== d.id) continue
                        if (d.mini) { wh.datos[k].mini = d.mini; modelo.setProperty(k, "mini", "file://" + d.mini) }
                        if (d.grande) wh.datos[k].grande = d.grande
                        wh.cambios++
                        break
                    }
                } else if (d.tipo === "error") {
                    wh.error = d.motivo || "No se pudo buscar."
                    wh.buscando = false
                    wh.cargandoMas = false
                }
            }
        }
    }

    // ----- Imagen completa del elegido (vista nítida; la descarga luego la reutiliza) -----
    onSeleccionChanged: esperaPrevia.restart()
    Timer {
        id: esperaPrevia
        interval: 250
        onTriggered: {
            var it = wh.elegido
            if (!it || wh.previas[it.id] || wh.descargado(it.id)) return
            if (pPrevia.running) { restart(); return }
            pPrevia.wid = it.id
            pPrevia.command = [wh.script, "previa", it.id]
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
                    var p = Object.assign({}, wh.previas)
                    p[pPrevia.wid] = d.ruta
                    wh.previas = p
                } catch (e) {}
            }
        }
    }

    // ----- Descargar (y aplicar) -----
    function descargar(aplicar, x, y) {
        var it = wh.elegido
        if (!it || wh.descargando !== "") return
        if (!wh.raiz.puedeAplicar(it.ancho, it.alto)) aplicar = false      // Celular: solo se guarda
        var ya = wh.descargado(it.id)
        if (ya) {
            if (aplicar) wh.raiz.aplicar(ya, x, y)
            return
        }
        wh.aplicarAlTerminar = aplicar
        wh.puntoAplicar = Qt.point(x, y)
        wh.aviso = ""
        wh.descargando = it.id
        // Al grupo del destino elegido (Escritorio · Monitores · Celular), sin preguntar
        pDescarga.command = [wh.script, "descargar", it.id, wh.formato]
        pDescarga.running = true
    }
    Process {
        id: pDescarga
        stdout: StdioCollector {
            onStreamFinished: {
                var d = null
                try { d = JSON.parse(text) } catch (e) {}
                var id = wh.descargando
                wh.descargando = ""
                if (!d || !d.ok) {
                    wh.avisoError = true
                    wh.aviso = d && d.motivo ? d.motivo : "No se pudo descargar."
                    return
                }
                var grupo = wh.raiz.grupoDe(d.ruta)
                if (grupo === "monitores") {
                    wh.raiz.refrescarMonitores(d.ruta)
                    if (wh.aplicarAlTerminar) { wh.raiz.aplicar(d.ruta, wh.puntoAplicar.x, wh.puntoAplicar.y); return }
                    wh.avisoError = false
                    wh.aviso = d.ya ? "Ya estaba en Mis fondos → Monitores" : "Guardado en Mis fondos → Monitores"
                    quitarAviso.restart()
                    return
                }
                if (d.celular) {
                    wh.raiz.refrescarCelular()
                    var e = Object.assign({}, wh.extraCel)
                    e[id] = d.ruta
                    wh.extraCel = e
                    celModelo.folder = "file:///nonexistent/galeria"      // nunca "": listaría la carpeta de arranque
                    celModelo.folder = "file://" + wh.carpetaCelular
                    wh.leerCelulares()
                    if (wh.aplicarAlTerminar) { wh.raiz.aplicar(d.ruta, wh.puntoAplicar.x, wh.puntoAplicar.y); return }
                    wh.avisoError = false
                    wh.aviso = "Guardado en Imágenes → wallpapers → celular"
                    quitarAviso.restart()
                    return
                }
                wh.raiz.refrescarWallhaven(id, d.ruta)
                if (wh.aplicarAlTerminar) {
                    wh.raiz.aplicar(d.ruta, wh.puntoAplicar.x, wh.puntoAplicar.y)
                } else {
                    wh.avisoError = false
                    wh.aviso = "Guardado en Mis fondos"
                    quitarAviso.restart()
                }
            }
        }
        onRunningChanged: if (!running && wh.descargando !== "") {
            // Terminó sin respuesta (cortado)
            wh.descargando = ""
            wh.avisoError = true
            wh.aviso = "La descarga se cortó."
        }
    }
    Timer { id: quitarAviso; interval: 4000; onTriggered: wh.aviso = "" }

    // ----- Teclado (lo reenvía shell.qml cuando la pestaña está a la vista) -----
    function tecla(ev) {
        var cols = Math.max(1, Math.floor(cuadricula.width / cuadricula.cellWidth))
        var n = wh.datos.length
        var paso = 0
        if (ev.key === Qt.Key_Left) paso = -1
        else if (ev.key === Qt.Key_Right) paso = 1
        else if (ev.key === Qt.Key_Up) paso = -cols
        else if (ev.key === Qt.Key_Down) paso = cols
        if (paso !== 0) {
            if (n > 0) {
                wh.sobre = -1
                wh.seleccion = wh.seleccion < 0 ? 0 : Math.max(0, Math.min(n - 1, wh.seleccion + paso))
                cuadricula.positionViewAtIndex(wh.seleccion, GridView.Contain)
            }
            ev.accepted = true
            return true
        }
        if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
            if (wh.elegido) {
                var p = vista.mapToItem(wh.raiz.escenaItem, vista.width / 2, vista.height / 2)
                wh.descargar(true, p.x, p.y)
            }
            ev.accepted = true
            return true
        }
        // Escribir cualquier letra (o /) lleva al buscador
        if (ev.text && ev.text.length === 1 && ev.text >= " " && !(ev.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
            campo.forceActiveFocus()
            if (ev.text !== "/") campo.insert(campo.cursorPosition, ev.text)
            ev.accepted = true
            return true
        }
        return false
    }

    // Retraso al pasar el cursor: cruzar la cuadrícula no recalcula la paleta en cada miniatura
    property int sobrePedido: -1
    Timer {
        id: esperaSobre
        interval: 140
        onTriggered: wh.sobre = wh.sobrePedido
    }
    function pedirSobre(i) { wh.sobrePedido = i; esperaSobre.restart() }

    // =================== Interfaz ===================
    component Chip: Rectangle {
        id: chip
        property string texto: ""
        property bool activo: false
        property bool apagado: false
        signal elegir()
        width: textoChip.width + 24
        height: 30
        radius: 15
        opacity: apagado ? 0.45 : 1
        color: activo ? wh.c.primary : wh.raiz.conAlfa(wh.c.surface, zona.containsMouse ? 0.9 : 0.7)
        border.color: wh.raiz.conAlfa(wh.c.primary, activo ? 1 : 0.5)
        Behavior on color { ColorAnimation { duration: 150 } }
        Text {
            id: textoChip
            anchors.centerIn: parent
            text: chip.texto
            color: chip.activo ? wh.c.primaryText : wh.c.surfaceText
            font.pixelSize: 12
            font.bold: chip.activo
        }
        MouseArea {
            id: zona
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: chip.elegir()
        }
    }

    component Boton: Rectangle {
        id: bt
        property string texto: ""
        property bool principal: false
        property bool habilitado: true
        signal pulsado(real x, real y)
        width: Math.min(textoBt.implicitWidth + 36, 300 * wh.u)
        height: 40
        radius: 20
        opacity: habilitado ? 1 : 0.5
        color: principal ? wh.c.primary : wh.raiz.conAlfa(wh.c.surface, zonaBt.containsMouse && habilitado ? 0.95 : 0.75)
        border.color: wh.raiz.conAlfa(wh.c.primary, principal ? 1 : 0.6)
        Behavior on color { ColorAnimation { duration: 150 } }
        Text {
            id: textoBt
            anchors.centerIn: parent
            width: parent.width - 24
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: bt.texto
            color: bt.principal ? wh.c.primaryText : wh.c.surfaceText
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
                var p = zonaBt.mapToItem(wh.raiz.escenaItem, mouse.x, mouse.y)
                bt.pulsado(p.x, p.y)
            }
        }
    }

    // Caja central: buscador arriba, cuadrícula a la izquierda y vista grande a la derecha
    Item {
        id: caja
        width: Math.min(wh.width - 80, 1760 * wh.u)
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: wh.raiz.bajoBarra + 4      // bajo la barra de arriba
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 96

        // Los filtros están en el desplegable «Filtros» de la barra de arriba (menuFiltros) y el buscador se cuelga
        // de su centro (raiz.huecoBuscador). «controles» queda vacío para no mover lo que se ancla a él.
        Item { id: controles; width: parent.width; height: 0 }

        // Buscador
        Rectangle {
            id: buscador
            parent: wh.raiz.huecoBuscador
            anchors.fill: parent
            visible: wh.activa && parent !== null
            opacity: wh.opacity
            radius: 20
            color: wh.raiz.conAlfa(wh.c.surface, 0.85)
            border.color: wh.raiz.conAlfa(wh.c.primary, campo.activeFocus ? 1 : 0.5)
            border.width: campo.activeFocus ? 2 : 1
            Text {
                id: lupa
                anchors.left: parent.left
                anchors.leftMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                text: "⌕"
                color: wh.c.primary
                font.pixelSize: 18
                font.bold: true
            }
            TextInput {
                id: campo
                anchors.left: lupa.right
                anchors.leftMargin: 10
                anchors.right: borrar.left
                anchors.rightMargin: wh.etiquetaId > 0 ? textoEtq.width + 32 : 6
                anchors.verticalCenter: parent.verticalCenter
                clip: true
                color: wh.c.surfaceText
                selectionColor: wh.c.primary
                selectedTextColor: wh.c.primaryText
                font.pixelSize: 14
                maximumLength: 100
                onTextEdited: wh.cambiarTexto(text)
                Keys.onReturnPressed: { wh.texto = text; wh.buscar(); wh.raiz.soltarTeclado() }
                Keys.onEnterPressed: { wh.texto = text; wh.buscar(); wh.raiz.soltarTeclado() }
                Keys.onEscapePressed: wh.raiz.soltarTeclado()
                Keys.onTabPressed: { wh.raiz.soltarTeclado(); wh.raiz.cambiarPestana(wh.raiz.siguientePestana(false)) }
                Keys.onDownPressed: wh.raiz.soltarTeclado()
                Text {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    visible: campo.text === ""
                    text: wh.en18 ? "Buscar en +18 (en inglés)" : "Buscar en Wallhaven (en inglés: cat, city, forest…)"
                    color: wh.c.surfaceText
                    opacity: 0.5
                    font.pixelSize: 14
                    elide: Text.ElideRight
                }
            }
            Text {
                id: borrar
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                visible: campo.text !== ""
                text: "✕"
                color: wh.c.surfaceText
                font.pixelSize: 13
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -8
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { campo.text = ""; wh.cambiarTexto("") }
                }
            }
            // Buscando por una etiqueta exacta
            Rectangle {
                visible: wh.etiquetaId > 0
                anchors.right: borrar.left
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                width: textoEtq.width + 16; height: 22; radius: 11
                color: wh.raiz.conAlfa(wh.c.primary, 0.2)
                border.color: wh.c.primary
                Text { id: textoEtq; anchors.centerIn: parent; text: "etiqueta"; color: wh.c.primary; font.pixelSize: 10; font.bold: true }
            }
        }


        // ----- «N resultados ↻» (pequeño, sobre la cuadrícula): ↻ repite la vista; en Aleatorio trae otros -----
        Row {
            id: filaTotal
            visible: !wh.bloqueada && wh.yaBusco
            anchors.top: controles.bottom
            anchors.left: zonaRejilla.left
            anchors.leftMargin: 6
            height: 20
            spacing: 6
            z: 2
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: wh.buscando ? "Buscando…" : wh.textoTotal(wh.modo === "buscar" ? wh.total : wh.datos.length)
                color: wh.c.surfaceText
                opacity: 0.6
                font.pixelSize: 11
            }
            Rectangle {
                id: botonRecargar
                anchors.verticalCenter: parent.verticalCenter
                width: 20
                height: 20
                radius: 10
                color: zonaRecargar.containsMouse ? wh.raiz.conAlfa(wh.c.primary, 0.25) : "transparent"
                Text {
                    anchors.centerIn: parent
                    text: "↻"
                    color: zonaRecargar.containsMouse ? wh.c.primary : wh.c.surfaceText
                    opacity: zonaRecargar.containsMouse ? 1 : 0.6
                    font.pixelSize: 13
                    font.bold: true
                }
                MouseArea {
                    id: zonaRecargar
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: wh.buscar()
                }
            }
        }

        // ----- Cuadrícula de resultados -----
        Item {
            id: zonaRejilla
            visible: !wh.bloqueada
            anchors.top: controles.bottom
            anchors.topMargin: 22
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            width: caja.width - panelVista.width - 36 * wh.u

            // Fundido en los bordes de la cuadrícula: solo en el lado donde queda más por ver
            Item {
                id: mascaraRejilla
                anchors.fill: cuadricula
                visible: false
                layer.enabled: true
                readonly property real f: Math.min(0.2, 36 / Math.max(1, height))
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0; color: cuadricula.atYBeginning ? "white" : "transparent" }
                        GradientStop { position: mascaraRejilla.f; color: "white" }
                        GradientStop { position: 1 - mascaraRejilla.f; color: "white" }
                        GradientStop { position: 1; color: cuadricula.atYEnd ? "white" : "transparent" }
                    }
                }
            }
            GridView {
                id: cuadricula
                anchors.fill: parent
                clip: true
                model: modelo
                // Margen arriba y abajo: la primera y la última fila no quedan pegadas al borde
                topMargin: 8
                bottomMargin: 20
                // Celdas con la forma del destino (propTarjeta); las de pie, más estrechas para que quepan más
                readonly property real anchoIdeal: Math.max(150 * wh.u, Math.min(270 * wh.u, 190 * wh.u * wh.propTarjeta))
                readonly property int columnas: Math.max(2, Math.floor(width / anchoIdeal))
                cellWidth: Math.floor(width / columnas)
                cellHeight: Math.round((cellWidth - 12) / wh.propTarjeta) + 12
                boundsBehavior: Flickable.StopAtBounds
                layer.enabled: contentHeight > height
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskSource: mascaraRejilla
                    maskThresholdMin: 0
                    maskSpreadAtMin: 1
                }
                // Al llegar abajo pide la página siguiente
                onAtYEndChanged: if (atYEnd && contentHeight > height) wh.cargarMas()
                onContentHeightChanged: if (contentHeight > 0 && contentHeight <= height) wh.cargarMas()

                delegate: Item {
                    id: celda
                    required property int index
                    required property string wid
                    required property string mini
                    required property string pureza
                    // +18: difuminada hasta pasar el cursor; grabando o compartiendo, siempre
                    readonly property bool tapada: pureza !== "sfw" && (wh.expuesto || (aj.whDifuminar && !bajo))
                    width: cuadricula.cellWidth
                    height: cuadricula.cellHeight
                    readonly property bool elegida: wh.seleccion === index
                    readonly property bool bajo: zonaCelda.containsMouse
                    readonly property bool ya: wh.descargado(wid) !== ""

                    Rectangle {
                        id: marco
                        anchors.fill: parent
                        anchors.margins: 6
                        radius: 14 * wh.u
                        color: wh.raiz.conAlfa(wh.c.surface, 0.6)
                        border.color: celda.elegida ? wh.c.primary : wh.raiz.conAlfa(wh.c.primary, celda.bajo ? 0.7 : 0.15)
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
                        // Esquinas redondeadas con el shader de la galería (recorta como "cover")
                        Forma {
                            anchors.fill: parent
                            anchors.margins: marco.border.width
                            fuente: foto
                            radio: marco.radius - marco.border.width
                            relacion: foto.implicitHeight > 0 ? foto.implicitWidth / foto.implicitHeight : 3 / 2
                            desenfoque: celda.tapada ? 4.5 : 0
                            Behavior on desenfoque { NumberAnimation { duration: 160 } }
                            opacity: foto.status === Image.Ready ? 1 : 0
                            visible: opacity > 0
                            Behavior on opacity { NumberAnimation { duration: 180 } }
                        }

                        Rectangle {
                            visible: celda.pureza !== "sfw"
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.margins: 8
                            width: 34; height: 20; radius: 10
                            color: wh.raiz.conAlfa(wh.c.surface, 0.85)
                            border.color: wh.c.primary
                            Text { anchors.centerIn: parent; text: "+18"; color: wh.c.primary; font.pixelSize: 10; font.bold: true }
                        }
                        Rectangle {
                            visible: celda.ya
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.margins: 8
                            width: 22; height: 22; radius: 11
                            color: wh.c.primary
                            Text { anchors.centerIn: parent; text: "✓"; color: wh.c.primaryText; font.pixelSize: 12; font.bold: true }
                        }
                        Rectangle {
                            visible: wh.descargando === celda.wid
                            anchors.centerIn: parent
                            width: textoBajando.width + 20; height: 26; radius: 13
                            color: wh.raiz.conAlfa(wh.c.surface, 0.85)
                            Text { id: textoBajando; anchors.centerIn: parent; text: "Descargando…"; color: wh.c.primary; font.pixelSize: 11; font.bold: true }
                        }
                    }

                    MouseArea {
                        id: zonaCelda
                        anchors.fill: parent
                        anchors.margins: 6
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: wh.pedirSobre(containsMouse ? celda.index : -1)
                        onClicked: { wh.seleccion = celda.index; wh.sobre = -1; wh.raiz.soltarTeclado() }
                        onDoubleClicked: mouse => {
                            wh.seleccion = celda.index
                            var p = zonaCelda.mapToItem(wh.raiz.escenaItem, mouse.x, mouse.y)
                            wh.descargar(true, p.x, p.y)
                        }
                    }
                    // ★ favorito: siempre si lo es; si no, al pasar el cursor
                    Rectangle {
                        readonly property bool fav: wh.esFav(celda.wid)
                        visible: fav || celda.bajo || zonaEstrella.containsMouse
                        anchors.bottom: parent.bottom
                        anchors.right: parent.right
                        anchors.margins: 14
                        width: 28; height: 28; radius: 14
                        color: fav ? wh.c.primary : wh.raiz.conAlfa(wh.c.surface, zonaEstrella.containsMouse ? 0.95 : 0.8)
                        border.color: wh.c.primary
                        Text {
                            anchors.centerIn: parent
                            text: parent.fav ? "★" : "☆"
                            color: parent.fav ? wh.c.primaryText : wh.c.primary
                            font.pixelSize: 15
                        }
                        MouseArea {
                            id: zonaEstrella
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onContainsMouseChanged: if (containsMouse) wh.pedirSobre(celda.index)
                            onClicked: wh.alternarFav(celda.wid)
                        }
                    }
                }

                footer: Item {
                    width: cuadricula.width
                    height: wh.cargandoMas || (wh.pagina > 0 && wh.pagina < wh.ultima) ? 50 : 10
                    Text {
                        anchors.centerIn: parent
                        visible: wh.cargandoMas
                        text: "Cargando más…"
                        color: wh.c.surfaceText
                        opacity: 0.7
                        font.pixelSize: 12
                    }
                }
            }

            // Barra de desplazamiento fina
            Rectangle {
                visible: cuadricula.contentHeight > cuadricula.height
                anchors.right: parent.right
                anchors.rightMargin: -10
                width: 4
                radius: 2
                color: wh.raiz.conAlfa(wh.c.primary, 0.5)
                y: cuadricula.visibleArea.yPosition * cuadricula.height
                height: Math.max(30, cuadricula.visibleArea.heightRatio * cuadricula.height)
            }

            // Estados: buscando, error, vacío
            Column {
                anchors.centerIn: parent
                width: Math.min(parent.width - 40, 520)
                spacing: 14
                visible: wh.buscando || (wh.error !== "" && wh.datos.length === 0) || (wh.yaBusco && !wh.buscando && wh.error === "" && wh.datos.length === 0)
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: wh.buscando ? (wh.modo === "buscar" ? "Buscando en Wallhaven…" : "Cargando…")
                          : wh.error !== "" ? wh.error
                          : wh.modo === "favoritos" ? "Aún no tienes favoritos" + (wh.celular ? " de celular" : " de escritorio") + ". Marca la ☆ de un fondo para guardarlo aquí sin descargarlo." + (wh.adultos ? "" : " (Los +18 solo aparecen con +18 encendido.)")
                          : wh.modo === "descargados" ? "Aún no descargaste fondos de Wallhaven" + (wh.celular ? " de celular" : " de escritorio") + "." + (wh.adultos ? "" : " (Los +18 solo aparecen con +18 encendido.)")
                          : "Sin resultados. Prueba con otras palabras (en inglés) o con otras categorías."
                    color: wh.error !== "" && !wh.buscando ? wh.c.primary : wh.c.surfaceText
                    font.pixelSize: 15
                    font.bold: wh.error !== "" && !wh.buscando
                }
                Boton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: !wh.buscando && wh.error !== ""
                    texto: "Reintentar"
                    onPulsado: wh.buscar()
                }
            }
            // Error al cargar más (con resultados ya a la vista)
            Text {
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width - 40
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                visible: wh.error !== "" && wh.datos.length > 0
                text: wh.error
                color: wh.c.primary
                font.pixelSize: 12
                font.bold: true
            }
        }

        // ----- Vista grande, paleta y botones -----
        // Horizontal: la imagen arriba y debajo los datos. De pie: la imagen a la izquierda y los datos a su lado
        // (sin hueco a la derecha). La vista tiene la forma del destino y recorta la imagen como el fondo.
        Item {
            id: panelVista
            visible: !wh.bloqueada
            anchors.top: controles.bottom
            anchors.topMargin: 28
            anchors.right: parent.right
            width: Math.min((wh.dePie ? 820 : 640) * wh.u, caja.width * 0.55)
            height: childrenRect.height

            Rectangle {
                id: vista
                readonly property real altoMax: Math.min(560 * wh.u, caja.height - controles.height - 60)
                height: wh.dePie ? Math.round(altoMax) : Math.round(Math.min(parent.width / wh.propTarjeta, altoMax))
                width: wh.dePie ? Math.round(height * wh.propTarjeta) : parent.width
                radius: 24 * wh.u
                color: wh.raiz.conAlfa(wh.c.surface, 0.6)
                border.color: wh.c.primary
                border.width: 3
                // Imagen: la completa si ya está, si no la miniatura grande
                readonly property string fuente: {
                    wh.cambios
                    var it = wh.item
                    if (!it) return ""
                    var r = wh.descargado(it.id) || wh.previas[it.id] || it.grande || it.mini
                    return r ? "file://" + r : ""
                }
                Image {
                    id: grandeImg
                    visible: false
                    asynchronous: true
                    mipmap: true
                    sourceSize.width: 1280
                    source: vista.fuente
                }
                Forma {
                    anchors.fill: parent
                    anchors.margins: vista.border.width
                    fuente: grandeImg
                    radio: vista.radius - vista.border.width
                    relacion: grandeImg.implicitHeight > 0 ? grandeImg.implicitWidth / grandeImg.implicitHeight : 16 / 9
                    visible: grandeImg.status === Image.Ready && vista.fuente !== ""
                    desenfoque: wh.oculto18(wh.item) ? 6 : 0
                }
                Rectangle {
                    visible: wh.oculto18(wh.item)
                    z: 2                                    // encima de zonaVista (clic = verla en grande)
                    anchors.centerIn: parent
                    width: Math.min(parent.width - 24, filaOculta.implicitWidth + 16)
                    height: 34; radius: 17
                    color: wh.raiz.conAlfa(wh.c.surface, 0.9)
                    border.color: wh.c.primary
                    MouseArea { anchors.fill: parent }       // el clic en el aviso no abre el visor
                    Row {
                        id: filaOculta
                        anchors.verticalCenter: parent.verticalCenter
                        x: 12
                        spacing: 10
                        Text {
                            id: textoOculta
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, vista.width - 24 - 16 - 12 - 10 - mostrarIgualVista.width)
                            elide: Text.ElideRight
                            text: "+18 · difuminada mientras grabas o compartes"
                            color: wh.c.primary; font.pixelSize: 12; font.bold: true
                        }
                        Chip {
                            id: mostrarIgualVista
                            anchors.verticalCenter: parent.verticalCenter
                            height: 26
                            texto: "Mostrar igual"
                            onElegir: wh.mostrarIgualAhora()
                        }
                    }
                }
                // Clic: verla a pantalla completa en alta resolución
                MouseArea {
                    id: zonaVista
                    anchors.fill: parent
                    enabled: wh.item !== null
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: wh.abrirGrande()
                }
                Rectangle {
                    visible: wh.item !== null
                    opacity: zonaVista.containsMouse ? 1 : 0.75
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    anchors.margins: 14
                    width: textoAmpliar.width + 22; height: 26; radius: 13
                    color: wh.raiz.conAlfa(wh.c.surface, 0.85)
                    border.color: wh.c.primary
                    Text { id: textoAmpliar; anchors.centerIn: parent; text: "⤢ Clic para verla en grande"; color: wh.c.primary; font.pixelSize: 11; font.bold: true }
                }
                Text {
                    anchors.centerIn: parent
                    width: parent.width - 60
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    visible: !wh.item
                    text: wh.datos.length > 0 ? "Pasa el cursor por un fondo para verlo en grande.\nClic para elegirlo." : ""
                    color: wh.c.surfaceText
                    opacity: 0.7
                    font.pixelSize: 14
                }
                // Etiqueta si se está viendo otro distinto del elegido
                Rectangle {
                    visible: wh.sobre >= 0 && wh.sobre !== wh.seleccion && wh.seleccion >= 0
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.margins: 14
                    width: textoVistaPrevia.width + 20; height: 26; radius: 13
                    color: wh.raiz.conAlfa(wh.c.surface, 0.85)
                    Text { id: textoVistaPrevia; anchors.centerIn: parent; text: "Vista previa · clic para elegir"; color: wh.c.surfaceText; font.pixelSize: 11 }
                }
                Rectangle {
                    visible: wh.item !== null && wh.descargado(wh.item ? wh.item.id : "") !== ""
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: 14
                    width: textoYa.width + 22; height: 26; radius: 13
                    color: wh.c.primary
                    Text { id: textoYa; anchors.centerIn: parent; text: wh.textoYa(wh.item ? wh.descargado(wh.item.id) : ""); color: wh.c.primaryText; font.pixelSize: 11; font.bold: true }
                }
            }

          Column {
            id: infoVista
            x: wh.dePie ? vista.width + 24 : 0
            y: wh.dePie ? 0 : vista.height + 16
            width: wh.dePie ? panelVista.width - vista.width - 24 : panelVista.width
            spacing: 16

            // Datos del fondo
            Text {
                width: parent.width
                elide: Text.ElideRight
                visible: wh.item !== null
                text: {
                    var it = wh.item
                    if (!it) return ""
                    var l = [it.ancho + " × " + it.alto]
                    if (it.tam) l.push(wh.tam(it.tam))
                    l.push(it.tipo === "image/png" ? "PNG" : "JPG")
                    if (wh.nombreCategoria[it.categoria]) l.push(wh.nombreCategoria[it.categoria])
                    return l.join("  ·  ")
                }
                color: wh.c.surfaceText
                font.pixelSize: 15
                font.bold: true
            }

            // Etiquetas: clic = buscar más de esa (personaje, serie, persona, cosplay, tema…)
            Item {
                width: parent.width
                visible: wh.item !== null
                // Grabando o compartiendo, las de un +18 no se ven (pueden ser explícitas) ni se pueden pulsar
                opacity: wh.oculto18(wh.item) ? 0 : 1
                enabled: opacity > 0
                // Como mucho 3 filas (6 de pie: van al lado de la imagen, con más alto)
                height: Math.min(flujoEtq.implicitHeight, (wh.dePie ? 6 : 3) * 32 - 6)
                clip: true
                Flow {
                    id: flujoEtq
                    width: parent.width
                    spacing: 6
                    Text {
                        visible: wh.item !== null && !wh.etiquetas[wh.item.id]
                        height: 26
                        verticalAlignment: Text.AlignVCenter
                        text: wh.pidiendoEtq !== "" ? "Cargando etiquetas…" : "Etiquetas: deja el cursor quieto o haz clic en el fondo"
                        color: wh.c.surfaceText
                        opacity: 0.6
                        font.pixelSize: 12
                    }
                    Repeater {
                        model: wh.etiquetasDe(wh.item)
                        delegate: Rectangle {
                            id: etq
                            required property var modelData
                            readonly property bool destacada: wh.gruposDestacados.indexOf(modelData.categoria) >= 0
                            width: Math.min(textoE.implicitWidth + 22, panelVista.width)
                            height: 26
                            radius: 13
                            color: zonaE.containsMouse ? wh.c.primary
                                   : wh.raiz.conAlfa(destacada ? wh.c.primary : wh.c.surface, destacada ? 0.25 : 0.7)
                            border.color: wh.raiz.conAlfa(wh.c.primary, destacada ? 0.9 : 0.4)
                            Text {
                                id: textoE
                                anchors.centerIn: parent
                                width: parent.width - 22
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: etq.modelData.nombre
                                color: zonaE.containsMouse ? wh.c.primaryText : (etq.destacada ? wh.c.primary : wh.c.surfaceText)
                                font.pixelSize: 11
                                font.bold: etq.destacada
                            }
                            MouseArea {
                                id: zonaE
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: wh.buscarEtiqueta(etq.modelData)
                            }
                        }
                    }
                }
            }

            // Paleta que generaría matugen (de la miniatura: aproximada)
            Row {
                spacing: 14
                // Grabando o compartiendo con un +18 elegido no se calcula su paleta: la que quedaría sería de otro fondo
                visible: wh.item !== null
                opacity: wh.oculto18(wh.item) ? 0 : 1
                Repeater {
                    model: [{ n: "Primario", k: "primary" }, { n: "Secundario", k: "secondary" },
                            { n: "Terciario", k: "tertiary" }, { n: "Superficie", k: "surface" },
                            { n: "Texto", k: "surfaceText" }]
                    delegate: Column {
                        required property var modelData
                        spacing: 4
                        opacity: wh.raiz.pal ? 1 : 0.35
                        Behavior on opacity { NumberAnimation { duration: 250 } }
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 30; height: 30; radius: 15
                            color: wh.c[modelData.k]
                            border.color: wh.raiz.conAlfa(wh.c.surfaceText, 0.5)
                            border.width: 1.5
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: modelData.n
                            color: wh.c.surfaceText
                            opacity: 0.75
                            font.pixelSize: 10
                        }
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: wh.raiz.pal ? "Colores de tu escritorio con este fondo" : "Calculando colores…"
                    color: wh.c.surfaceText
                    opacity: 0.7
                    font.pixelSize: 11
                    leftPadding: 6
                    width: Math.max(0, infoVista.width - 5 * 44 - 20)
                    wrapMode: Text.WordWrap
                }
            }

            // Botones (actúan sobre el elegido con clic); bajan de línea si la columna es estrecha
            Flow {
                width: parent.width
                spacing: 10
                visible: wh.elegido !== null
                readonly property string ya: wh.elegido ? wh.descargado(wh.elegido.id) : ""
                readonly property bool deCelular: wh.elegido !== null && wh.elegido.alto > wh.elegido.ancho
                Boton {
                    visible: wh.elegido !== null && wh.raiz.puedeAplicar(wh.elegido.ancho, wh.elegido.alto)
                    principal: true
                    habilitado: wh.descargando === ""
                    texto: wh.descargando !== "" && wh.aplicarAlTerminar ? "Descargando…"
                           : parent.ya !== "" ? "Aplicar" : "Descargar y aplicar"
                    onPulsado: (x, y) => wh.descargar(true, x, y)
                }
                Boton {
                    visible: parent.ya === ""
                    principal: wh.formato === "celular"
                    habilitado: wh.descargando === ""
                    texto: wh.descargando !== "" && !wh.aplicarAlTerminar ? "Descargando…" : "Descargar"
                    onPulsado: wh.descargar(false, 0, 0)
                }
                Boton {
                    texto: wh.elegido && wh.esFav(wh.elegido.id) ? "★ En favoritos" : "☆ Favorito"
                    onPulsado: if (wh.elegido) wh.alternarFav(wh.elegido.id)
                }
                Boton {
                    texto: "Ver en la web"
                    onPulsado: {
                        if (!wh.elegido) return
                        // abrir-web.sh además trae la ventana del navegador al frente
                        Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/abrir-web.sh", "https://wallhaven.cc/w/" + wh.elegido.id])
                        wh.raiz.cerrar()
                    }
                }
            }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                visible: wh.aviso !== ""
                text: wh.aviso
                color: wh.avisoError ? wh.c.primary : wh.c.surfaceText
                font.pixelSize: 13
                font.bold: true
            }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                visible: wh.elegido === null && wh.datos.length > 0
                text: wh.raiz.formato === "monitores" && wh.raiz.selMon ? "Fondos " + (wh.raiz.selMon.vertical ? "verticales" : "horizontales") + " para «" + wh.raiz.nombreClaro(wh.raiz.selMon) + "» (" + wh.raiz.selMon.ancho + "×" + wh.raiz.selMon.alto + "). «Descargar y aplicar» lo pone solo en ese monitor."
                      : wh.raiz.formato === "celular" ? "Fondos para celular: se guardan en Imágenes → wallpapers → celular y no se usan en el escritorio. Clic para elegir; doble clic para descargar."
                                 : "Clic en un fondo para elegirlo; doble clic para descargarlo y aplicarlo."
                color: wh.c.surfaceText
                opacity: 0.6
                font.pixelSize: 12
            }
          }
        }
    }

    function verIndice(i) { cuadricula.positionViewAtIndex(i, GridView.Center) }
    function enfocarClave() { if (!wh.hayClave) campoClave.forceActiveFocus() }
    function ponerTexto(t) { campo.text = t; wh.texto = t }

    // ===== Visor a pantalla completa (alta resolución) =====
    property bool verGrande: false
    property bool zoom: false               // false = cabe en la pantalla; true = tamaño real (arrastrar para mover)
    function abrirGrande() {
        if (!wh.item) return
        wh.seleccion = wh.mostrado          // la imagen completa se pide para el elegido
        wh.sobre = -1
        wh.zoom = false
        wh.verGrande = true
        esperaPrevia.interval = 0
        esperaPrevia.restart()
    }
    function cerrarGrande() { wh.verGrande = false; wh.zoom = false; esperaPrevia.interval = 250 }
    function moverGrande(paso) {
        var n = wh.datos.length
        if (n === 0) return
        wh.seleccion = Math.max(0, Math.min(n - 1, wh.seleccion + paso))
        wh.zoom = false
        cuadricula.positionViewAtIndex(wh.seleccion, GridView.Contain)
    }
    // Teclas mientras se ve en grande (shell.qml se las pasa antes que nada)
    function teclaGrande(ev) {
        if (ev.key === Qt.Key_Escape) wh.cerrarGrande()
        else if (ev.key === Qt.Key_Left) wh.moverGrande(-1)
        else if (ev.key === Qt.Key_Right) wh.moverGrande(1)
        else if (ev.key === Qt.Key_Space) wh.zoom = !wh.zoom
        ev.accepted = true
    }

    Item {
        id: visor
        anchors.fill: parent
        z: 100
        opacity: wh.verGrande ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        readonly property var it: wh.elegido
        readonly property string fuente: {
            wh.cambios
            var t = visor.it
            if (!t) return ""
            var r = wh.descargado(t.id) || wh.previas[t.id] || t.grande || t.mini
            return r ? "file://" + r : ""
        }
        readonly property bool alta: visor.it !== null && (wh.descargado(visor.it.id) !== "" || !!wh.previas[visor.it.id])

        Rectangle { anchors.fill: parent; color: "#000000"; opacity: 0.97 }
        // Clic fuera de la imagen o clic derecho: cerrar
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: wh.cerrarGrande()
        }

        Flickable {
            id: lamina
            anchors.fill: parent
            anchors.topMargin: wh.zoom ? 0 : 64
            anchors.bottomMargin: wh.zoom ? 0 : 40
            anchors.leftMargin: wh.zoom ? 0 : 40
            anchors.rightMargin: wh.zoom ? 0 : 40
            clip: true
            interactive: wh.zoom
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: Math.max(width, imgVisor.width)
            contentHeight: Math.max(height, imgVisor.height)

            Image {
                id: imgVisor
                opacity: wh.oculto18(visor.it) ? 0 : 1
                asynchronous: true
                mipmap: true
                smooth: true
                source: visor.fuente
                // Cabe en la pantalla (agrandando la miniatura si aún no llegó la completa) o tamaño real
                readonly property real cabe: implicitWidth > 0 ? Math.min(lamina.width / implicitWidth, lamina.height / implicitHeight) : 1
                readonly property real anchoReal: visor.it && visor.it.ancho ? visor.it.ancho : implicitWidth
                readonly property real escala: wh.zoom ? anchoReal / Math.max(1, implicitWidth) : cabe
                width: implicitWidth * escala
                height: implicitHeight * escala
                x: Math.max(0, (lamina.contentWidth - width) / 2)
                y: Math.max(0, (lamina.contentHeight - height) / 2)
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: wh.zoom ? Qt.OpenHandCursor : Qt.CrossCursor
                    onClicked: m => {
                        if (m.button === Qt.RightButton) { wh.cerrarGrande(); return }
                        // Ampliar o reducir dejando bajo el cursor el mismo punto de la imagen
                        var rx = m.x / imgVisor.width, ry = m.y / imgVisor.height
                        var p = mapToItem(lamina, m.x, m.y)
                        wh.zoom = !wh.zoom
                        Qt.callLater(() => {
                            lamina.contentX = Math.max(0, Math.min(lamina.contentWidth - lamina.width, imgVisor.x + rx * imgVisor.width - p.x))
                            lamina.contentY = Math.max(0, Math.min(lamina.contentHeight - lamina.height, imgVisor.y + ry * imgVisor.height - p.y))
                        })
                    }
                }
            }
        }

        Text {
            id: textoVisorOculta
            visible: wh.oculto18(visor.it)
            anchors.centerIn: parent
            width: parent.width - 80
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: "Esta imagen es +18 y no se muestra mientras grabas o compartes la pantalla."
            color: wh.c.surfaceText
            font.pixelSize: 16
            font.bold: true
        }
        Chip {
            visible: wh.oculto18(visor.it)
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: textoVisorOculta.bottom
            anchors.topMargin: 16
            texto: "Mostrar igual"
            onElegir: wh.mostrarIgualAhora()
        }
        // Barra de arriba: datos, estado y cerrar
        Rectangle {
            anchors.top: parent.top
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.topMargin: 14
            width: Math.min(parent.width - 40, filaVisor.implicitWidth + 32)
            height: 38
            radius: 19
            color: wh.raiz.conAlfa(wh.c.surface, 0.88)
            border.color: wh.raiz.conAlfa(wh.c.primary, 0.6)
            Row {
                id: filaVisor
                anchors.centerIn: parent
                spacing: 14
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: visor.it ? visor.it.ancho + " × " + visor.it.alto + (visor.it.tam ? "  ·  " + wh.tam(visor.it.tam) : "") : ""
                    color: wh.c.surfaceText
                    font.pixelSize: 13
                    font.bold: true
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: imgVisor.status === Image.Loading ? "Cargando…"
                          : visor.alta ? (wh.zoom ? "Tamaño real" : "Alta resolución")
                          : "Bajando la imagen en alta resolución…"
                    color: wh.c.primary
                    font.pixelSize: 12
                    font.bold: true
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Clic: " + (wh.zoom ? "ajustar" : "tamaño real") + "  ·  ← → otro  ·  Esc cerrar"
                    color: wh.c.surfaceText
                    opacity: 0.7
                    font.pixelSize: 12
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 26; height: 26; radius: 13
                    color: zonaCerrarVisor.containsMouse ? wh.c.primary : "transparent"
                    border.color: wh.c.primary
                    Text { anchors.centerIn: parent; text: "✕"; color: zonaCerrarVisor.containsMouse ? wh.c.primaryText : wh.c.primary; font.pixelSize: 12; font.bold: true }
                    MouseArea { id: zonaCerrarVisor; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: wh.cerrarGrande() }
                }
            }
        }
    }

    // ----- Pestaña +18 sin desbloquear: no se ve nada de Wallhaven -----
    Column {
        visible: wh.bloqueada && !wh.pidiendoClave18 && !wh.cuentaAbierta
        anchors.centerIn: parent
        width: Math.min(parent.width - 80, 520)
        spacing: 16
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: wh.hayClave ? "La sección +18 está cerrada." : "La sección +18 necesita tu cuenta de Wallhaven."
            color: wh.c.surfaceText
            font.pixelSize: 16
            font.bold: true
        }
        Boton {
            anchors.horizontalCenter: parent.horizontalCenter
            principal: true
            texto: wh.hayClave ? "Desbloquear" : "Poner la clave"
            onPulsado: wh.entrar18()
        }
    }

    // ----- Contenido del desplegable «Filtros» (lo muestra la barra de arriba) -----
    // Las opciones de una sola elección cierran el desplegable; las que se suman (categorías, mínimo, difuminar) no.
    component Seccion: Column {
        property string titulo: ""
        default property alias chips: flujo.data
        width: parent ? parent.width : 300
        spacing: 8
        Text {
            text: parent.titulo
            color: wh.c.primary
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
                titulo: wh.en18 ? "ORIGEN" : "MOSTRAR"
                Repeater {
                    model: wh.en18 ? [{ n: "Wallhaven", k: "buscar" }, { n: "★ Favoritos", k: "favoritos" }, { n: "Descargados", k: "descargados" }]
                                   : [{ n: "Resultados", k: "buscar" }, { n: "★ Favoritos", k: "favoritos" }, { n: "Descargados", k: "descargados" }]
                    delegate: Chip {
                        required property var modelData
                        texto: modelData.n
                        activo: wh.modo === modelData.k
                        onElegir: { wh.cambiarModo(modelData.k); wh.cerrarMenu() }
                    }
                }
            }
            // A qué grupo va lo descargado (el mismo ajuste que los chips de Mis fondos y el chip del monitor)
            Seccion {
                titulo: "DESTINO"
                Repeater {
                    model: wh.raiz.formatos
                    delegate: Chip {
                        required property var modelData
                        texto: modelData.n
                        activo: wh.formato === modelData.k
                        onElegir: { wh.raiz.cambiarFormato(modelData.k); wh.cerrarMenu() }
                    }
                }
            }
            Seccion {
                visible: wh.modo === "buscar"
                titulo: "CATEGORÍA"
                Chip {
                    texto: "Todas"
                    activo: aj.whCategorias === "111"
                    onElegir: wh.todasCategorias()
                }
                // Se pueden marcar varias (al menos una)
                Repeater {
                    model: [{ n: "General", k: 0 }, { n: "Anime", k: 1 }, { n: "Personas", k: 2 }]
                    delegate: Chip {
                        required property var modelData
                        texto: modelData.n
                        activo: aj.whCategorias !== "111" && aj.whCategorias.charAt(modelData.k) === "1"
                        onElegir: {
                            // Desde «Todas», tocar una deja solo esa
                            if (aj.whCategorias === "111") { aj.whCategorias = ["100", "010", "001"][modelData.k]; esperaBuscar.interval = 250; esperaBuscar.restart() }
                            else wh.cambiarCategoria(modelData.k)
                        }
                    }
                }
            }
            Seccion {
                visible: wh.modo === "buscar"
                titulo: "ORDEN"
                Repeater {
                    model: wh.ordenes
                    delegate: Chip {
                        required property var modelData
                        texto: modelData.n
                        activo: aj.whOrden === modelData.k
                        // Relevancia solo tiene sentido con algo escrito
                        apagado: modelData.k === "relevance" && wh.texto.trim() === "" && wh.etiquetaId === 0
                        onElegir: {
                            if (apagado) { wh.raiz.avisar("Relevancia: escribe antes algo en el buscador"); return }
                            wh.cambiarOrden(modelData.k)
                            if (modelData.k !== "top") wh.cerrarMenu()      // Top deja elegir el periodo
                        }
                    }
                }
            }
            Seccion {
                visible: wh.modo === "buscar" && aj.whOrden === "top"
                titulo: "PERIODO"
                Repeater {
                    model: wh.periodos
                    delegate: Chip {
                        required property var modelData
                        texto: modelData.n
                        activo: aj.whPeriodo === modelData.k
                        onElegir: { wh.cambiarPeriodo(modelData.k); wh.cerrarMenu() }
                    }
                }
            }
            Seccion {
                visible: wh.modo === "buscar"
                titulo: "TAMAÑO MÍNIMO"
                Repeater {
                    model: [{ n: "Cualquiera", k: "cualquiera" },
                            { n: "Mi monitor" + (wh.minimoAqui !== "" ? " · " + wh.minimoAqui.replace("x", "×") : ""), k: "monitor" },
                            { n: "2K", k: "2k" }, { n: "4K", k: "4k" }]
                    delegate: Chip {
                        required property var modelData
                        texto: modelData.n
                        activo: wh.tamano === modelData.k
                        onElegir: { wh.cambiarTamano(modelData.k); wh.cerrarMenu() }
                    }
                }
            }
            Seccion {
                visible: wh.en18
                titulo: "CONTENIDO"
                Chip {
                    texto: wh.expuesto ? "Difuminar · grabando o compartiendo" : "Difuminar"
                    activo: aj.whDifuminar || wh.expuesto
                    onElegir: {
                        if (wh.expuesto) wh.raiz.avisar("Mientras grabas o compartes la pantalla, lo +18 siempre sale difuminado (se cambia en Personalizar)")
                        else aj.whDifuminar = !aj.whDifuminar
                    }
                }
                Chip {
                    texto: "Cuenta de Wallhaven"
                    activo: wh.cuentaAbierta
                    onElegir: {
                        wh.cerrarMenu()
                        wh.motivoClave = ""
                        wh.cuentaAbierta = !wh.cuentaAbierta
                        if (wh.cuentaAbierta && !wh.hayClave) campoClave.forceActiveFocus()
                        else wh.raiz.soltarTeclado()
                    }
                }
            }
        }
    }

    // ----- Contraseña del equipo para encender +18 -----
    Rectangle {
        id: panel18
        visible: opacity > 0
        opacity: wh.pidiendoClave18 ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 150 } }
        anchors.right: caja.right
        y: caja.y + 8                         // bajo la barra de arriba
        z: 51
        width: Math.min(400, caja.width)
        height: col18.implicitHeight + 40
        radius: 20
        color: wh.raiz.conAlfa(wh.c.surface, 0.96)
        border.color: wh.c.primary
        border.width: 1.5
        MouseArea { anchors.fill: parent }
        Column {
            id: col18
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 20
            spacing: 12
            Text {
                width: parent.width
                text: "Contenido +18"
                color: wh.c.surfaceText
                font.pixelSize: 16
                font.bold: true
            }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: "Escribe la contraseña de este equipo (la de iniciar sesión). Vale 2 horas; antes, si el equipo se suspende o se bloquea por inactividad, se vuelve a pedir."
                color: wh.c.surfaceText
                opacity: 0.85
                font.pixelSize: 12
            }
            Rectangle {
                width: parent.width
                height: 38
                radius: 19
                color: wh.raiz.conAlfa(wh.c.surface, 0.9)
                border.color: wh.raiz.conAlfa(wh.c.primary, campo18.activeFocus ? 1 : 0.5)
                TextInput {
                    id: campo18
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    verticalAlignment: TextInput.AlignVCenter
                    clip: true
                    echoMode: TextInput.Password
                    enabled: !wh.verificando18
                    color: wh.c.surfaceText
                    font.pixelSize: 13
                    Keys.onReturnPressed: wh.comprobar18(text)
                    Keys.onEnterPressed: wh.comprobar18(text)
                    Keys.onEscapePressed: wh.cancelar18()
                    Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: campo18.text === ""
                        text: wh.verificando18 ? "Comprobando…" : "Contraseña"
                        color: wh.c.surfaceText
                        opacity: 0.5
                        font.pixelSize: 13
                    }
                }
            }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                visible: wh.error18 !== ""
                text: wh.error18
                color: wh.c.primary
                font.pixelSize: 12
                font.bold: true
            }
            Row {
                spacing: 10
                Boton {
                    principal: true
                    habilitado: !wh.verificando18
                    texto: wh.verificando18 ? "Comprobando…" : "Desbloquear"
                    onPulsado: wh.comprobar18(campo18.text)
                }
                Boton {
                    texto: "Cancelar"
                    onPulsado: wh.cancelar18()
                }
            }
        }
    }

    // ----- Cuenta: clave de API de Wallhaven (para +18) -----
    Rectangle {
        id: panelCuenta
        visible: opacity > 0
        opacity: wh.cuentaAbierta ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 150 } }
        anchors.right: caja.right
        y: caja.y + 8                         // bajo la barra de arriba
        z: 50
        width: Math.min(460, caja.width)
        height: colCuenta.implicitHeight + 40
        radius: 20
        color: wh.raiz.conAlfa(wh.c.surface, 0.96)
        border.color: wh.c.primary
        border.width: 1.5
        MouseArea { anchors.fill: parent }      // que un clic dentro no llegue a lo de debajo
        Column {
            id: colCuenta
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 20
            spacing: 12
            Text {
                width: parent.width
                text: "Cuenta de Wallhaven"
                color: wh.c.surfaceText
                font.pixelSize: 16
                font.bold: true
            }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: wh.hayClave
                      ? "Tu clave está guardada. Solo se usa en la pestaña +18."
                      : "Para ver fondos +18 hace falta una cuenta de Wallhaven (mayor de edad) con el contenido +18 activado en sus ajustes. Copia tu clave de API en wallhaven.cc → Settings → Account → API Key y pégala aquí. Se guarda solo en este equipo."
                color: wh.c.surfaceText
                opacity: 0.85
                font.pixelSize: 12
            }
            Rectangle {
                visible: !wh.hayClave
                width: parent.width
                height: 38
                radius: 19
                color: wh.raiz.conAlfa(wh.c.surface, 0.9)
                border.color: wh.raiz.conAlfa(wh.c.primary, campoClave.activeFocus ? 1 : 0.5)
                TextInput {
                    id: campoClave
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    verticalAlignment: TextInput.AlignVCenter
                    clip: true
                    echoMode: TextInput.Password
                    color: wh.c.surfaceText
                    font.pixelSize: 13
                    maximumLength: 64
                    Keys.onReturnPressed: wh.guardarClave(text)
                    Keys.onEnterPressed: wh.guardarClave(text)
                    Keys.onEscapePressed: { wh.cuentaAbierta = false; text = ""; wh.raiz.soltarTeclado(); if (wh.en18 && !wh.adultos) wh.raiz.cambiarPestana("wallhaven") }
                    Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: campoClave.text === ""
                        text: "Clave de API"
                        color: wh.c.surfaceText
                        opacity: 0.5
                        font.pixelSize: 13
                    }
                }
            }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                visible: wh.motivoClave !== ""
                text: wh.motivoClave
                color: wh.c.primary
                font.pixelSize: 12
                font.bold: true
            }
            Row {
                spacing: 10
                Boton {
                    visible: !wh.hayClave
                    principal: true
                    habilitado: !wh.guardandoClave
                    texto: wh.guardandoClave ? "Comprobando…" : "Guardar clave"
                    onPulsado: wh.guardarClave(campoClave.text)
                }
                Boton {
                    visible: wh.hayClave
                    texto: "Quitar clave"
                    onPulsado: wh.quitarClave()
                }
                Boton {
                    texto: "Cerrar"
                    onPulsado: {
                        wh.cuentaAbierta = false; campoClave.text = ""; wh.raiz.soltarTeclado()
                        if (wh.en18 && !wh.adultos) {
                            if (wh.hayClave) wh.cambiarAdultos(); else wh.raiz.cambiarPestana("wallhaven")
                        }
                    }
                }
            }
        }
    }
    readonly property bool escribiendo: campo.activeFocus
}
