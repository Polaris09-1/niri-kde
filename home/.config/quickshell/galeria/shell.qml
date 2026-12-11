//@ pragma IconTheme Papirus-Dark
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import Qt.labs.folderlistmodel

// Galería de fondos: carrusel infinito, ancho y centrado. Tarjetas laterales en paralelogramo (solo se
// inclina el marco) que pierden opacidad y nitidez con la distancia; la del centro se endereza y crece.
// Detrás, la imagen fija difuminada del fondo elegido. Vídeo/GIF solo en la tarjeta del centro.
// Debajo, el nombre, la paleta de matugen y la maqueta de la barra.
// Solo corre mientras se usa (la lanza ~/.local/bin/galeria-abrir.sh): al arrancar se abre y al ocultarse termina.
// No se recarga: toma los colores al arrancar, y una recarga de matugen la abriría otra vez justo tras aplicar un fondo.
Scope {
    id: root

    Component.onCompleted: {
        Quickshell.watchFiles = false
        Principal.pedirEnfocada(n => {
            root.salida = n
            root.arrancando = true
            root.revisarArranque()
            esperaArranque.start()
        })
    }
    // Abrir cuando ya se sabe qué fondo es, está la lista y se leyó la caché de fotogramas: si no, se vería
    // la primera tarjeta y luego un salto, o tarjetas vacías
    property bool arrancando: false
    function revisarArranque() {
        if (root.arrancando && root.actual !== "" && root.lista.length > 0 && root.cacheLeida && root.medidasListas) root.abrir()
    }
    // Sin fondos o sin fondo actual también se abre
    Timer { id: esperaArranque; interval: 500; onTriggered: if (root.arrancando) root.abrir() }

    // ===== Ajustes =====
    property string carpeta: Quickshell.env("HOME") + "/Pictures/wallpapers"
    property string script: Quickshell.env("HOME") + "/.local/bin/wallpaper.sh"
    // Forma del carrusel según la distancia al centro (0, 1, 2, 3, 4 tarjetas), en px a 1920x1080.
    // Entre dos valores se interpola: cada tarjeta cambia de forma de manera continua al moverse.
    // Celular: tarjetas de pie (9:16) y más juntas
    readonly property bool celular: wallhaven.celular
    readonly property var tablaX:          root.celular ? [0, 330, 500, 640, 760] : [0, 560, 793, 984, 1141]
    readonly property var anchoBase:       root.celular ? [300, 150, 125, 105, 88] : [760, 240, 195, 160, 130]
    readonly property var altoBase:        root.celular ? [533, 266, 222, 186, 156] : [428, 320, 265, 215, 175]
    // En Monitores la tarjeta del centro tiene la forma de ese monitor (cabe en una caja algo más ancha que la de siempre)
    readonly property real propCentro: root.formato === "monitores" && root.selMon ? root.selMon.ancho / root.selMon.alto : 0
    readonly property var tablaAncho: root.propCentro > 0
        ? [Math.min(anchoBase[0] * 1.15, altoBase[0] * root.propCentro)].concat(anchoBase.slice(1)) : anchoBase
    readonly property var tablaAlto: root.propCentro > 0
        ? [Math.min(altoBase[0], anchoBase[0] * 1.15 / root.propCentro)].concat(altoBase.slice(1)) : altoBase
    readonly property var tablaSesgo:      [0, 0.24, 0.24, 0.24, 0.24]
    readonly property var tablaRadio:      [26, 20, 18, 16, 14]
    readonly property var tablaOpacidad:   [1, 0.9, 0.62, 0.34, 0]
    readonly property var tablaDesenfoque: [0, 0.8, 1.7, 2.6, 3.4]
    readonly property real anchoCentro: tablaAncho[0] * root.u
    readonly property real altoCentro: tablaAlto[0] * root.u
    readonly property real margenSombra: 36 * root.u
    property int tarjetasPorLado: 4         // como máximo (sin repetir fondos)
    property int duracionMovimiento: 450
    property real desenfoqueFondo: 6        // niveles de mipmap de la imagen de atrás
    property real tinteFondo: 0.5           // cuánto oscurece el color de superficie al fondo

    // ===== Estado =====
    property bool abierto: false
    property bool aplicando: false
    property var comandoAplicar: []
    property string actual: ""              // fondo aplicado ahora
    readonly property real escalaPantalla: ventana.screen && ventana.screen.devicePixelRatio > 0 ? ventana.screen.devicePixelRatio : 1
    readonly property real u: Math.max(0.5, Math.min(ventana.width / 1920, ventana.height / 1080))
    // ===== Carrusel infinito =====
    // "objetivo" es un índice SIN límite (… -1, 0, 1, 2 …); la tarjeta real es objetivo mod n.
    // Así, después del último viene el primero (y al revés) sin rebobinar: el carrusel solo
    // sigue avanzando. carrusel.pos persigue a objetivo con animación.
    readonly property int n: root.lista.length
    property int objetivo: 0
    property bool animar: true
    readonly property int indice: root.n > 0 ? root.mod(root.objetivo, root.n) : -1
    // Ranuras de tarjetas: nunca más que fondos (con 1 o 2 no se repite ninguno)
    readonly property int ranuras: Math.min(root.n, 2 * root.tarjetasPorLado + 1)
    // Ventana visible alrededor de pos: [pos - margen, pos - margen + ranuras)
    readonly property real margenVentana: Math.floor((root.ranuras - 1) / 2) + 0.5
    function mod(a, m) { return ((a % m) + m) % m }
    function tabla(t, a) {
        var i = Math.min(Math.floor(a), t.length - 2)
        return t[i] + (t[i + 1] - t[i]) * (a - i)
    }
    function rutaEn(i) { return i >= 0 && i < root.lista.length ? root.lista[i] : "" }
    function mover(paso) { if (root.n > 1) root.objetivo += paso }
    // Ir a la tarjeta i por el camino más corto (dando la vuelta si hace falta)
    function irA(i) {
        if (root.n < 1 || i < 0 || i >= root.n) return
        var d = root.mod(i - root.indice, root.n)
        if (d > root.n / 2) d -= root.n
        root.objetivo += d
    }

    // La tarjeta seleccionada (la del centro): de ella salen el título, la paleta,
    // el fondo difuminado y el contador. Pasar el cursor por otra NO cambia nada.
    property string elegido: root.rutaEn(root.indice)
    // En la pestaña Wallhaven: el fondo bajo el cursor o el elegido de allí (su miniatura grande)
    readonly property string vista: (root.pestana === "wallhaven" || root.pestana === "adultos") && wallhaven.vistaRuta !== "" ? wallhaven.vistaRuta
                                  : root.pestana === "movimiento" && movimiento.vistaRuta !== "" ? movimiento.vistaRuta : root.elegido

    // ===== Pestañas: "fondos" (carrusel), "wallhaven", "movimiento" y "adultos" (+18) =====
    // +18 usa el mismo Wallhaven.qml con +18 encendido; la pestaña Wallhaven siempre va sin +18.
    // +18 solo existe con «Sección +18» encendida en Personalizar, y Tab no entra en ella.
    property string pestana: "fondos"
    readonly property bool enFondos: root.pestana === "fondos"
    readonly property var ordenPestanas: ["fondos", "wallhaven", "movimiento"]
    readonly property var nombresPestana: ({ fondos: "Mis fondos", wallhaven: "Wallhaven", movimiento: "En movimiento", adultos: "+18" })
    readonly property var pestanasVisibles: root.ordenPestanas.concat(wallhaven.seccion18 ? ["adultos"] : [])
                                            .map(k => ({ k: k, n: root.nombresPestana[k] }))
    function siguientePestana(atras) {
        var i = root.ordenPestanas.indexOf(root.pestana)
        if (i < 0) i = 1                                  // desde +18, como si fuera Wallhaven
        var n = root.ordenPestanas.length
        return root.ordenPestanas[(i + (atras ? n - 1 : 1)) % n]
    }
    function cambiarPestana(p) {
        if (root.ordenPestanas.indexOf(p) < 0 && !(p === "adultos" && wallhaven.seccion18)) return
        var antes = root.pestana
        root.desplegable = ""
        root.menuMover = false
        root.pestana = p
        if (p === "adultos") wallhaven.entrar18()
        else if (antes === "adultos") wallhaven.salir18()
        if (p === "wallhaven") wallhaven.activar()
        if (p === "movimiento") movimiento.activar()
        root.soltarTeclado()
    }
    // Monitores sin fondos: a Wallhaven con la forma del monitor elegido (el destino ya es Monitores)
    function buscarParaMonitor() {
        if (wallhaven.modo !== "buscar") wallhaven.cambiarModo("buscar")
        root.cambiarPestana("wallhaven")
    }
    function ponerSeccion18(v) {
        wallhaven.seccion18 = v
        if (!v && root.pestana === "adultos") root.cambiarPestana("wallhaven")
    }

    // ===== Barra de arriba: desplegable abierto ("" | monitor | filtros | personalizar) =====
    property string desplegable: ""
    property Item huecoBuscador: null       // donde se cuelgan los buscadores de Wallhaven y En movimiento
    property real bajoBarra: 0              // y del borde de abajo de la barra (para colocar lo de debajo)

    // ===== «Sin animaciones» de Ajustes → Apariencia: las animaciones nuevas duran 0 =====
    property bool sinAnimaciones: false
    FileView {
        path: Quickshell.env("HOME") + "/.config/quickshell/ajustes/ajustes.json"
        printErrors: false
        onLoaded: { try { root.sinAnimaciones = JSON.parse(text())["niri.ap.anim"] === "no" } catch (e) { root.sinAnimaciones = false } }
    }
    function dur(ms) { return root.sinAnimaciones ? 0 : ms }

    // ===== Mis fondos: buscar por el nombre (filtra la ruleta) =====
    property string filtroNombre: ""
    function normalizar(t) { return t.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[-_.]+/g, " ") }
    function pasaFiltro(r) {
        var f = root.normalizar(root.filtroNombre.trim())
        if (f === "") return true
        var b = r.slice(r.lastIndexOf("/") + 1)
        var pto = b.lastIndexOf(".")
        return root.normalizar(pto > 0 ? b.slice(0, pto) : b).indexOf(f) >= 0
    }
    // Escritorio · Monitores · Celular: uno solo para las 3 pestañas. Monitores es para los que no son el principal:
    // al entrar, el chip va al primer externo (el principal siempre es Escritorio)
    function cambiarFormato(f) {
        if (f === "monitores") {
            var ext = root.monitores.filter(m => !m.principal)
            if (ext.length > 0 && !ext.some(m => m.conector === root.monSel)) root.monSel = ext[0].conector
        }
        if (f === "celular" && root.desplegable === "monitor") root.desplegable = ""     // su chip se oculta
        wallhaven.cambiarFormato(f)
    }
    // Visor a pantalla completa de la pestaña a la vista
    readonly property bool visorAbierto: ((root.pestana === "wallhaven" || root.pestana === "adultos") && wallhaven.verGrande)
                                         || (root.pestana === "movimiento" && movimiento.verGrande)
    function soltarTeclado() { teclado.forceActiveFocus() }
    property Item escenaItem: escena

    property var paletas: ({})              // ruta -> colores de matugen
    property var fotogramas: ({})           // vídeo/GIF -> imagen fija (la saca fondo-fotograma.sh)

    // Vídeo o GIF: se previsualiza con un fotograma; imagen: ella misma
    function esAnimado(ruta) { return /\.(mp4|webm|mkv|mov|gif)$/i.test(ruta) }
    function imagenDe(ruta) {
        if (ruta === "" || !esAnimado(ruta)) return ruta
        return root.fotogramas[ruta] || ""
    }
    function urlDe(ruta) { var r = imagenDe(ruta); return r !== "" ? "file://" + r : "" }
    property var pal: paletas[vista] || null

    Colors { id: tema }
    readonly property QtObject colores: c

    // Colores que se muestran: los del fondo elegido (animados)
    QtObject {
        id: c
        property color surface: root.pal ? root.pal.surface : tema.surface
        property color surfaceText: root.pal ? root.pal.surfaceText : tema.surfaceText
        property color primary: root.pal ? root.pal.primary : tema.primary
        property color primaryText: root.pal ? root.pal.primaryText : tema.primaryText
        property color secondary: root.pal ? root.pal.secondary : tema.secondary
        property color tertiary: root.pal ? root.pal.tertiary : tema.secondary
        Behavior on surface { ColorAnimation { duration: 500 } }
        Behavior on surfaceText { ColorAnimation { duration: 500 } }
        Behavior on primary { ColorAnimation { duration: 500 } }
        Behavior on primaryText { ColorAnimation { duration: 500 } }
        Behavior on secondary { ColorAnimation { duration: 500 } }
        Behavior on tertiary { ColorAnimation { duration: 500 } }
    }

    function conAlfa(col, a) { return Qt.rgba(col.r, col.g, col.b, a) }

    function bonito(nombre) {
        // Descargado de Wallhaven: su código, tal cual
        var w = /^wallhaven-([a-z0-9]+)$/.exec(nombre)
        if (w) return "Wallhaven · " + w[1]
        var mb = /^motionbgs-([a-z0-9-]+)$/.exec(nombre)
        if (mb) nombre = mb[1]
        // Sin la marca de la web de descarga al final ("-moewalls-com")
        return nombre.replace(/(-mp4)?[-_]+\w+[-_]com$/i, "").replace(/[-_]+/g, " ")
            .split(" ").map(p => p.charAt(0).toUpperCase() + p.slice(1)).join(" ")
    }

    // ===== Atajo: qs -c galeria ipc call galeria toggle =====
    IpcHandler {
        target: "galeria"
        function toggle(): void {
            if (root.abierto) root.cerrar()
            else Principal.pedirEnfocada(n => { root.salida = n; root.abrir() })
        }
        // Para probar: aplica la tarjeta i como si se hiciera clic en (x, y)
        function aplicar(i: int, x: int, y: int): void {
            if (i < 0 || i >= root.lista.length) return
            root.aplicar(root.lista[i], x, y)
        }
        // Para probar: selecciona (centra) la tarjeta i, sin aplicar
        function elegir(i: int): void { root.irA(i) }
        // Para probar el carrusel infinito: avanza (+) o retrocede (-) varias tarjetas
        function mover(pasos: int): string { root.mover(pasos); return root.indice + " " + root.objetivo }
        function info(): string {
            return JSON.stringify({ abierto: root.abierto, actual: root.actual, fondos: root.fondos, lista: root.lista, formato: root.formato,
                                    medidas: Object.keys(root.medidas).length, pestana: root.pestana,
                                    indice: root.indice, objetivo: root.objetivo, pos: carrusel.pos,
                                    ranuras: root.ranuras, animada: previaAnim.info(), elegido: root.elegido,
                                    vista: root.vista, titulo: titulo.text, contador: contador.text,
                                    previa: (fondoAtras.usarA ? imgA : imgB).source.toString(),
                                    paleta: root.pal ? root.pal.primary : null,
                                    fotogramas: root.fotogramas, transicion: ajustesFondo.transicion,
                                    duracion: ajustesFondo.duracion, monitores: root.monitores, monSel: root.monSel, actualAqui: root.actualAqui })
        }
        // Pestañas: fondos | wallhaven
        function pestana(p: string): string { root.cambiarPestana(p); return root.pestana }
        // Barra de arriba: abrir un desplegable ("filtros" | "personalizar" | "-" para cerrarlo), buscar en Mis fondos, Sección +18
        function menu(m: string): string { root.desplegable = m === "-" ? "" : m; return root.desplegable }
        // Chip del monitor: número como el atajo (1 = el primero; el siguiente al último = Celular)
        function monitorN(n: int): string { root.elegirNumero(n - 1); return root.formato + " " + root.monSel }
        function filtrar(t: string): int { root.filtroNombre = t === "-" ? "" : t; return root.n }
        function seccion18(si: string): string { root.ponerSeccion18(si === "si"); return JSON.stringify(root.pestanasVisibles.map(p => p.k)) }
        // Wallhaven (para probar): buscar texto ("-" = nada), estado, elegir el resultado i, descargar el elegido
        function whBuscar(t: string): void {
            root.cambiarPestana("wallhaven")
            wallhaven.ponerTexto(t === "-" ? "" : t)
            wallhaven.buscar()
        }
        function whInfo(): string {
            return JSON.stringify({ texto: wallhaven.texto, buscando: wallhaven.buscando, error: wallhaven.error,
                                    resultados: wallhaven.datos.length, pagina: wallhaven.pagina, ultima: wallhaven.ultima,
                                    total: wallhaven.total, seleccion: wallhaven.seleccion, sobre: wallhaven.sobre,
                                    elegido: wallhaven.elegido ? wallhaven.elegido.id : "", vista: root.vista,
                                    previas: wallhaven.previas, descargando: wallhaven.descargando, aviso: wallhaven.aviso,
                                    descargados: root.descargados, minimo: wallhaven.minimo,
                                    miniaturas: wallhaven.datos.filter(d => d.mini !== "").length,
                                    hayClave: wallhaven.hayClave, adultos: wallhaven.adultos,
                                    expuesto: root.expuesto, grabando: root.grabando, compartiendo: root.compartiendo,
                                    forzado: wallhaven.expuesto, difuminarExpuesto: wallhaven.difuminarExpuesto,
                                    mostrarIgual: wallhaven.mostrarIgual,
                                    desbloqueado18: wallhaven.desbloqueado18, pidiendo18: wallhaven.pidiendoClave18,
                                    error18: wallhaven.error18, modo: wallhaven.modo, etiquetaId: wallhaven.etiquetaId, favs: Object.keys(wallhaven.favs).length, formato: wallhaven.celular ? "celular" : "escritorio",
                                    cuenta: wallhaven.cuentaAbierta, motivoClave: wallhaven.motivoClave })
        }
        // Panel de la cuenta (la clave nunca entra por aquí: solo se escribe en su campo)
        function whCuenta(abrir: string): void {
            wallhaven.cuentaAbierta = abrir === "si"
            if (wallhaven.cuentaAbierta) wallhaven.enfocarClave()
        }
        function whElegir(i: int): void { wallhaven.seleccion = i }
        function whVer(i: int): void { wallhaven.verIndice(i) }
        function whDescargar(aplicar: string): void {
            var p = root.escenaItem
            wallhaven.descargar(aplicar === "si", p.width / 2, p.height / 2)
        }
        function whMas(): void { wallhaven.cargarMas() }
        function whFormato(f: string): void { root.cambiarFormato(f) }
        // Para probar los filtros de Wallhaven: orden (toplist|date_added|random|views|favorites|top|hot|relevance),
        // periodo (1d|1w|1M), tamaño (cualquiera|monitor|2k|4k), categorías ("111" = Todas)
        function whOrden(o: string): void { wallhaven.cambiarOrden(o) }
        function whPeriodo(p: string): void { wallhaven.cambiarPeriodo(p) }
        function whTamano(t: string): void { wallhaven.cambiarTamano(t) }
        function whTodas(): void { wallhaven.todasCategorias() }
        function whFiltros(): string {
            return JSON.stringify({ peticion: JSON.parse(wallhaven.peticion(1)), tamano: wallhaven.tamano, total: wallhaven.total,
                                    datos: wallhaven.datos.length, numFiltros: wallhaven.numFiltros, buscando: wallhaven.buscando, error: wallhaven.error })
        }
        function whModo(m: string): void { wallhaven.cambiarModo(m) }
        // Pruebas: «si»/«no» = interruptor de Personalizar; «mostrar» = botón «Mostrar igual» del aviso
        function whDifuminarExpuesto(v: string): string {
            if (v === "si" || v === "no") wallhaven.difuminarExpuesto = v === "si"
            else if (v === "mostrar") wallhaven.mostrarIgualAhora()
            return JSON.stringify({ difuminarExpuesto: wallhaven.difuminarExpuesto, mostrarIgual: wallhaven.mostrarIgual, forzado: wallhaven.expuesto })
        }
        function whGrande(si: string): string { if (si === "si") wallhaven.abrirGrande(); else wallhaven.cerrarGrande(); return String(wallhaven.verGrande) }
        function whZoom(): string { wallhaven.zoom = !wallhaven.zoom; return String(wallhaven.zoom) }
        function whEtiquetas(): string { var it = wallhaven.item; return JSON.stringify(it ? wallhaven.etiquetasDe(it) : []) }
        function whBuscarEtiqueta(n: int): string {
            var l = wallhaven.etiquetasDe(wallhaven.item)
            if (n < 0 || n >= l.length) return "no hay"
            wallhaven.buscarEtiqueta(l[n])
            return l[n].nombre
        }
        // En movimiento (MotionBGS)
        function mvBuscar(t: string): void { root.cambiarPestana("movimiento"); movimiento.ponerTexto(t === "-" ? "" : t); movimiento.buscar() }
        function mvSeccion(r: string): void { root.cambiarPestana("movimiento"); movimiento.elegirSeccion(r) }
        function mvModo(m: string): void { root.cambiarPestana("movimiento"); movimiento.cambiarModo(m) }
        function mvElegir(i: int): void { movimiento.seleccion = i }
        function mvSobre(i: int): void { movimiento.sobre = i }
        function mvDescargar(aplicar: string): void {
            var p = escena
            movimiento.descargar(aplicar === "si", p.width / 2, p.height / 2)
        }
        function mvGrande(si: string): string { if (si === "si") movimiento.abrirGrande(); else movimiento.cerrarGrande(); return String(movimiento.verGrande) }
        function mvEtiqueta(n: int): string {
            var p = movimiento.previaDe(movimiento.item)
            if (!p || n < 0 || n >= p.etiquetas.length) return "no hay"
            movimiento.buscarEtiqueta(p.etiquetas[n])
            return p.etiquetas[n].nombre
        }
        function mvFav(i: int): string { var d = movimiento.datos[i]; if (d) movimiento.alternarFav(d.id); return JSON.stringify(movimiento.favs) }
        function mvInfo(): string {
            var it = movimiento.item
            return JSON.stringify({ modo: movimiento.modo, ruta: movimiento.ruta, rutaActual: movimiento.rutaActual,
                                    texto: movimiento.texto, etiqueta: movimiento.etiqueta, buscando: movimiento.buscando,
                                    error: movimiento.error, resultados: movimiento.datos.length, pagina: movimiento.pagina,
                                    ultima: movimiento.ultima, miniaturas: movimiento.datos.filter(d => d.mini).length,
                                    seleccion: movimiento.seleccion, sobre: movimiento.sobre, item: it ? it.id : "",
                                    previa: it ? movimiento.previaDe(it) : null, descargando: movimiento.descargando,
                                    aviso: movimiento.aviso, descargadosMb: root.descargadosMb, vista: root.vista,
                                    verGrande: movimiento.verGrande, celular: movimiento.celular, favs: Object.keys(movimiento.favs).length })
        }
        // Monitores: elegir uno (conector), "Igual que el escritorio", sacar los colores de él
        function monitor(conector: string): string { root.monSel = conector; return root.monSel }
        function igualQueEscritorio(): void { root.igualQueEscritorio(root.selMon) }
        function coloresDe(conector: string): void { root.elegirColores(root.monitores.find(m => m.conector === conector) || null) }
        function whFav(i: int): string { var d = wallhaven.datos[i]; if (d) wallhaven.alternarFav(d.id); return JSON.stringify(wallhaven.favs) }
        // Para probar: pulsa "Borrar" sobre el fondo elegido (la primera vez pregunta, la segunda lo manda a la papelera)
        function borrarElegido(): string { root.borrar(root.elegido); return root.porBorrar + "|" + root.aviso }
        // Para probar: «⋯ → Mover a…» con el fondo elegido (escritorio|monitores|celular)
        function moverElegido(grupo: string): string { var r = root.elegido; root.moverAGrupo(r, grupo); return r }
        function menuMover(): bool { root.menuMover = !root.menuMover; return root.menuMover }
        // Para probar el candado: pulsa el chip +18 (pide la contraseña si no está desbloqueado)
        function wh18(): void { root.cambiarPestana(root.pestana === "adultos" ? "wallhaven" : "adultos") }

        // Para probar: forma actual de cada tarjeta visible, ordenadas de izquierda a derecha
        function tarjetas(): string {
            var l = []
            for (var i = 0; i < repetidor.count; i++) {
                var t = repetidor.itemAt(i)
                if (!t || !t.visible) continue
                l.push({ logica: t.logica, d: +t.d.toFixed(3), cx: Math.round(t.cx), ancho: Math.round(t.ancho),
                         alto: Math.round(t.alto), sesgo: +t.sesgo.toFixed(3), opacidad: +t.opacity.toFixed(2),
                         desenfoque: +t.desenfoque.toFixed(2),
                         archivo: t.filePath.split("/").pop() })
            }
            l.sort((a, b) => a.d - b.d)
            return JSON.stringify(l)
        }
    }

    property string salida: ""        // monitor donde se abrió (el enfocado)
    Connections {
        target: Quickshell
        function onScreensChanged() { if (root.abierto) root.cerrar() }
    }

    function abrir() {
        root.arrancando = false
        esconder.stop()
        root.aplicando = false
        // Empieza en el fondo actual, sin animar el salto. Antes de "abierto": así la vista previa
        // recibe directamente esta tarjeta y no la primera de la lista
        for (var i = 0; i < root.lista.length; i++) {
            if (root.lista[i] === root.actualAqui) {
                root.animar = false
                root.objetivo = i
                root.animar = true
                break
            }
        }
        ventana.visible = true
        root.abierto = true
        calcularPaleta.restart()
        teclado.forceActiveFocus()
    }

    function cerrar() {
        root.desplegable = ""
        wallhaven.bloquear18()          // +18 se apaga y la próxima vez vuelve a pedir la contraseña
        wallhaven.cerrarGrande()
        movimiento.cerrarGrande()
        root.abierto = false
        esconder.restart()
    }

    // ===== ¿Se ve la pantalla desde fuera? Grabación (grabar.sh) o pantalla compartida (niri: casts) =====
    // Mientras tanto lo +18 de Wallhaven sale difuminado siempre (aunque «Difuminar» esté apagado o el cursor
    // esté encima), también en la vista grande, y el visor no lo enseña. Se cuenta de más antes que de menos.
    readonly property bool expuesto: root.grabando || root.compartiendo
    property bool grabando: false
    property bool compartiendo: false
    FileView {
        id: estadoGrabacion
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/grabacion/estado.json"
        printErrors: false
        onLoaded: { try { root.grabando = JSON.parse(text()).estado === "grabando" } catch (e) { root.grabando = false } }
        onLoadFailed: root.grabando = false
    }
    // grabar.sh reemplaza el archivo de golpe (mv): se relee cada segundo en vez de vigilarlo
    Timer { interval: 1000; repeat: true; running: true; triggeredOnStart: true; onTriggered: estadoGrabacion.reload() }
    Process {
        id: pCasts
        property bool otra: false
        function pedir() { if (running) otra = true; else running = true }
        command: ["niri", "msg", "-j", "casts"]
        stdout: StdioCollector {
            onStreamFinished: { try { root.compartiendo = JSON.parse(text).length > 0 } catch (e) {} }
        }
        onExited: if (otra) { otra = false; running = true }
    }
    // niri avisa de los casts en su flujo de eventos (CastsChanged, CastStartedOrChanged, CastStopped)
    Process {
        id: pEventos
        running: true
        command: ["niri", "msg", "-j", "event-stream"]
        stdout: SplitParser { onRead: l => { if (l.indexOf('{"Cast') === 0) pCasts.pedir() } }
        onRunningChanged: if (!running) relanzarEventos.start()
    }
    Timer { id: relanzarEventos; interval: 2000; onTriggered: { pEventos.running = true; pCasts.pedir() } }

    // ===== Monitores (fondo-monitor.py): el fondo de cada uno y de cuál salen los colores =====
    // El principal no tiene fondo propio: el suyo es el de Escritorio (el mismo sitio). Los demás pueden tener
    // "Igual que el escritorio" o un fondo propio, que se recuerda por modelo al volver a conectarlos.
    readonly property string fm: Quickshell.env("HOME") + "/.local/bin/fondo-monitor.py"
    property var monitores: []              // [{conector, id, nombre, ancho, alto, vertical, principal, propio, colores}]
    property string monSel: ""              // el elegido en el modo Monitores (el mismo en las 3 pestañas)
    readonly property var selMon: root.monitores.find(m => m.conector === root.monSel) || null
    readonly property bool monSelVertical: root.selMon !== null && root.selMon.vertical
    readonly property var monColores: root.monitores.find(m => m.colores) || null
    Process {
        id: pMonitores
        property bool otra: false
        function pedir() { if (running) otra = true; else running = true }
        command: [root.fm, "lista"]
        environment: ({ LC_ALL: "C.UTF-8" })
        stdout: StdioCollector {
            onStreamFinished: {
                var l = []
                try { l = JSON.parse(text).monitores || [] } catch (e) { return }
                root.monitores = l
                // Sin elegir (al abrir, o desconectado): en Monitores el primer externo; si no, el principal
                // (el de Ajustes → Pantalla); si no hay, el primero
                var ext = l.filter(m => !m.principal)
                var sel = l.find(m => m.conector === root.monSel)
                if (!sel || (root.formato === "monitores" && sel.principal && ext.length > 0)) {
                    var o = (root.formato === "monitores" ? ext[0] : null) || l.find(m => m.principal) || l[0]
                    root.monSel = o ? o.conector : ""
                }
                pSalidas.pedir()
            }
        }
        onExited: if (otra) { otra = false; running = true }
    }
    FileView {
        path: Quickshell.env("HOME") + "/.config/quickshell/fondo/por-monitor.json"
        printErrors: false
        watchChanges: true
        onFileChanged: pMonitores.pedir()
        onLoaded: pMonitores.pedir()
        onLoadFailed: pMonitores.pedir()
    }
    // Posición, marca y modelo de cada salida (para el mapa y los nombres del chip del monitor)
    property var salidasNiri: ({})          // conector -> salida de `niri msg -j outputs`
    Process {
        id: pSalidas
        property bool otra: false
        function pedir() { if (running) otra = true; else running = true }
        command: ["niri", "msg", "-j", "outputs"]
        environment: ({ LC_ALL: "C.UTF-8" })
        stdout: StdioCollector { onStreamFinished: { try { root.salidasNiri = JSON.parse(text) || {} } catch (e) {} } }
        onExited: if (otra) { otra = false; running = true }
    }
    // Nombre claro: «Pantalla del portátil», «Monitor HDMI · LG 24MP60G», «Monitor virtual»
    function nombreClaro(m) {
        if (!m) return ""
        if (/^eDP/.test(m.conector)) return "Pantalla del portátil"
        if (/^Virtual/.test(m.conector)) return "Monitor virtual"
        var s = root.salidasNiri[m.conector] || {}
        var tipo = /^HDMI/.test(m.conector) ? "HDMI" : /^DP/.test(m.conector) ? "DisplayPort" : /^DVI/.test(m.conector) ? "DVI"
                 : /^VGA/.test(m.conector) ? "VGA" : m.conector
        var marca = s.make && s.make !== "Unknown" ? s.make.split(" ")[0] : ""
        var modelo = s.model && s.model !== "Unknown" ? s.model : ""
        var extra = [marca, modelo].filter(t => t !== "").join(" ")
        return "Monitor " + tipo + (extra !== "" ? " · " + extra : "")
    }
    // ===== Chip del monitor (barra de arriba): a qué monitor va lo que se ve =====
    // Escritorio = el principal; Monitores = el externo elegido; Celular = ninguno (el chip se oculta)
    readonly property var monBarra: root.formato === "celular" ? null
                                  : root.formato === "monitores" ? root.selMon : (root.monitores.find(m => m.principal) || null)
    // El principal → Escritorio; cualquier otro → Monitores (con ese monitor elegido)
    function elegirMonitor(m) {
        if (!m) return
        if (m.principal) { root.cambiarFormato("escritorio"); return }
        root.monSel = m.conector
        root.cambiarFormato("monitores")
    }
    // Atajos: 1 · 2 … (o Alt+1 · Alt+2 … fuera del menú), uno por monitor (Celular no tiene: se elige en los chips)
    function elegirNumero(i) {
        if (i >= 0 && i < root.monitores.length) root.elegirMonitor(root.monitores[i])
        else return false
        root.desplegable = ""
        return true
    }
    function mismoFondoEnTodos() {
        var l = root.monitores.filter(m => !m.principal && m.propio)
        if (l.length === 0) { root.avisar("Todos los monitores ya muestran el fondo del escritorio"); return }
        l.forEach(m => Quickshell.execDetached([root.fm, "poner", m.conector, "-"]))
        root.avisar("Todos los monitores muestran ahora el fondo del escritorio")
    }
    function abrirAjustesPantalla() {
        root.desplegable = ""
        Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/ajustes-abrir.sh", "pantalla"])
        root.cerrar()
    }

    // Monitores conectados, girados o con otra resolución (también desde fuera: Ajustes, niri msg, IPC):
    // se vuelven a leer para que la forma de las tarjetas y la búsqueda sigan al monitor
    readonly property string firmaPantallas: Quickshell.screens.map(p => p.name + " " + p.width + "x" + p.height).join(",")
    onFirmaPantallasChanged: pMonitores.pedir()
    // El fondo que muestra un monitor: el suyo o el del escritorio
    function rutaDeMonitor(m) { return m && m.propio ? m.propio.ruta : root.actual }
    // ¿Lo muestra algún monitor? (no se deja borrar)
    function enUso(r) { return r !== "" && (r === root.actual || root.monitores.some(m => m.propio && m.propio.ruta === r)) }
    // ¿Tiene la forma del monitor? Hasta un 25 % de diferencia de proporción (16:9 sirve en 16:10, no en 4:3)
    function encaja(r, m) {
        if (!m) return false
        var d = root.medidas[r]
        if (!d || !d[0] || !d[1]) return root.esVertical(r) === m.vertical
        return Math.abs(Math.log((d[0] / d[1]) / (m.ancho / m.alto))) < Math.log(1.25)
    }
    // Escritorio: horizontales · Monitores: los del monitor elegido · Celular: solo se guardan, nunca se aplican
    readonly property var formatos: [{ n: "Escritorio", k: "escritorio" }, { n: "Monitores", k: "monitores" }, { n: "Celular", k: "celular" }]
    readonly property string formato: wallhaven.formato
    function puedeAplicar(ancho, alto) {
        if (root.formato === "celular") return false
        if (root.formato === "monitores") return root.selMon !== null
        return !(alto > ancho)
    }
    // El fondo "actual" de lo que se está viendo: el del monitor elegido en Monitores
    readonly property string actualAqui: root.formato === "monitores" ? root.rutaDeMonitor(root.selMon) : root.actual
    readonly property string soloCelular: "Los de Celular son para tu teléfono: para un monitor usa Monitores"

    function aplicarEnMonitor(m, ruta) {
        root.aplicando = true
        root.comandoMonitor = [root.fm, "poner", m.conector, ruta]
        root.cerrar()
        lanzarMonitor.restart()
    }
    property var comandoMonitor: []
    Timer {
        id: lanzarMonitor
        interval: 230
        onTriggered: Quickshell.execDetached(root.comandoMonitor)
    }
    function igualQueEscritorio(m) {
        if (!m || m.principal || !m.propio) return
        Quickshell.execDetached([root.fm, "poner", m.conector, "-"])
        root.avisar("«" + m.nombre + "» vuelve a mostrar el fondo del escritorio")
    }
    function elegirColores(m) {
        if (!m || m.colores) return
        if (!m.principal && !m.propio) { root.avisar("Ponle antes un fondo propio: con «Igual que el escritorio» los colores ya son esos"); return }
        Quickshell.execDetached([root.fm, "colores", m.principal ? "-" : m.conector])
        root.avisar("Los colores del escritorio salen ahora del fondo de «" + m.nombre + "»")
    }

    function aplicarCentro() {
        if (root.formato === "celular") { root.avisar(root.soloCelular); return }
        var p = carrusel.mapToItem(escena, carrusel.width / 2, carrusel.height / 2)
        aplicar(root.elegido, p.x, p.y)
    }

    // x, y: dónde se hizo clic (la transición del fondo nace ahí)
    function aplicar(ruta, x, y) {
        if (root.aplicando || ruta === "") return
        if (root.formato === "celular") { root.avisar(root.soloCelular); return }
        if (root.formato === "monitores") {
            if (!root.selMon) return
            if (!root.selMon.principal) { root.aplicarEnMonitor(root.selMon, ruta); return }
        } else if (root.esVertical(ruta)) { root.avisar("Es un fondo vertical: para un monitor vertical usa Monitores"); return }
        root.aplicando = true
        root.comandoAplicar = [root.script, ruta, "-", String(Math.round(x)), String(Math.round(y))]
        // Primero se desvanece la galería, luego el fondo cambia con su transición
        root.cerrar()
        lanzarAplicar.restart()
    }

    Timer {
        id: lanzarAplicar
        interval: 230
        // Separado de la galería (nunca un Process hijo): matugen reescribe Colors.qml, la galería
        // se recarga y una recarga mata a sus procesos hijos, con wallpaper.sh a medias.
        onTriggered: Quickshell.execDetached(root.comandoAplicar)
    }

    Timer {
        id: esconder
        interval: 450
        onTriggered: {
            ventana.visible = false
            // Una descarga de Wallhaven a medias: se espera a que termine (si no, quedaría cortada)
            if (wallhaven.descargando !== "" || movimiento.descargando !== "") { restart(); return }
            Qt.quit()
        }
    }

    // Fondo aplicado actualmente
    FileView {
        path: Quickshell.env("HOME") + "/.cache/wallpaper-actual"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            root.actual = text().trim()
            root.revisarArranque()
        }
    }

    FolderListModel {
        id: carpetaModelo
        folder: "file://" + root.carpeta
        nameFilters: ["*.jpg", "*.jpeg", "*.png", "*.webp", "*.JPG", "*.JPEG", "*.PNG",
                      "*.mp4", "*.webm", "*.mkv", "*.mov", "*.gif", "*.MP4", "*.GIF"]
        showDirs: false
        sortField: FolderListModel.Name
        onStatusChanged: { root.armarLista(); root.leerCache() }
        onCountChanged: { root.armarLista(); root.leerCache(); root.revisarArranque() }
    }

    // ===== Fondos descargados de Wallhaven (subcarpeta wallhaven/): van al final de la lista =====
    readonly property string carpetaWh: root.carpeta + "/wallhaven"
    FolderListModel {
        id: whCarpetaModelo
        folder: "file://" + root.carpetaWh
        nameFilters: ["wallhaven-*.jpg", "wallhaven-*.png"]
        showDirs: false
        sortField: FolderListModel.Name
        onStatusChanged: root.armarLista()
        onCountChanged: root.armarLista()
    }
    // ===== Fondos en movimiento descargados de MotionBGS (subcarpeta motionbgs/) =====
    readonly property string carpetaMb: root.carpeta + "/motionbgs"
    FolderListModel {
        id: mbCarpetaModelo
        folder: "file://" + root.carpetaMb
        nameFilters: ["motionbgs-*.mp4"]
        showDirs: false
        sortField: FolderListModel.Name
        onStatusChanged: root.armarLista()
        onCountChanged: root.armarLista()
    }
    // Vuelve a mirar una carpeta (FolderListModel no ve nacer una que no existía). Pasa por una ruta que no
    // existe, nunca por "": vacía, lista la carpeta desde donde se lanzó la galería
    function recargarCarpeta(modelo, ruta) {
        modelo.folder = "file:///nonexistent/galeria"
        modelo.folder = "file://" + ruta
    }
    property var descargadosMb: ({})        // slug -> ruta
    property var extraMb: ({})
    property int versionMb: 0
    function refrescarMotion(id, ruta) {
        var e = Object.assign({}, root.extraMb)
        e[id] = ruta
        root.extraMb = e
        root.recargarCarpeta(mbCarpetaModelo, root.carpetaMb)
        root.armarLista()
    }
    // ===== Fondos para los otros monitores (Pictures/wallpapers/monitores): grupo Monitores =====
    // Puede no existir (la crean la descarga o «Mover a…»): tras crearla se reasigna la carpeta
    readonly property string carpetaMon: root.carpeta + "/monitores"
    FolderListModel {
        id: monCarpetaModelo
        folder: "file://" + root.carpetaMon
        nameFilters: carpetaModelo.nameFilters
        showDirs: false
        sortField: FolderListModel.Name
        onStatusChanged: root.armarLista()
        onCountChanged: root.armarLista()
    }
    property var descargadosMonWh: ({})     // id de Wallhaven -> ruta en monitores/
    property var descargadosMonMb: ({})     // slug de MotionBGS -> ruta en monitores/
    property var extraMon: ({})             // recién llegados a monitores/ que la carpeta aún no ve (ruta -> true)
    property int versionMon: 0
    function refrescarMonitores(ruta) {
        if (ruta) { var e = Object.assign({}, root.extraMon); e[ruta] = true; root.extraMon = e }
        root.recargarCarpeta(monCarpetaModelo, root.carpetaMon)
        root.armarLista()
    }
    // ===== Fondos de celular (Pictures/wallpapers/celular): solo en el modo Celular =====
    readonly property string carpetaCel: root.carpeta + "/celular"
    FolderListModel {
        id: celCarpetaModelo
        folder: "file://" + root.carpetaCel
        nameFilters: carpetaModelo.nameFilters
        showDirs: false
        sortField: FolderListModel.Name
        onStatusChanged: root.armarLista()
        onCountChanged: root.armarLista()
    }
    function refrescarCelular() {
        root.recargarCarpeta(celCarpetaModelo, root.carpetaCel)
        root.armarLista()
    }

    // ===== Grupos: cada fondo pertenece al de su carpeta (nunca a su forma) =====
    // Escritorio = la carpeta principal + wallhaven/ + motionbgs/ · Monitores = monitores/ · Celular = celular/
    function grupoDe(r) {
        if (r.indexOf(root.carpetaMon + "/") === 0) return "monitores"
        if (r.indexOf(root.carpetaCel + "/") === 0) return "celular"
        return "escritorio"
    }
    readonly property var nombreGrupo: ({ escritorio: "Escritorio", monitores: "Monitores", celular: "Celular" })

    // ===== Medidas: escritorio (horizontal o cuadrado) / celular (vertical) =====
    property var medidas: ({})              // ruta -> [ancho, alto] (galeria-medidas.py, con caché)
    property bool medidasListas: false
    function esVertical(r) {
        var m = root.medidas[r]
        return m ? m[1] > m[0] : r.indexOf("/wallpapers/celular/") >= 0
    }
    function deEsteFormato(r) {
        if (root.grupoDe(r) !== root.formato) return false
        // Monitores: además, Horizontales o Verticales según cómo esté ahora el elegido (si se gira, cambia sola)
        if (root.formato === "monitores") return root.selMon !== null && !root.selMon.principal && root.esVertical(r) === root.selMon.vertical
        return true
    }
    readonly property var lista: root.fondos.filter(r => root.deEsteFormato(r) && root.pasaFiltro(r))
    Timer {
        id: pedirMedidas
        interval: 80
        onTriggered: {
            if (pMedidas.running) { restart(); return }
            if (root.fondos.length === 0) { root.medidasListas = true; root.revisarArranque(); return }
            pMedidas.command = [Quickshell.env("HOME") + "/.local/bin/galeria-medidas.py"].concat(root.fondos)
            pMedidas.running = true
        }
    }
    Process {
        id: pMedidas
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.medidas = JSON.parse(text) } catch (e) {}
                root.medidasListas = true
                root.revisarArranque()
            }
        }
    }
    // Al cambiar de formato: al fondo actual si está en esta lista, si no al primero, sin animar el salto
    readonly property string claveLista: root.formato + "|" + (root.formato === "monitores" && root.selMon ? root.selMon.conector + " " + root.selMon.ancho + "x" + root.selMon.alto : "")
                                         + "|" + root.filtroNombre
    onClaveListaChanged: {
        root.animar = false
        // La lista nueva se calcula aquí: el enlace de "lista" aún no se actualizó en este momento
        var l = root.fondos.filter(r => root.deEsteFormato(r) && root.pasaFiltro(r))
        var i = l.indexOf(root.actualAqui)
        root.objetivo = i >= 0 ? i : 0
        root.animar = true
    }

    // ===== Borrar (a la papelera, con confirmación) =====
    property string porBorrar: ""           // primer clic: espera el segundo 3 s
    property string aviso: ""
    function avisar(t) { root.aviso = t; quitarAviso.restart() }
    Timer { id: quitarAviso; interval: 4000; onTriggered: root.aviso = "" }
    Timer { id: esperaBorrar; interval: 3000; onTriggered: root.porBorrar = "" }
    function borrar(ruta) {
        if (ruta === "" || pBorrar.running) return
        if (root.enUso(ruta)) { root.avisar("Es tu fondo actual: aplica otro antes de borrarlo"); return }
        if (root.porBorrar !== ruta) {
            root.porBorrar = ruta
            esperaBorrar.restart()
            return
        }
        root.porBorrar = ""
        esperaBorrar.stop()
        pBorrar.ruta = ruta
        pBorrar.command = ["gio", "trash", "--", ruta]
        pBorrar.running = true
    }
    onElegidoChanged: { root.porBorrar = ""; root.menuMover = false }
    Process {
        id: pBorrar
        property string ruta: ""
        environment: ({ LC_ALL: "C.UTF-8" })
        onExited: code => {
            if (code !== 0) { root.avisar("No se pudo mandar a la papelera"); return }
            // Que no vuelva a aparecer por la lista de recién descargados
            var e = Object.assign({}, root.extraWh)
            for (var k in e) if (e[k] === pBorrar.ruta) delete e[k]
            root.extraWh = e
            root.olvidarExtra(pBorrar.ruta)
            root.avisar("Enviado a la papelera")
            root.armarLista()
        }
    }
    // Una ruta que ya no está (a la papelera o movida): fuera de las listas de recién descargados
    function olvidarExtra(ruta) {
        var e = Object.assign({}, root.extraWh)
        for (var k in e) if (e[k] === ruta) delete e[k]
        root.extraWh = e
        var em = Object.assign({}, root.extraMb)
        for (var k2 in em) if (em[k2] === ruta) delete em[k2]
        root.extraMb = em
        if (root.extraMon[ruta]) { var en = Object.assign({}, root.extraMon); delete en[ruta]; root.extraMon = en }
    }

    // ===== Mover a otro grupo (botón ⋯ junto a Borrar): galeria-mover.py cambia el archivo de carpeta =====
    property bool menuMover: false
    function moverAGrupo(ruta, grupo) {
        root.menuMover = false
        if (ruta === "" || pMover.running) return
        if (root.grupoDe(ruta) === grupo) return
        if (root.enUso(ruta)) { root.avisar("Es un fondo que está puesto: aplica otro antes de moverlo"); return }
        pMover.ruta = ruta
        pMover.grupo = grupo
        pMover.command = [Quickshell.env("HOME") + "/.local/bin/galeria-mover.py", ruta, grupo]
        pMover.running = true
    }
    Process {
        id: pMover
        property string ruta: ""
        property string grupo: ""
        environment: ({ LC_ALL: "C.UTF-8" })
        stdout: StdioCollector {
            onStreamFinished: {
                var d = null
                try { d = JSON.parse(text) } catch (e) {}
                if (!d || !d.ok) { root.avisar(d && d.motivo ? d.motivo : "No se pudo mover"); return }
                root.olvidarExtra(pMover.ruta)
                // La carpeta de destino puede haber nacido ahora: se vuelve a mirar
                if (pMover.grupo === "monitores") root.refrescarMonitores(d.ruta)
                else if (pMover.grupo === "celular") root.refrescarCelular()
                else {
                    root.recargarCarpeta(whCarpetaModelo, root.carpetaWh)
                    root.recargarCarpeta(mbCarpetaModelo, root.carpetaMb)
                    root.armarLista()
                }
                root.avisar("Movido a " + root.nombreGrupo[pMover.grupo])
            }
        }
    }

    property var fondos: []                 // rutas de todos los fondos, en orden
    property var descargados: ({})          // id de Wallhaven -> ruta
    property int versionWh: 0
    function armarLista() {
        var l = [], d = {}
        for (var i = 0; i < carpetaModelo.count; i++) l.push(carpetaModelo.get(i, "filePath"))
        for (var j = 0; j < whCarpetaModelo.count; j++) {
            var r = whCarpetaModelo.get(j, "filePath")
            var m = /wallhaven-([a-z0-9]+)\.(jpg|png)$/.exec(r)
            if (m) d[m[1]] = r
            l.push(r)
        }
        // Una que se acaba de descargar puede llegar antes de que la carpeta avise
        for (var k in root.extraWh) if (!d[k]) { d[k] = root.extraWh[k]; l.push(root.extraWh[k]) }
        var dm = {}
        for (var b = 0; b < mbCarpetaModelo.count; b++) {
            var rm = mbCarpetaModelo.get(b, "filePath")
            var mm = /motionbgs-([a-z0-9-]+)\.mp4$/.exec(rm)
            if (mm) dm[mm[1]] = rm
            l.push(rm)
        }
        for (var km in root.extraMb) if (!dm[km]) { dm[km] = root.extraMb[km]; l.push(root.extraMb[km]) }
        root.descargadosMb = dm
        root.versionMb++
        for (var q = 0; q < celCarpetaModelo.count; q++) l.push(celCarpetaModelo.get(q, "filePath"))
        // Monitores: también se anotan los de Wallhaven y MotionBGS (para «✓ En Mis fondos» en esas pestañas)
        var mw = {}, mb = {}, vistosMon = {}
        var deMon = []
        for (var t = 0; t < monCarpetaModelo.count; t++) deMon.push(monCarpetaModelo.get(t, "filePath"))
        for (var rx in root.extraMon) deMon.push(rx)
        for (var u = 0; u < deMon.length; u++) {
            var rr = deMon[u]
            if (vistosMon[rr]) continue
            vistosMon[rr] = true
            var a1 = /\/wallhaven-([a-z0-9]+)\.(jpg|png)$/.exec(rr)
            if (a1) mw[a1[1]] = rr
            var a2 = /\/motionbgs-([a-z0-9-]+)\.mp4$/.exec(rr)
            if (a2) mb[a2[1]] = rr
            l.push(rr)
        }
        root.descargadosMonWh = mw
        root.descargadosMonMb = mb
        root.versionMon++
        // Solo fondos dentro de la carpeta de fondos (nunca el cwd de la galería)
        var base = root.carpeta + "/"
        l = l.filter(function (r) { return r.indexOf(base) === 0 })
        if (JSON.stringify(l) !== JSON.stringify(root.fondos)) { root.fondos = l; pedirMedidas.restart() }
        root.descargados = d
        root.versionWh++
        root.revisarArranque()
    }
    property var extraWh: ({})
    // Tras una descarga: la carpeta puede no existir al arrancar (FolderListModel no la vería nacer)
    function refrescarWallhaven(id, ruta) {
        var e = Object.assign({}, root.extraWh)
        e[id] = ruta
        root.extraWh = e
        root.recargarCarpeta(whCarpetaModelo, root.carpetaWh)
        root.armarLista()
    }

    // ===== Fotogramas de vídeos/GIF (miniatura, vista previa y paleta) =====
    // Los ya guardados se leen de la caché sin lanzar procesos: fondo-fotograma.sh los guarda como
    // <md5 de la ruta>.jpg y vale si no es más viejo que el vídeo (la misma regla que el script).
    // Solo los que faltan o están viejos pasan por el script.
    readonly property string dirFotogramas: Quickshell.env("HOME") + "/.cache/galeria/fotogramas"
    property bool cacheLeida: false
    FolderListModel {
        id: cacheModelo
        folder: "file://" + root.dirFotogramas
        nameFilters: ["*.jpg"]
        showDirs: false
        sortField: FolderListModel.Unsorted
        onStatusChanged: root.leerCache()
        onCountChanged: root.leerCache()
    }
    // Vídeos/GIF de todas las carpetas de la lista (la principal, motionbgs/, celular/ y monitores/), con su fecha
    function animados() {
        var out = [], vistos = {}
        for (var m of [carpetaModelo, mbCarpetaModelo, celCarpetaModelo, monCarpetaModelo]) {
            for (var i = 0; i < m.count; i++) {
                var r = m.get(i, "filePath")
                if (!root.esAnimado(r) || vistos[r]) continue
                vistos[r] = true
                out.push({ r: r, t: m.get(i, "fileModified").getTime() })
            }
        }
        // Recién descargados que la carpeta aún no ve (sin fecha: los resuelve el script)
        for (var k in root.extraMb) {
            var x = root.extraMb[k]
            if (!vistos[x]) { vistos[x] = true; out.push({ r: x, t: Infinity }) }
        }
        for (var xm in root.extraMon) {
            if (root.esAnimado(xm) && !vistos[xm]) { vistos[xm] = true; out.push({ r: xm, t: Infinity }) }
        }
        return out
    }
    onFondosChanged: if (root.cacheLeida) root.leerCache()
    function leerCache() {
        if (carpetaModelo.status !== FolderListModel.Ready) return
        // Sin carpeta de caché (primera vez) no hay nada que leer: el script la crea
        if (cacheModelo.status === FolderListModel.Ready) {
            var hay = {}
            for (var j = 0; j < cacheModelo.count; j++) {
                if (cacheModelo.get(j, "fileSize") > 0)
                    hay[cacheModelo.get(j, "fileName")] = cacheModelo.get(j, "fileModified").getTime()
            }
            var copia = Object.assign({}, root.fotogramas), cambio = false
            var lista = root.animados()
            for (var i = 0; i < lista.length; i++) {
                var r = lista[i].r
                if (copia[r]) continue
                var nombre = Qt.md5(r) + ".jpg"
                if (hay[nombre] !== undefined && hay[nombre] >= lista[i].t) {
                    copia[r] = root.dirFotogramas + "/" + nombre
                    cambio = true
                }
            }
            if (cambio) root.fotogramas = copia
        } else if (cacheModelo.status === FolderListModel.Loading) return
        root.cacheLeida = true
        root.revisarArranque()
        buscarFotogramas.restart()
    }

    // Los que faltan, con el script. Las rutas van como argumentos (nunca dentro del texto del comando)
    Timer {
        id: buscarFotogramas
        interval: 300
        onTriggered: {
            if (pFotogramas.running) { restart(); return }
            var faltan = root.animados().map(a => a.r).filter(r => !root.fotogramas[r])
            if (faltan.length === 0) return
            pFotogramas.command = ["sh", "-c",
                'for f in "$@"; do printf "%s\\t%s\\n" "$f" "$("$HOME/.local/bin/fondo-fotograma.sh" "$f" 2>/dev/null)"; done',
                "sh"].concat(faltan)
            pFotogramas.running = true
        }
    }
    Process {
        id: pFotogramas
        stdout: SplitParser {
            onRead: linea => {
                var partes = linea.split("\t")
                if (partes.length < 2 || partes[1] === "") return
                var copia = Object.assign({}, root.fotogramas)
                copia[partes[0]] = partes[1]
                root.fotogramas = copia
            }
        }
    }
    onFotogramasChanged: { calcularPaleta.restart(); fondoAtras.mostrar(root.vista) }

    // ===== Transición del fondo (la usa el módulo "fondo") =====
    FileView {
        id: archivoAjustesFondo
        path: Quickshell.env("HOME") + "/.config/quickshell/fondo/ajustes.json"
        watchChanges: true
        onFileChanged: reload()
        onAdapterUpdated: writeAdapter()
        JsonAdapter {
            id: ajustesFondo
            property string transicion: "circulo"
            property int duracion: 800
            property bool pausarTapado: true
            // Los usa el módulo "fondo" (aquí solo para no borrarlos al guardar)
            property bool pausarConBateria: false
            property bool optimizarVideo: true
            property int fpsVideo: 30
        }
    }

    // ===== Paleta de matugen sin aplicar nada (--dry-run) =====
    Process {
        id: pMatugen
        property string ruta: ""
        // Con el esquema, modo y contraste de Ajustes → Apariencia (los mismos que usará wallpaper.sh)
        command: [Quickshell.env("HOME") + "/.local/bin/colores-matugen.sh", root.imagenDe(ruta), "--dry-run", "--json", "hex"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var k = JSON.parse(text).colors
                    var copia = Object.assign({}, root.paletas)
                    copia[pMatugen.ruta] = {
                        surface: k.surface.default.color,
                        surfaceText: k.on_surface.default.color,
                        primary: k.primary.default.color,
                        primaryText: k.on_primary.default.color,
                        secondary: k.secondary.default.color,
                        tertiary: k.tertiary.default.color
                    }
                    root.paletas = copia
                } catch (e) {}
            }
        }
        onRunningChanged: if (!running) calcularPaleta.restart()
    }

    // Espera a que la selección se asiente; la primera paleta (al abrir) no espera
    Timer {
        id: calcularPaleta
        interval: Object.keys(root.paletas).length === 0 ? 0 : 200
        onTriggered: {
            if (!root.abierto || root.vista === "" || root.paletas[root.vista] || pMatugen.running) return
            if (root.imagenDe(root.vista) === "") return      // fotograma aún no listo
            pMatugen.ruta = root.vista
            pMatugen.running = true
        }
    }

    onVistaChanged: calcularPaleta.restart()

    // ===================================================================
    PanelWindow {
        screen: Principal.porNombre(root.salida) || Principal.pantalla
        id: ventana
        visible: false
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "galeria"
        WlrLayershell.keyboardFocus: root.abierto ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        Item {
            id: escena
            anchors.fill: parent
            opacity: root.abierto ? 1 : 0
            Behavior on opacity {
                NumberAnimation { duration: root.aplicando ? 220 : 300; easing.type: Easing.OutCubic }
            }

            // ---------- Detrás: imagen fija difuminada del fondo elegido (con fundido) ----------
            // Va en una capa propia a media resolución: solo se vuelve a pintar durante el fundido,
            // no en cada fotograma del vídeo de la tarjeta del centro.
            Item {
                id: fondoAtras
                anchors.fill: parent
                layer.enabled: true
                layer.textureSize: Qt.size(Math.ceil(width / 2), Math.ceil(height / 2))
                layer.smooth: true
                property bool usarA: true
                property string cargando: ""

                function mostrar(ruta) {
                    var url = root.urlDe(ruta)
                    if (url === "") return
                    var visible = fondoAtras.usarA ? imgA : imgB
                    if (visible.source.toString() === url) return
                    var oculta = fondoAtras.usarA ? imgB : imgA
                    fondoAtras.cargando = url
                    oculta.source = url
                    if (oculta.status === Image.Ready) fondoAtras.usarA = !fondoAtras.usarA
                }

                Connections {
                    target: root
                    function onVistaChanged() { fondoAtras.mostrar(root.vista) }
                }

                Rectangle { anchors.fill: parent; color: c.surface }

                Image {
                    id: imgA
                    visible: false
                    asynchronous: true
                    mipmap: true
                    sourceSize.width: 640
                    onStatusChanged: if (status === Image.Ready && source.toString() === fondoAtras.cargando && !fondoAtras.usarA) fondoAtras.usarA = true
                }
                Image {
                    id: imgB
                    visible: false
                    asynchronous: true
                    mipmap: true
                    sourceSize.width: 640
                    onStatusChanged: if (status === Image.Ready && source.toString() === fondoAtras.cargando && fondoAtras.usarA) fondoAtras.usarA = false
                }

                Forma {
                    anchors.fill: parent
                    fuente: imgA
                    caja: Qt.size(width + 8, height + 8)
                    relacion: imgA.implicitHeight > 0 ? imgA.implicitWidth / imgA.implicitHeight : 16 / 9
                    desenfoque: root.desenfoqueFondo
                    opacity: fondoAtras.usarA ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: 450; easing.type: Easing.InOutQuad } }
                }
                Forma {
                    anchors.fill: parent
                    fuente: imgB
                    caja: Qt.size(width + 8, height + 8)
                    relacion: imgB.implicitHeight > 0 ? imgB.implicitWidth / imgB.implicitHeight : 16 / 9
                    desenfoque: root.desenfoqueFondo
                    opacity: fondoAtras.usarA ? 0 : 1
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: 450; easing.type: Easing.InOutQuad } }
                }

                // Tinte: hace legible el texto sea cual sea la imagen
                Rectangle { anchors.fill: parent; color: root.conAlfa(c.surface, root.tinteFondo) }
            }

            // Clic en un hueco: cerrar. Rueda en cualquier parte: mover
            MouseArea {
                anchors.fill: parent
                // En Wallhaven hay mucho más que tocar: un clic en un hueco solo suelta el buscador
                onClicked: root.enFondos ? root.cerrar() : root.soltarTeclado()
            }
            property real acumulado: 0
            WheelHandler {
                enabled: root.enFondos
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: ev => {
                    var v = Math.abs(ev.angleDelta.x) > Math.abs(ev.angleDelta.y) ? ev.angleDelta.x : ev.angleDelta.y
                    escena.acumulado += v
                    while (escena.acumulado <= -120) { root.mover(1); escena.acumulado += 120 }
                    while (escena.acumulado >= 120) { root.mover(-1); escena.acumulado -= 120 }
                }
            }

            // ---------- Vídeo o GIF elegido: un solo decodificador, al tamaño de la tarjeta ----------
            // Solo se pinta dentro de "fuenteVideo" (hideSource) y lo muestra la tarjeta del centro.
            PreviaAnimada {
                id: previaAnim
                width: Math.max(1, Math.round(root.anchoCentro))
                height: Math.max(1, Math.round(root.altoCentro))
                ruta: root.abierto && root.esAnimado(root.vista) ? root.vista : ""
                // Escritorio: la pantalla (la misma copia que usa el módulo fondo). Monitores: la de ese monitor
                // (también la comparte con fondo). Celular: 720×1280, de pie.
                anchoV: root.formato === "monitores" && root.selMon ? Math.round(root.selMon.ancho / 2) * 2
                      : root.celular ? 720 : ventana.width > 0 ? Math.round(ventana.width) : 1920
                altoV: root.formato === "monitores" && root.selMon ? Math.round(root.selMon.alto / 2) * 2
                     : root.celular ? 1280 : ventana.height > 0 ? Math.round(ventana.height) : 1080
            }
            ShaderEffectSource {
                id: fuenteVideo
                visible: false
                sourceItem: previaAnim
                hideSource: true
                live: previaAnim.reproduciendo !== ""
                textureSize: Qt.size(previaAnim.width, previaAnim.height)
            }

            // ---------- Todo lo de encima (se esconde al aplicar) ----------
            Item {
                id: interfaz
                anchors.fill: parent
                opacity: root.aplicando ? 0 : 1
                Behavior on opacity {
                    NumberAnimation { duration: 200 }
                }

                // ----- Monitores: cuál, si tiene fondo propio y de cuál salen los colores -----
                Row {
                    id: filaMonitores
                    opacity: carrusel.opacity
                    visible: carrusel.visible && root.formato === "monitores" && root.selMon !== null && !root.selMon.principal
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: encabezado.top
                    anchors.bottomMargin: 10
                    spacing: 12
                    readonly property var m: root.selMon
                    readonly property bool externo: m !== null && !m.principal
                    // (El monitor se elige en el chip de la barra de arriba)
                    // El principal: su fondo es el de Escritorio (el mismo sitio)
                    Text {
                        visible: filaMonitores.m !== null && filaMonitores.m.principal
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Es el principal: su fondo es el de Escritorio"
                        color: c.surfaceText
                        opacity: 0.75
                        font.pixelSize: 12
                    }
                    Repeater {
                        model: filaMonitores.externo ? [{ n: "Igual que el escritorio", propio: false }, { n: "Fondo propio", propio: true }] : []
                        delegate: Loader {
                            required property var modelData
                            anchors.verticalCenter: parent.verticalCenter
                            sourceComponent: chipAjuste
                            onLoaded: {
                                item.texto = modelData.n
                                item.activo = Qt.binding(() => !!(filaMonitores.m && filaMonitores.m.propio) === modelData.propio)
                                item.elegir.connect(() => {
                                    if (!modelData.propio) root.igualQueEscritorio(filaMonitores.m)
                                    else root.avisar(filaMonitores.m.propio ? "Elige otro abajo y haz clic para cambiarlo" : "Elige un fondo abajo y haz clic en él para ponérselo")
                                })
                            }
                        }
                    }
                    Rectangle { width: 1; height: 22; anchors.verticalCenter: parent.verticalCenter; color: root.conAlfa(c.surfaceText, 0.25) }
                    // De qué monitor salen los colores del escritorio (por defecto, del principal)
                    Loader {
                        anchors.verticalCenter: parent.verticalCenter
                        sourceComponent: chipAjuste
                        onLoaded: {
                            item.texto = Qt.binding(() => filaMonitores.m && filaMonitores.m.colores ? "✓ Los colores salen de aquí" : "Sacar los colores de aquí")
                            item.activo = Qt.binding(() => !!(filaMonitores.m && filaMonitores.m.colores))
                            item.elegir.connect(() => root.elegirColores(filaMonitores.m))
                        }
                    }
                }

                // ----- Encabezado: contador sobre la tarjeta del centro -----
                Row {
                    id: encabezado
                    opacity: carrusel.opacity
                    visible: carrusel.visible
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: carrusel.top
                    anchors.bottomMargin: 16 * root.u - root.margenSombra
                    spacing: 12
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "FONDOS"
                        color: c.primary
                        font.pixelSize: 13
                        font.bold: true
                        font.letterSpacing: 6
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: contador.width + 16
                        height: 22
                        radius: 11
                        color: root.conAlfa(c.primary, 0.2)
                        border.color: c.primary
                        Text {
                            id: contador
                            anchors.centerIn: parent
                            text: root.n > 0 ? (root.indice + 1) + " / " + root.n : "0"
                            color: c.primary
                            font.pixelSize: 11
                            font.bold: true
                        }
                    }
                    // Escritorio / Celular (el mismo interruptor que en Wallhaven)
                    Repeater {
                        model: root.formatos
                        delegate: Loader {
                            required property var modelData
                            anchors.verticalCenter: parent.verticalCenter
                            sourceComponent: chipAjuste
                            onLoaded: {
                                item.texto = modelData.n
                                item.activo = Qt.binding(() => root.formato === modelData.k)
                                item.elegir.connect(() => root.cambiarFormato(modelData.k))
                            }
                        }
                    }
                }

                // Sin fondos en este grupo
                Column {
                    visible: root.enFondos && root.n === 0 && root.medidasListas
                    anchors.centerIn: carrusel
                    width: Math.min(parent.width - 80, 620)
                    spacing: 16
                    readonly property bool sinExterno: root.formato === "monitores" && !root.monitores.some(m => !m.principal)
                    readonly property bool monVacio: root.formato === "monitores" && root.filtroNombre.trim() === "" && !sinExterno && root.selMon !== null
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: root.filtroNombre.trim() !== "" ? "Ninguno de tus fondos se llama «" + root.filtroNombre.trim() + "»."
                            : parent.sinExterno ? "Conecta otro monitor para usar Monitores: el principal usa los fondos de Escritorio."
                            : root.formato === "monitores" ? (root.selMon ? "No tienes fondos para este monitor" : "No hay monitores encendidos.")
                            : root.formato === "celular" ? "Aún no tienes fondos de celular. Búscalos en Wallhaven o En movimiento con Destino: Celular, o pasa uno con ⋯ → Mover a Celular."
                                           : "No hay fondos de escritorio en Imágenes → wallpapers."
                        color: c.surfaceText
                        font.pixelSize: 16
                        font.bold: parent.monVacio
                    }
                    Text {
                        visible: parent.monVacio
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: root.selMon ? "«" + root.nombreClaro(root.selMon) + "» (" + root.selMon.ancho + "×" + root.selMon.alto + ", "
                                            + (root.selMon.vertical ? "vertical" : "horizontal") + ") aún no tiene fondos en Monitores. "
                                            + "Puedes buscarlos con su forma o pasar uno de Escritorio con ⋯ → Mover a Monitores." : ""
                        color: c.surfaceText
                        opacity: 0.75
                        font.pixelSize: 13
                    }
                    Loader {
                        visible: parent.monVacio
                        anchors.horizontalCenter: parent.horizontalCenter
                        sourceComponent: chipAjuste
                        onLoaded: {
                            item.texto = "Buscar en Wallhaven con su forma"
                            item.activo = true
                            item.elegir.connect(() => root.buscarParaMonitor())
                        }
                    }
                }

                // ----- Carrusel infinito -----
                // Hay "ranuras" fijas (como mucho una por fondo). Cada ranura j muestra la tarjeta
                // lógica L ≡ j (mód ranuras) que cae en la ventana visible alrededor de pos; al salir
                // por un borde (ya transparente) reaparece por el otro con su siguiente tarjeta. Así
                // nunca se rebobina y nunca hay dos tarjetas iguales a la vez.
                Item {
                    id: carrusel
                    anchors.left: parent.left
                    anchors.right: parent.right
                    y: parent.height * 0.42 - height / 2
                    height: root.altoCentro + 2 * root.margenSombra
                    opacity: root.enFondos ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

                    property real pos: root.objetivo
                    Behavior on pos {
                        enabled: root.animar
                        NumberAnimation { duration: root.duracionMovimiento; easing.type: Easing.OutCubic }
                    }

                    // Entrada: sube un poco mientras la galería aparece
                    transform: Translate {
                        y: root.abierto ? 0 : 36
                        Behavior on y {
                            NumberAnimation { duration: 350; easing.type: Easing.OutCubic }
                        }
                    }

                    Repeater {
                        id: repetidor
                        model: root.ranuras
                        delegate: Item {
                            id: tarjeta
                            required property int index

                            readonly property int nr: root.ranuras
                            readonly property real m: root.margenVentana
                            // Tarjeta lógica de esta ranura y su distancia al centro (en tarjetas)
                            readonly property int logica: index + nr * Math.ceil((carrusel.pos - m - index) / nr)
                            readonly property real d: logica - carrusel.pos
                            readonly property real ad: Math.abs(d)
                            readonly property real a: Math.min(ad, 4)
                            readonly property real t: Math.min(ad, 1)          // 0 = centro, 1 = lateral
                            readonly property string filePath: root.rutaEn(root.mod(logica, root.n))
                            readonly property bool centro: logica === root.objetivo
                            readonly property bool sobre: zonaT.containsMouse
                            readonly property bool esActual: filePath !== "" && filePath === root.actualAqui
                            // Distancia al borde de la ventana: se desvanece en el último medio paso
                            readonly property real borde: Math.min(d + m, (nr - m) - d)

                            // Forma: sale de las tablas según la distancia
                            readonly property real ancho: root.tabla(root.tablaAncho, a) * root.u
                            readonly property real alto: root.tabla(root.tablaAlto, a) * root.u
                            readonly property real sesgo: root.tabla(root.tablaSesgo, a)
                            readonly property real radio: root.tabla(root.tablaRadio, a) * root.u
                            readonly property real cx: (d < 0 ? -1 : 1) * root.tabla(root.tablaX, a) * root.u
                            // Al pasar el cursor por una lateral: más nítida y más visible
                            property real realce: sobre && !centro ? 1 : 0
                            Behavior on realce { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                            readonly property real desenfoque: Math.max(0, root.tabla(root.tablaDesenfoque, a) - realce * 0.8)
                            readonly property real grosorBorde: 3 * root.u * (1 - t) + 1.5 * root.u * t
                            readonly property real alfaBorde: Math.max(0, 1 - 2 * t) + 0.16 * t + realce * 0.5
                            readonly property color colorBorde: t < 0.5 || realce > 0 ? c.primary : c.surfaceText

                            width: ancho + sesgo * alto + 2 * root.margenSombra
                            height: alto + 2 * root.margenSombra
                            x: carrusel.width / 2 + cx - width / 2
                            y: (carrusel.height - height) / 2
                            z: 100 - ad * 5
                            opacity: Math.max(0, Math.min(1, borde / 0.5))
                                     * Math.min(1, root.tabla(root.tablaOpacidad, a) + realce * 0.1)
                                     * cargada
                            visible: opacity > 0.01 && filePath !== ""

                            // Aparece con fundido la primera vez que carga su imagen
                            property real cargada: foto.status === Image.Ready ? 1 : 0
                            Behavior on cargada { NumberAnimation { duration: 180 } }

                            Image {
                                id: foto
                                visible: false
                                asynchronous: true
                                mipmap: true
                                sourceSize.width: 960
                                source: root.urlDe(tarjeta.filePath)
                            }

                            Forma {
                                anchors.fill: parent
                                fuente: foto
                                caja: Qt.size(tarjeta.ancho, tarjeta.alto)
                                sesgo: tarjeta.sesgo
                                radio: tarjeta.radio
                                desenfoque: tarjeta.desenfoque
                                relacion: foto.implicitHeight > 0 ? foto.implicitWidth / foto.implicitHeight : 16 / 9
                                grosorBorde: tarjeta.grosorBorde
                                alfaBorde: tarjeta.alfaBorde
                                colorBorde: tarjeta.colorBorde
                                alfaSombra: 0.4
                                alcanceSombra: root.margenSombra
                                colorSombra: Qt.rgba(c.primary.r * (1 - tarjeta.t), c.primary.g * (1 - tarjeta.t), c.primary.b * (1 - tarjeta.t), 1)
                            }

                            // Vídeo/GIF: solo en la tarjeta del centro (la imagen fija queda debajo)
                            Forma {
                                id: capaVideo
                                anchors.fill: parent
                                readonly property bool activa: tarjeta.centro && previaAnim.listo && previaAnim.reproduciendo === tarjeta.filePath
                                fuente: fuenteVideo
                                caja: Qt.size(tarjeta.ancho, tarjeta.alto)
                                sesgo: tarjeta.sesgo
                                radio: tarjeta.radio
                                relacion: previaAnim.width / Math.max(1, previaAnim.height)
                                grosorBorde: tarjeta.grosorBorde
                                alfaBorde: tarjeta.alfaBorde
                                colorBorde: tarjeta.colorBorde
                                opacity: activa ? 1 : 0
                                visible: opacity > 0
                                Behavior on opacity { NumberAnimation { duration: 220 } }
                            }

                            // Insignias: solo en la del centro
                            Item {
                                anchors.centerIn: parent
                                width: tarjeta.ancho
                                height: tarjeta.alto
                                opacity: Math.max(0, 1 - 3 * tarjeta.t)
                                visible: opacity > 0

                                Rectangle {
                                    visible: tarjeta.esActual
                                    anchors.top: parent.top
                                    anchors.right: parent.right
                                    anchors.margins: 14
                                    width: textoActual.width + 22
                                    height: 26
                                    radius: 13
                                    color: c.primary
                                    Text {
                                        id: textoActual
                                        anchors.centerIn: parent
                                        text: "✓ Actual"
                                        color: c.primaryText
                                        font.pixelSize: 11
                                        font.bold: true
                                    }
                                }

                                Rectangle {
                                    visible: root.esAnimado(tarjeta.filePath)
                                    anchors.top: parent.top
                                    anchors.left: parent.left
                                    anchors.margins: 14
                                    width: textoTipo.width + 22
                                    height: 26
                                    radius: 13
                                    color: root.conAlfa(c.surface, 0.85)
                                    border.color: c.primary
                                    Text {
                                        id: textoTipo
                                        anchors.centerIn: parent
                                        text: /\.gif$/i.test(tarjeta.filePath) ? "▶ GIF" : "▶ Vídeo"
                                        color: c.primary
                                        font.pixelSize: 11
                                        font.bold: true
                                    }
                                }

                                // "Clic para aplicar" al pasar el cursor
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: textoAplicar.width + 26
                                    height: 30
                                    radius: 15
                                    color: root.conAlfa(c.surface, 0.85)
                                    border.color: c.primary
                                    opacity: tarjeta.sobre && tarjeta.centro && !tarjeta.esActual ? 1 : 0
                                    Behavior on opacity {
                                        NumberAnimation { duration: 160 }
                                    }
                                    Text {
                                        id: textoAplicar
                                        anchors.centerIn: parent
                                        text: root.formato === "celular" ? "Fondo de celular"
                                            : root.formato === "monitores" && root.selMon && !root.selMon.principal ? "Clic para ponerlo en «" + root.selMon.nombre + "»"
                                            : "Clic para aplicar"
                                        color: c.primary
                                        font.pixelSize: 12
                                        font.bold: true
                                    }
                                }
                            }

                            // En una lateral, el fondo actual se marca con un ✓ pequeño
                            Rectangle {
                                visible: tarjeta.esActual
                                opacity: Math.max(0, 3 * tarjeta.t - 2)
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: root.margenSombra + 10
                                width: 22
                                height: 22
                                radius: 11
                                color: c.primary
                                Text {
                                    anchors.centerIn: parent
                                    text: "✓"
                                    color: c.primaryText
                                    font.pixelSize: 12
                                    font.bold: true
                                }
                            }

                            // Solo responde dentro del paralelogramo (las esquinas son de las vecinas)
                            MouseArea {
                                id: zonaT
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                containmentMask: QtObject {
                                    function contains(point: point): bool {
                                        var py = point.y - zonaT.height / 2
                                        var px = point.x - zonaT.width / 2 + tarjeta.sesgo * py
                                        return Math.abs(px) <= tarjeta.ancho / 2 && Math.abs(py) <= tarjeta.alto / 2
                                    }
                                }
                                onClicked: mouse => {
                                    if (!tarjeta.centro) {
                                        root.objetivo = tarjeta.logica        // primero se elige
                                        return
                                    }
                                    if (root.formato === "celular") { root.avisar(root.soloCelular); return }
                                    var p = zonaT.mapToItem(escena, mouse.x, mouse.y)
                                    root.aplicar(tarjeta.filePath, p.x, p.y)
                                }
                            }
                        }
                    }
                }

                // ----- Debajo: nombre, paleta y maqueta de la barra -----
                Column {
                    id: detalle
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: carrusel.bottom
                    anchors.topMargin: 2
                    spacing: 16
                    opacity: carrusel.opacity
                    visible: carrusel.visible

                    // Nombre del fondo (cambia con un fundido)
                    Text {
                        id: titulo
                        anchors.horizontalCenter: parent.horizontalCenter
                        property string texto: root.bonito(root.vista.split("/").pop().replace(/\.[^.]+$/, ""))
                        width: Math.min(implicitWidth, interfaz.width - 200)
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        text: texto
                        color: c.surfaceText
                        font.pixelSize: 34
                        font.bold: true
                        onTextoChanged: saltoTitulo.restart()
                        NumberAnimation { id: saltoTitulo; target: titulo; property: "opacity"; from: 0.2; to: 1; duration: 300 }
                    }

                    // Borrar (a la papelera): primer clic pregunta, segundo borra
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 12
                        visible: root.n > 0
                        Rectangle {
                            id: botonBorrar
                            readonly property bool confirmando: root.porBorrar !== "" && root.porBorrar === root.elegido
                            width: textoBorrar.width + 28
                            height: 30
                            radius: 15
                            color: confirmando ? c.primary : root.conAlfa(c.surface, zonaBorrar.containsMouse ? 0.95 : 0.7)
                            border.color: root.conAlfa(c.primary, confirmando ? 1 : 0.5)
                            Behavior on color { ColorAnimation { duration: 150 } }
                            Text {
                                id: textoBorrar
                                anchors.centerIn: parent
                                text: botonBorrar.confirmando ? "¿Seguro? Clic otra vez para borrar" : "Borrar"
                                color: botonBorrar.confirmando ? c.primaryText : c.surfaceText
                                font.pixelSize: 12
                                font.bold: true
                            }
                            MouseArea {
                                id: zonaBorrar
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.borrar(root.elegido)
                            }
                        }
                        // ⋯ → «Mover a Escritorio / Monitores / Celular» (crece hacia arriba desde el botón)
                        Rectangle {
                            id: botonMas
                            width: 40
                            height: 30
                            radius: 15
                            color: root.menuMover ? c.primary : root.conAlfa(c.surface, zonaMas.containsMouse ? 0.95 : 0.7)
                            border.color: root.conAlfa(c.primary, root.menuMover ? 1 : 0.5)
                            Behavior on color { ColorAnimation { duration: 150 } }
                            Text {
                                anchors.centerIn: parent
                                text: "⋯"
                                color: root.menuMover ? c.primaryText : c.surfaceText
                                font.pixelSize: 18
                                font.bold: true
                            }
                            MouseArea {
                                id: zonaMas
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.menuMover = !root.menuMover
                            }
                            Rectangle {
                                id: menuMoverCaja
                                readonly property string grupoActual: root.elegido !== "" ? root.grupoDe(root.elegido) : ""
                                anchors.bottom: parent.top
                                anchors.bottomMargin: 8
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: colMover.width + 16
                                height: colMover.height + 16
                                radius: 18
                                color: root.conAlfa(c.surface, 0.97)
                                border.color: root.conAlfa(c.primary, 0.6)
                                transformOrigin: Item.Bottom
                                scale: root.menuMover ? 1 : 0.85
                                opacity: root.menuMover ? 1 : 0
                                visible: opacity > 0
                                Behavior on scale { NumberAnimation { duration: root.dur(160); easing.type: Easing.OutCubic } }
                                Behavior on opacity { NumberAnimation { duration: root.dur(140) } }
                                Column {
                                    id: colMover
                                    x: 8
                                    y: 8
                                    spacing: 2
                                    Repeater {
                                        model: root.formatos
                                        delegate: Rectangle {
                                            id: filaMover
                                            required property var modelData
                                            readonly property bool aqui: modelData.k === menuMoverCaja.grupoActual
                                            width: Math.max(200, textoMover.implicitWidth + 28)
                                            height: 34
                                            radius: 12
                                            color: !aqui && zonaMover.containsMouse ? root.conAlfa(c.primary, 0.2) : "transparent"
                                            opacity: aqui ? 0.45 : 1
                                            Text {
                                                id: textoMover
                                                anchors.verticalCenter: parent.verticalCenter
                                                x: 14
                                                text: filaMover.aqui ? "Ya está en " + filaMover.modelData.n : "Mover a " + filaMover.modelData.n
                                                color: c.surfaceText
                                                font.pixelSize: 12
                                                font.bold: !filaMover.aqui
                                            }
                                            MouseArea {
                                                id: zonaMover
                                                anchors.fill: parent
                                                enabled: !filaMover.aqui
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.moverAGrupo(root.elegido, filaMover.modelData.k)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: root.aviso !== ""
                            width: Math.min(implicitWidth, 520)
                            elide: Text.ElideRight
                            text: root.aviso
                            color: c.primary
                            font.pixelSize: 12
                            font.bold: true
                        }
                    }

                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 44

                        // Paleta que generaría matugen
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 14

                            Repeater {
                                model: [
                                    { n: "Primario", k: "primary" },
                                    { n: "Secundario", k: "secondary" },
                                    { n: "Terciario", k: "tertiary" },
                                    { n: "Superficie", k: "surface" },
                                    { n: "Texto", k: "surfaceText" }
                                ]
                                delegate: Column {
                                    required property var modelData
                                    spacing: 4
                                    opacity: root.pal ? 1 : 0.35
                                    Behavior on opacity { NumberAnimation { duration: 250 } }
                                    Rectangle {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: 32
                                        height: 32
                                        radius: 16
                                        color: c[modelData.k]
                                        border.color: root.conAlfa(c.surfaceText, 0.5)
                                        border.width: 1.5
                                    }
                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: modelData.n
                                        color: c.surfaceText
                                        opacity: 0.75
                                        font.pixelSize: 10
                                    }
                                }
                            }
                        }

                        // Maqueta de la barra con los colores nuevos (no en celular)
                        Column {
                            visible: !root.celular
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: root.pal ? "Así se verá tu barra" : "Calculando colores…"
                                color: c.surfaceText
                                opacity: 0.75
                                font.pixelSize: 11
                            }

                            Rectangle {
                                width: 340
                                height: 46
                                radius: 23
                                color: root.conAlfa(c.surface, 0.85)
                                border.color: root.conAlfa(c.primary, 0.6)
                                border.width: 1.5

                                Row {
                                    anchors.centerIn: parent
                                    spacing: 10

                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 32
                                        height: 32
                                        radius: 16
                                        color: c.primary
                                        Grid {
                                            anchors.centerIn: parent
                                            columns: 2
                                            spacing: 2
                                            Repeater {
                                                model: 4
                                                Rectangle { width: 5; height: 5; radius: 1.5; color: c.primaryText }
                                            }
                                        }
                                    }

                                    Repeater {
                                        model: ["firefox", "Alacritty", "system-file-manager", "utilities-system-monitor", "multimedia-volume-control"]
                                        delegate: Item {
                                            required property string modelData
                                            required property int index
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 36
                                            height: 40
                                            Rectangle {
                                                visible: index === 1
                                                anchors.centerIn: parent
                                                width: 36
                                                height: 36
                                                radius: 11
                                                color: root.conAlfa(c.primary, 0.25)
                                                border.color: c.primary
                                            }
                                            Image {
                                                anchors.centerIn: parent
                                                width: 22
                                                height: 22
                                                sourceSize.width: 48
                                                sourceSize.height: 48
                                                source: Quickshell.iconPath(modelData, "application-x-executable")
                                            }
                                            Rectangle {
                                                visible: index < 2
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                anchors.bottom: parent.bottom
                                                width: index === 1 ? 14 : 4
                                                height: 3
                                                radius: 1.5
                                                color: index === 1 ? c.primary : c.surfaceText
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ----- Wallhaven -----
                Wallhaven {
                    id: wallhaven
                    anchors.fill: parent
                    z: verGrande ? 10 : 0            // el visor tapa también pestañas y ayudas
                    raiz: root
                    c: root.colores
                    activa: root.pestana === "wallhaven" || root.pestana === "adultos"
                    minimo: Math.round(ventana.width * root.escalaPantalla) + "x" + Math.round(ventana.height * root.escalaPantalla)
                    opacity: activa ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                }

                // ----- En movimiento (MotionBGS) -----
                Movimiento {
                    id: movimiento
                    anchors.fill: parent
                    z: verGrande ? 10 : 0
                    raiz: root
                    c: root.colores
                    activa: root.pestana === "movimiento"
                    opacity: activa ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                }

                // ----- Clic fuera de un desplegable: lo cierra (y no llega a lo de debajo) -----
                MouseArea {
                    anchors.fill: parent
                    z: 29
                    visible: root.desplegable !== ""
                    acceptedButtons: Qt.AllButtons
                    onClicked: root.desplegable = ""
                    onWheel: w => { w.accepted = true; root.desplegable = "" }
                }

                // ----- Barra de arriba: pestañas, buscador, Filtros, Personalizar y cerrar -----
                BarraArriba {
                    id: barraArriba
                    z: 30
                    raiz: root
                    c: root.colores
                    wh: wallhaven
                    mv: movimiento
                    x: 40
                    y: Math.max(18, 24 * root.u)
                    width: parent.width - 80
                    opacity: root.visorAbierto ? 0 : 1
                    visible: opacity > 0
                    Component.onCompleted: root.huecoBuscador = barraArriba.hueco
                }
                Binding { target: root; property: "bajoBarra"; value: barraArriba.y + barraArriba.height }

                // ----- Ayudas de teclado -----
                Row {
                    id: ayudas
                    // En un monitor estrecho no caben entre los chips: se ocultan (con opacity, para no perder su medida)
                    opacity: ventana.width / 2 - ayudas.width / 2 >= 52 + Math.max(filaTransicion.width, filaDuracion.width) ? 1 : 0
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 34
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 10

                    Repeater {
                        model: root.enFondos ? [
                            { t: "← →", d: "navegar" },
                            { t: "Rueda", d: "deslizar" },
                            { t: "Clic", d: "elegir / aplicar" },
                            { t: "Enter", d: "aplicar" },
                            { t: "Supr", d: "borrar" },
                            { t: "Tab", d: "Wallhaven" },
                            { t: "Esc", d: "cerrar" }
                        ] : [
                            { t: "Escribe", d: "buscar" },
                            { t: "Flechas", d: "elegir" },
                            { t: "Enter", d: "descargar y aplicar" },
                            { t: "Tab", d: root.nombresPestana[root.siguientePestana(false)] },
                            { t: "Esc", d: "cerrar" }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            width: filaAyuda.width + 20
                            height: 30
                            radius: 15
                            color: root.conAlfa(c.surface, 0.7)
                            border.color: root.conAlfa(c.primary, 0.5)
                            Row {
                                id: filaAyuda
                                anchors.centerIn: parent
                                spacing: 6
                                Text {
                                    text: modelData.t
                                    color: c.primary
                                    font.bold: true
                                    font.pixelSize: 12
                                }
                                Text {
                                    text: modelData.d
                                    color: c.surfaceText
                                    font.pixelSize: 12
                                }
                            }
                        }
                    }
                }
            }

            // ---------- Transición y duración del cambio de fondo ----------
            Component {
                id: chipAjuste
                Rectangle {
                    id: chip
                    property string texto: ""
                    property bool activo: false
                    signal elegir()
                    width: textoChip.width + 24
                    height: 30
                    radius: 15
                    color: activo ? c.primary : root.conAlfa(c.surface, zonaChip.containsMouse ? 0.9 : 0.7)
                    border.color: root.conAlfa(c.primary, activo ? 1 : 0.5)
                    Behavior on color {
                        ColorAnimation { duration: 150 }
                    }
                    Text {
                        id: textoChip
                        anchors.centerIn: parent
                        text: chip.texto
                        color: chip.activo ? c.primaryText : c.surfaceText
                        font.pixelSize: 12
                        font.bold: chip.activo
                    }
                    MouseArea {
                        id: zonaChip
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: chip.elegir()
                    }
                }
            }

            Row {
                id: filaTransicion
                anchors.left: parent.left
                anchors.leftMargin: 40
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 34
                spacing: 6
                opacity: root.abierto && !root.aplicando && !root.visorAbierto ? 0.95 : 0
                Behavior on opacity {
                    NumberAnimation { duration: 200 }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Transición"
                    color: c.surfaceText
                    opacity: 0.75
                    font.pixelSize: 12
                    rightPadding: 4
                }
                Repeater {
                    model: [
                        { n: "Círculo", k: "circulo" },
                        { n: "Ola", k: "ola" },
                        { n: "Barrido", k: "barrido" },
                        { n: "Fundido", k: "fundido" },
                        { n: "Aleatoria", k: "aleatoria" }
                    ]
                    delegate: Loader {
                        required property var modelData
                        sourceComponent: chipAjuste
                        onLoaded: {
                            item.texto = modelData.n
                            item.activo = Qt.binding(() => ajustesFondo.transicion === modelData.k)
                            item.elegir.connect(() => ajustesFondo.transicion = modelData.k)
                        }
                    }
                }
            }

            Row {
                id: filaDuracion
                anchors.right: parent.right
                anchors.rightMargin: 40
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 34
                spacing: 6
                opacity: root.abierto && !root.aplicando && !root.visorAbierto ? 0.95 : 0
                Behavior on opacity {
                    NumberAnimation { duration: 200 }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Duración"
                    color: c.surfaceText
                    opacity: 0.75
                    font.pixelSize: 12
                    rightPadding: 4
                }
                Repeater {
                    model: [
                        { n: "Rápida", ms: 500 },
                        { n: "Normal", ms: 800 },
                        { n: "Lenta", ms: 1400 }
                    ]
                    delegate: Loader {
                        required property var modelData
                        sourceComponent: chipAjuste
                        onLoaded: {
                            item.texto = modelData.n
                            item.activo = Qt.binding(() => ajustesFondo.duracion === modelData.ms)
                            item.elegir.connect(() => ajustesFondo.duracion = modelData.ms)
                        }
                    }
                }
            }

            // ---------- Teclado ----------
            Item {
                id: teclado
                focus: true
                Keys.onPressed: ev => {
                    // Visor de Wallhaven abierto: sus teclas primero (Esc lo cierra a él, no a la galería)
                    if ((root.pestana === "wallhaven" || root.pestana === "adultos") && wallhaven.verGrande) { wallhaven.teclaGrande(ev); return }
                    if (root.pestana === "movimiento" && movimiento.verGrande) { movimiento.teclaGrande(ev); return }
                    if (ev.key === Qt.Key_Escape && root.desplegable !== "") { root.desplegable = ""; ev.accepted = true; return }
                    if (ev.key === Qt.Key_Escape && root.menuMover) { root.menuMover = false; ev.accepted = true; return }
                    if (ev.key >= Qt.Key_1 && ev.key <= Qt.Key_9
                        && ((ev.modifiers & Qt.AltModifier) || (root.desplegable === "monitor" && !(ev.modifiers & (Qt.ControlModifier | Qt.MetaModifier))))) {
                        if (root.elegirNumero(ev.key - Qt.Key_1)) { ev.accepted = true; return }
                    }
                    if (ev.key === Qt.Key_Escape) { root.cerrar(); ev.accepted = true; return }
                    if (ev.key === Qt.Key_Tab || ev.key === Qt.Key_Backtab) {
                        root.cambiarPestana(root.siguientePestana(ev.key === Qt.Key_Backtab))
                        ev.accepted = true
                        return
                    }
                    if (root.pestana === "wallhaven" || root.pestana === "adultos") { wallhaven.tecla(ev); return }
                    if (root.pestana === "movimiento") { movimiento.tecla(ev); return }
                    if (ev.key === Qt.Key_Left) root.mover(-1)
                    else if (ev.key === Qt.Key_Right) root.mover(1)
                    else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) root.aplicarCentro()
                    else if (ev.key === Qt.Key_Delete) root.borrar(root.elegido)
                    // Escribir cualquier letra (o /) lleva al buscador de arriba: filtra por el nombre
                    else if (ev.text && ev.text.length === 1 && ev.text >= " " && !(ev.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)))
                        barraArriba.escribir(ev.text)
                    else return
                    ev.accepted = true
                }
            }
        }
    }
}
