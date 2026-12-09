//@ pragma IconTheme Papirus-Dark
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Effects

Scope {
    id: root

    // Sin el aviso "Config reloaded": matugen recarga este módulo en cada cambio de fondo.
    // Solo se oculta el de recarga correcta; el de error sigue saliendo.
    Connections {
        target: Quickshell
        function onReloadCompleted() { Quickshell.inhibitReloadPopup() }
    }

    // ===== Ajustes =====
    // Los cambia la app de Ajustes (Dock y escritorio) en ~/.config/quickshell/ajustes/ajustes.json, que se lee
    // en vivo. Ahí solo está lo que difiere de fábrica: los valores de fábrica son los segundos de cada opc()
    // (y "def" en ajustes/Catalogo.qml: cambiar ambos).
    property var conf: ({})
    function opc(clave, fabrica) { var v = root.conf[clave]; return v !== undefined && v !== null ? v : fabrica }
    FileView {
        path: Quickshell.env("HOME") + "/.config/quickshell/ajustes/ajustes.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { var d = JSON.parse(text()); root.conf = d && typeof d === "object" ? d : {} } catch (e) {} }
        onLoadFailed: root.conf = {}
    }
    readonly property int base: Math.max(16, Math.min(64, root.opc("dock.tamano", 26)))           // icono en reposo (px)
    readonly property int separacion: Math.max(0, Math.min(32, root.opc("dock.separacion", 8)))   // entre iconos (px)
    readonly property real aumento: Math.max(0, Math.min(2, root.opc("dock.aumento", 90) / 100))  // crece bajo el mouse (0,9 = +90 %)
    readonly property real alcance: Math.max(10, root.opc("dock.alcance", 45))                    // ancho de la "ola" (px)
    readonly property int esperaOcultar: Math.max(0, root.opc("dock.esperaOcultar", 400))         // ms tras salir del dock
    readonly property bool velo: root.opc("dock.velo", true)                                      // oscurecer la pantalla al mostrarlo
    readonly property string modoMini: root.opc("dock.miniaturas", "pasar")                       // pasar | clic | no
    readonly property int anchoMini: Math.max(140, Math.min(360, root.opc("dock.tamanoMini", 220))) // ancho de cada miniatura (px)
    readonly property bool autoOcultar: root.opc("dock.ocultar", true)                            // false = siempre a la vista
    readonly property bool sinAnim: root.opc("niri.ap.anim", "normal") === "no"                   // "Sin animaciones" de Apariencia
    readonly property int anchoSep: 13                                                            // separador: 1 px + aire

    property string terminal: "alacritty"

    // Apps fijadas (por nombre, como salen en el cajón); se guardan en fijadas.json
    property var fijadasIniciales: ["Firefox", "Alacritty", "Dolphin", "@sistema", "@audio"]

    FileView {
        id: archivoFijadas
        path: Quickshell.shellDir + "/fijadas.json"
        watchChanges: true
        onFileChanged: reload()
        onLoadFailed: err => { if (err === FileViewError.FileNotFound) writeAdapter() }
        onAdapterUpdated: writeAdapter()

        JsonAdapter {
            id: guardado
            property list<string> fijadas: root.fijadasIniciales
            onFijadasChanged: recalcular.restart()
        }
    }

    // Ventanas abiertas (niri msg -j windows)
    property var ventanas: []

    // Fijadas + apps abiertas sin fijar + botón que abre el cajón
    property var elementos: []
    property string firma: ""

    function entradaPorAppId(id) {
        if (!id) return null
        var l = id.toLowerCase()
        var apps = DesktopEntries.applications.values
        return apps.find(a => a.id.toLowerCase() === l)
            || apps.find(a => (a.startupClass || "").toLowerCase() === l)
            || apps.find(a => a.id.toLowerCase().endsWith("." + l))
            || apps.find(a => a.name.toLowerCase() === l)
            || (DesktopEntries.heuristicLookup ? DesktopEntries.heuristicLookup(id) : null)
            || null
    }

    // Orden: cajón · | · fijadas · | · abiertas sin fijar (el segundo separador solo si hay abiertas sin fijar)
    function reconstruir() {
        var apps = DesktopEntries.applications.values
        var fijadas = []
        var abiertas = []
        var porClave = {}
        guardado.fijadas.forEach(n => {
            // Accesos especiales a los paneles de la barra: "@sistema", "@audio", "@wifi"...
            if (n.startsWith("@")) {
                var esp = root.especiales[n]
                if (esp && !porClave[n]) {
                    var de = { clave: n, name: esp.nombre, icon: esp.icono, especial: n.slice(1), ventanas: [], enfocada: false, fijada: true }
                    porClave[n] = de
                    fijadas.push(de)
                }
                return
            }
            var e = apps.find(a => a.name === n)
            if (!e || porClave["e:" + e.id]) return
            var d = { clave: "e:" + e.id, name: e.name, icon: e.icon, entrada: e, ventanas: [], enfocada: false, fijada: true }
            porClave[d.clave] = d
            fijadas.push(d)
        })
        root.ventanas.slice().sort((a, b) => a.id - b.id).forEach(v => {
            var e = root.entradaPorAppId(v.app_id)
            var k = e ? "e:" + e.id : "a:" + (v.app_id || "?")
            var d = porClave[k]
            if (!d) {
                d = { clave: k, name: e ? e.name : (v.app_id || "?"), icon: e ? e.icon : (v.app_id || "").toLowerCase(),
                      entrada: e, ventanas: [], enfocada: false, fijada: false }
                porClave[k] = d
                abiertas.push(d)
            }
            d.ventanas.push(v.id)
            if (v.is_focused) d.enfocada = true
        })
        var lista = [{ clave: "cajon", name: "Aplicaciones", icon: "view-app-grid", cajon: true, ventanas: [], enfocada: false }]
        if (fijadas.length) lista.push({ clave: "sep:fijadas", separador: true, name: "", ventanas: [] })
        lista = lista.concat(fijadas)
        if (abiertas.length) lista.push({ clave: "sep:abiertas", separador: true, name: "", ventanas: [] })
        lista = lista.concat(abiertas)
        // Solo reemplaza la lista si cambió algo (evita recrear iconos a cada evento)
        var f = lista.map(d => d.clave + ":" + d.ventanas.join(",") + (d.enfocada ? "*" : "")).join("|")
        if (f !== root.firma) {
            root.firma = f
            root.elementos = lista
        }
    }

    Timer {
        id: recalcular
        interval: 30
        onTriggered: root.reconstruir()
    }

    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() { recalcular.restart() }
    }

    // ===== niri: escucha eventos y vuelve a pedir las ventanas =====
    Process {
        id: eventos
        command: ["niri", "msg", "-j", "event-stream"]
        running: true
        stdout: SplitParser {
            onRead: data => {
                refresco.restart()
                if (data.indexOf("WindowFocusChanged") >= 0) {
                    try {
                        var id = JSON.parse(data).WindowFocusChanged.id
                        if (id !== null && id !== undefined) root.pedirMiniatura(id)
                    } catch (e) {}
                }
            }
        }
        onExited: reinicioEventos.start()
    }

    Timer {
        id: reinicioEventos
        interval: 2000
        onTriggered: eventos.running = true
    }

    Timer {
        id: refresco
        interval: 40
        onTriggered: pVentanas.running = true
    }

    // Ventanas y espacios de trabajo (para "Espacio N" en las miniaturas): una línea JSON cada uno
    Process {
        id: pVentanas
        command: ["sh", "-c", "niri msg -j windows; echo; niri msg -j workspaces"]
        stdout: StdioCollector {
            onStreamFinished: {
                var l = text.split("\n").filter(x => x.trim() !== "")
                try { root.ventanas = JSON.parse(l[0]) } catch (e) {}
                try {
                    var m = {}
                    JSON.parse(l[1]).forEach(w => m[w.id] = { idx: w.idx, salida: w.output || "" })
                    root.espacios = m
                } catch (e) {}
                recalcular.restart()
                if (root.primeraCarga) {
                    // Miniatura de la ventana que ya tenía el foco al arrancar
                    root.primeraCarga = false
                    var f = root.ventanas.find(v => v.is_focused)
                    if (f) root.pedirMiniatura(f.id)
                }
            }
        }
    }
    property var espacios: ({})

    // ===== Miniaturas (dock-miniatura.py, con grim) =====
    // niri 26.04 no captura ventanas ocultas: se guarda la última imagen de cada ventana cuando tuvo el foco.
    // Se espera 900 ms (animaciones) y a que el dock y su velo no estén a la vista (saldrían en la captura).
    readonly property string carpetaMini: Quickshell.env("XDG_RUNTIME_DIR") + "/dock-miniaturas"
    property var versiones: ({})       // id de ventana → contador (cambia la URL para recargar la imagen)
    property int miniId: -1
    property int miniIntentos: 0
    function pedirMiniatura(id) {
        if (root.modoMini === "no") return
        root.miniId = id
        root.miniIntentos = 0
        miniEspera.restart()
    }
    function dockALaVista() {
        if (!root.autoOcultar) return false
        var l = pantallas.instances
        for (var i = 0; i < l.length; i++) if (l[i].mostrar) return true
        return false
    }
    Timer {
        id: miniEspera
        interval: 900
        onTriggered: {
            if (root.miniId < 0) return
            if ((root.dockALaVista() || pMini.running) && root.miniIntentos++ < 10) { miniEspera.restart(); return }
            if (pMini.running) return
            pMini.idEnCurso = root.miniId
            pMini.command = [Quickshell.env("HOME") + "/.local/bin/dock-miniatura.py", String(root.miniId)]
            pMini.running = true
        }
    }
    Process {
        id: pMini
        property int idEnCurso: -1
        onExited: code => {
            if (code !== 0) return
            var v = Object.assign({}, root.versiones)
            v[pMini.idEnCurso] = (v[pMini.idEnCurso] || 0) + 1
            root.versiones = v
        }
    }
    function rutaMini(id) {
        var n = root.versiones[id]
        return n ? "file://" + root.carpetaMini + "/" + id + ".jpg?v=" + n : ""
    }
    function ventanasDe(d) {
        if (!d) return []
        return d.ventanas.map(id => root.ventanas.find(v => v.id === id)).filter(v => v)
    }
    function textoEspacio(v) {
        var e = root.espacios[v.workspace_id]
        if (!e) return v.is_floating ? "Flotante" : ""
        return "Espacio " + e.idx + (Principal.pantallas.length > 1 && e.salida ? " · " + e.salida : "")
    }
    function enfocar(id) { Quickshell.execDetached(["niri", "msg", "action", "focus-window", "--id", String(id)]) }
    function cerrarVentana(id) { Quickshell.execDetached(["niri", "msg", "action", "close-window", "--id", String(id)]) }
    // Rueda sobre un icono: pasa entre sus ventanas (dir 1 = siguiente)
    function ciclar(d, dir) {
        if (!d || d.ventanas.length === 0) return
        var actual = root.ventanas.find(v => v.is_focused)
        var i = actual ? d.ventanas.indexOf(actual.id) : -1
        var n = d.ventanas.length
        root.enfocar(d.ventanas[i < 0 ? 0 : (i + dir + n) % n])
    }

    Component.onCompleted: refresco.start()
    property bool primeraCarga: true

    // Abre una app; las de terminal (btop, etc.) dentro de la terminal
    function lanzar(e) {
        if (!e) return
        // --class hace que la ventana se asocie al icono de la app (no al de la terminal)
        if (e.runInTerminal) Quickshell.execDetached([root.terminal, "--class", e.id, "-e"].concat(e.command))
        else e.execute()
    }

    // Clic: cajón, enfocar (o pasar a la siguiente ventana de la app) o abrir
    // Accesos especiales disponibles (abren una página del panel de la barra)
    readonly property var especiales: ({
        "@sistema": { nombre: "Sistema", icono: "utilities-system-monitor" },
        "@audio": { nombre: "Audio", icono: "multimedia-volume-control" },
        "@wifi": { nombre: "Wi-Fi", icono: "network-wireless" },
        "@bluetooth": { nombre: "Bluetooth", icono: "bluetooth" },
        "@energia": { nombre: "Energía", icono: "system-shutdown" }
    })

    // salida: monitor del dock que recibió el clic ("" = lo que decida la barra)
    function abrirPagina(p, salida) {
        Quickshell.execDetached(["qs", "-c", "hola", "ipc", "call", "hola"].concat(salida ? ["paginaEn", p, salida] : ["pagina", p]))
    }


    // El menú y la ola son de cada monitor (los lleva "mon"); la lista de apps es la misma en todos
    function opcionesMenu(d) {
        if (!d) return []
        var o = []
        if (d.entrada) o.push({ id: "nueva", texto: "Nueva ventana", icono: 0xF0415 })
        if (!d.cajon) {
            if (d.fijada) o.push({ id: "desfijar", texto: "Quitar del dock", icono: 0xF0931 })
            else if (d.entrada) o.push({ id: "fijar", texto: "Fijar en el dock", icono: 0xF0403 })
        }
        if (d.ventanas.length > 0) o.push({ id: "cerrar", texto: d.ventanas.length > 1 ? "Cerrar todas (" + d.ventanas.length + ")" : "Cerrar ventana", icono: 0xF0156, peligro: true })
        return o
    }

    function elegirOpcion(d, id, mon) {
        if (id === "nueva") { root.lanzar(d.entrada); mon.cerrarMenu() }
        else if (id === "cerrar") {
            // Varias ventanas: pide confirmación antes de cerrarlas todas
            if (d.ventanas.length > 1 && mon.confirmarCierre !== d.clave) { mon.confirmarCierre = d.clave; return }
            d.ventanas.forEach(id => Quickshell.execDetached(["niri", "msg", "action", "close-window", "--id", String(id)]))
            mon.cerrarMenu()
        }
        else if (id === "desfijar") {
            var quitar = d.especial ? d.clave : d.name
            guardado.fijadas = guardado.fijadas.filter(n => n !== quitar)
            mon.cerrarMenu()
        }
        else if (id === "fijar") {
            if (guardado.fijadas.indexOf(d.name) < 0) guardado.fijadas = guardado.fijadas.concat([d.name])
            mon.cerrarMenu()
        }
    }

    // salida: monitor del dock que recibió el clic ("" = el enfocado). El cajón se abre ahí
    function activar(d, salida) {
        if (d.cajon) {
            Quickshell.execDetached(["qs", "-c", "cajon", "ipc", "call", "cajon"].concat(salida ? ["toggleEn", salida] : ["toggle"]))
            return "cajón"
        }
        if (d.especial) { root.abrirPagina(d.especial, salida); return "panel " + d.especial }
        if (d.ventanas.length === 0) { root.lanzar(d.entrada); return "abrir " + d.name }
        if (d.ventanas.length === 1) { root.enfocar(d.ventanas[0]); return "enfocar ventana " + d.ventanas[0] }
        var actual = root.ventanas.find(v => v.is_focused)
        var i = actual ? d.ventanas.indexOf(actual.id) : -1
        var id = d.ventanas[(i + 1) % d.ventanas.length]
        Quickshell.execDetached(["niri", "msg", "action", "focus-window", "--id", String(id)])
        return "enfocar ventana " + id
    }

    function monitorDe(nombre) {
        var l = pantallas.instances
        for (var i = 0; i < l.length; i++) if (l[i].salida === nombre) return l[i]
        return null
    }
    function monitorPrincipal() {
        return root.monitorDe(Principal.pantalla ? Principal.pantalla.name : "") || pantallas.instances[0] || null
    }

    // ===== IPC: qs -c dock ipc call dock <función> =====
    IpcHandler {
        target: "dock"
        function mostrar(): void { Principal.pedirEnfocada(n => { var m = root.monitorDe(n) || root.monitorPrincipal(); if (m) m.mostrarUnRato() }) }
        // Para el OSD (2026-11-01): si el dock está a la vista, el OSD sube para no taparlo
        function estaVisible(): string {
            var l = pantallas.instances
            for (var i = 0; i < l.length; i++) if (l[i].mostrar) return "si"
            return "no"
        }
        // Para el OSD (2026-12-08): px que ocupa el dock desde el borde de abajo en ese monitor (0 = escondido).
        // Solo depende del tamaño de los iconos (fondo: 8 de margen + base + 14), no del ancho ni de las apps.
        function altoEn(salida: string): int {
            var m = root.monitorDe(salida)
            return m && m.mostrar ? 8 + root.base + 14 : 0
        }
        function estaVisibleEn(salida: string): string {
            var m = root.monitorDe(salida)
            return m && m.mostrar ? "si" : "no"
        }
        function info(): string {
            return JSON.stringify(root.elementos.map(d => ({ nombre: d.name, ventanas: d.ventanas.length, enfocada: d.enfocada })))
        }
        function monitores(): string {
            var r = []
            var l = pantallas.instances
            for (var i = 0; i < l.length; i++) r.push({ salida: l[i].salida, mostrar: l[i].mostrar, menu: l[i].menu ? l[i].menu.name : "" })
            return JSON.stringify(r)
        }
        function clic(nombre: string): string {
            var d = root.elementos.find(x => x.name === nombre)
            return d ? root.activar(d, "") : "no está en el dock"
        }
        // Prueba del menú: abre el de una app (centrado) en el monitor principal y devuelve sus opciones
        function menu(nombre: string): string {
            var d = root.elementos.find(x => x.name === nombre)
            var m = root.monitorPrincipal()
            if (!d || !m) return "no está en el dock"
            m.menuDePrueba(d)
            return root.opcionesMenu(d).map(o => o.texto).join(", ")
        }
        // Miniaturas fijas de una app (prueba) y estado de la caché
        function vista(nombre: string): string {
            var d = root.elementos.find(x => x.name === nombre)
            var m = root.monitorPrincipal()
            if (!d || !m) return "no está en el dock"
            m.vistaDePrueba(d)
            return JSON.stringify(root.ventanasDe(d).map(v => ({ id: v.id, titulo: v.title, espacio: root.textoEspacio(v), miniatura: root.rutaMini(v.id) })))
        }
        function cerrarVista(): void { var l = pantallas.instances; for (var i = 0; i < l.length; i++) l[i].cerrarVista() }
        function miniatura(id: int): void { root.pedirMiniatura(id) }
        function rueda(nombre: string, dir: int): string {
            var d = root.elementos.find(x => x.name === nombre)
            if (!d) return "no está en el dock"
            root.ciclar(d, dir)
            return "ok"
        }
        function orden(): string { return root.elementos.map(d => d.separador ? "|" : d.name).join(" ") }
        function opcion(nombre: string, id: string): string {
            var d = root.elementos.find(x => x.name === nombre)
            var m = root.monitorPrincipal()
            if (!d || !m) return "no está en el dock"
            root.elegirOpcion(d, id, m)
            return JSON.stringify(guardado.fijadas)
        }
    }

    // Ancho del dock en reposo y centro de cada elemento (los separadores son más estrechos que los iconos)
    readonly property var anchosReposo: root.elementos.map(d => d.separador ? root.anchoSep : root.base)
    readonly property real anchoReposo: root.anchosReposo.reduce((a, b) => a + b, 0) + Math.max(0, root.elementos.length - 1) * root.separacion
    readonly property var centros: {
        var x = 0, r = []
        root.anchosReposo.forEach(w => { r.push(x + w / 2); x += w + root.separacion })
        return r
    }
    function alfa(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

    Colors { id: tema }

    // ===== Un dock completo por monitor =====
    Variants {
        id: pantallas
        model: Principal.pantallas
        delegate: Scope {
            id: mon
            required property var modelData
            readonly property string salida: modelData.name
            property bool mostrar: false

            function mostrarUnRato() { mon.abrir(); pruebaOcultar.restart() }
            function centroDe(i) { return (area.width - root.anchoReposo) / 2 + (root.centros[i] || 0) }
            function menuDePrueba(d) {
                mon.mostrarUnRato()
                mon.menuX = mon.centroDe(root.elementos.indexOf(d))
                mon.cerrarVista()
                mon.menu = d
            }
            function vistaDePrueba(d) {
                mon.mostrarUnRato()
                pruebaOcultar.stop()
                mon.vistaX = mon.centroDe(root.elementos.indexOf(d))
                mon.cerrarMenu()
                mon.vista = d
                mon.vistaFija = true
            }

            // ===== Menú de clic derecho =====
            property var menu: null           // elemento del dock con el menú abierto
            property real menuX: 0            // centro del icono (coords. de "area")
            property string confirmarCierre: ""

            function abrirMenu(d, item) {
                var pt = item.mapToItem(area, item.width / 2, 0)
                mon.menuX = pt.x
                mon.confirmarCierre = ""
                mon.cerrarVista()
                mon.menu = d
            }

            function cerrarMenu() { mon.menu = null }

            // ===== Miniaturas de las ventanas de una app =====
            // Al pasar (300 ms) si el modo es "pasar"; con clic en una app de varias ventanas quedan fijas
            // hasta otro clic, Esc o salir del dock.
            property var vista: null          // elemento del dock cuyas ventanas se ven
            property bool vistaFija: false
            property real vistaX: 0
            property var sobre: null          // icono bajo el cursor
            property var pendiente: null
            property real pendienteX: 0
            function abrirVista(d, item) {
                var pt = item.mapToItem(area, item.width / 2, 0)
                mon.vistaX = pt.x
                mon.cerrarMenu()
                mon.vista = d
            }
            function cerrarVista() { mon.vista = null; mon.vistaFija = false; esperaVista.stop() }
            function entrarIcono(d, item) {
                mon.sobre = d
                if (mon.vistaFija || mon.menu) return
                var conVentanas = d.ventanas.length > 0 && !d.cajon && !d.especial
                if (root.modoMini !== "pasar" || !conVentanas) { esperaVista.stop(); if (mon.vista) cierreVista.restart(); return }
                cierreVista.stop()
                mon.pendiente = d
                var pt = item.mapToItem(area, item.width / 2, 0)
                mon.pendienteX = pt.x
                if (mon.vista) esperaVista.triggered()        // ya hay una abierta: cambia al instante
                else esperaVista.restart()
            }
            function salirIcono(d) {
                if (mon.sobre === d) mon.sobre = null
                esperaVista.stop()
                if (!mon.vistaFija) cierreVista.restart()
            }
            Timer {
                id: esperaVista
                interval: 300
                onTriggered: {
                    if (!mon.pendiente || mon.sobre !== mon.pendiente) return
                    mon.vistaX = mon.pendienteX
                    mon.vista = mon.pendiente
                }
            }
            Timer {
                id: cierreVista
                interval: 250
                onTriggered: if (!mon.vistaFija && !hoverVista.hovered && mon.sobre !== mon.vista) mon.vista = null
            }

            Timer {
                id: pruebaOcultar
                interval: 3000
                onTriggered: ocultar.restart()
            }

            // Posición X del mouse sobre el dock (-1000 = fuera)
            property real ratonX: (hh.hovered && hh.point.position.y > area.height - 80) ? hh.point.position.x : -1000

            // Tamaño de cada icono según su distancia al mouse (curva de campana)
            function zoomPara(i) {
                var d = mon.ratonX - mon.centroDe(i)
                return 1 + root.aumento * Math.exp(-(d * d) / (2 * root.alcance * root.alcance))
            }

            function abrir() {
                ocultar.stop()
                esconder.stop()
                ventana.visible = true
                mon.mostrar = true
            }

            // Espera un poco antes de esconder (nunca si "Ocultar automáticamente" está apagado)
            Timer {
                id: ocultar
                interval: root.esperaOcultar
                onTriggered: {
                    mon.cerrarMenu()
                    mon.cerrarVista()
                    if (!root.autoOcultar) return
                    mon.mostrar = false
                    esconder.restart()
                }
            }
            Component.onCompleted: if (!root.autoOcultar) mon.abrir()
            Connections {
                target: root
                function onAutoOcultarChanged() { if (!root.autoOcultar) mon.abrir(); else ocultar.restart() }
            }

            // Oculta la ventana cuando termina la animación de bajada
            Timer {
                id: esconder
                interval: root.sinAnim ? 0 : 350
                onTriggered: ventana.visible = false
            }

            // Oscurece el resto de la pantalla (no bloquea clics)
            PanelWindow {
                screen: mon.modelData
                anchors { top: true; bottom: true; left: true; right: true }
                exclusionMode: ExclusionMode.Ignore
                color: "transparent"
                mask: Region {}
                WlrLayershell.layer: WlrLayer.Top
                visible: root.velo && root.autoOcultar
                Rectangle {
                    anchors.fill: parent
                    color: "black"
                    opacity: mon.mostrar && root.velo && root.autoOcultar ? 0.35 : 0
                    Behavior on opacity { enabled: !root.sinAnim; NumberAnimation { duration: 300 } }
                }
            }

            // Sensor invisible en el borde inferior
            PanelWindow {
                screen: mon.modelData
                anchors {
                    bottom: true
                    left: true
                    right: true
                }
                implicitHeight: 4
                exclusionMode: ExclusionMode.Ignore
                exclusiveZone: 0
                color: "transparent"
                WlrLayershell.layer: WlrLayer.Overlay

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    onEntered: mon.abrir()
                    onExited: ocultar.restart()
                }
            }

            // El dock
            PanelWindow {
                screen: mon.modelData
                id: ventana
                visible: false
                anchors.bottom: true
                readonly property int nVista: mon.vista ? mon.vista.ventanas.length : 0
                implicitWidth: Math.min(mon.modelData.width, Math.max(root.anchoReposo + 400, ventana.nVista * (root.anchoMini + 8) + 60))
                // Más alto mientras el menú o las miniaturas están abiertos, para que quepan sobre el icono
                implicitHeight: mon.menu ? 300
                    : mon.vista ? Math.max(140, root.base * (1 + root.aumento) + 40) + Math.round(vistaCaja.altoTarjeta) + 40
                    : Math.max(140, root.base * (1 + root.aumento) + 40)
                // Siempre visible: reserva su franja para que las ventanas no queden debajo
                exclusiveZone: root.autoOcultar ? 0 : root.base + 20
                color: "transparent"
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: mon.vistaFija ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

                Item {
                    id: area
                    anchors.fill: parent
                    focus: true
                    Keys.onEscapePressed: { mon.cerrarVista(); mon.cerrarMenu() }

                    HoverHandler {
                        id: hh
                        onHoveredChanged: hovered ? mon.abrir() : ocultar.restart()
                    }

                    // Todo lo que sube y baja
                    Item {
                        anchors.fill: parent
                        opacity: mon.mostrar ? 1 : 0
                        Behavior on opacity {
                            enabled: !root.sinAnim
                            NumberAnimation { duration: 250 }
                        }
                        transform: Translate {
                            y: mon.mostrar ? 0 : 100
                            Behavior on y {
                                enabled: !root.sinAnim
                                NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
                            }
                        }

                        // Clic en una zona vacía del dock: cierra el menú y las miniaturas
                        MouseArea {
                            anchors.fill: parent
                            z: -1
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: { mon.cerrarMenu(); mon.cerrarVista() }
                        }

                        // ---------- Miniaturas de las ventanas (crecen desde el icono) ----------
                        Rectangle {
                            id: vistaCaja
                            z: 9
                            property var d: null
                            readonly property var lista: root.ventanasDe(vistaCaja.d)
                            // Si no caben, las tarjetas se encogen
                            readonly property real anchoTarjeta: Math.max(110, Math.min(root.anchoMini,
                                (area.width - 40) / Math.max(1, vistaCaja.lista.length) - 8))
                            readonly property real altoTarjeta: anchoTarjeta * 0.5625 + 52
                            property real escala: mon.vista ? 1 : 0
                            Behavior on escala {
                                enabled: !root.sinAnim
                                NumberAnimation { duration: mon.vista ? 160 : 110; easing.type: mon.vista ? Easing.OutCubic : Easing.InCubic }
                            }
                            Connections {
                                target: mon
                                function onVistaChanged() { if (mon.vista) vistaCaja.d = mon.vista }
                            }
                            visible: escala > 0.01 && vistaCaja.lista.length > 0
                            scale: 0.92 + 0.08 * escala
                            opacity: escala
                            transformOrigin: Item.Bottom
                            width: filaVista.width + 16
                            height: filaVista.height + 16
                            x: Math.max(8, Math.min(parent.width - width - 8, mon.vistaX - width / 2))
                            y: fondo.y - height - 22
                            radius: 16
                            color: root.alfa(tema.surface, 0.98)
                            border.color: root.alfa(tema.primary, 0.5)
                            border.width: 1

                            HoverHandler {
                                id: hoverVista
                                onHoveredChanged: hovered ? cierreVista.stop() : (!mon.vistaFija ? cierreVista.restart() : null)
                            }

                            Row {
                                id: filaVista
                                x: 8
                                y: 8
                                spacing: 8
                                Repeater {
                                    model: vistaCaja.lista
                                    delegate: Rectangle {
                                        id: tarjeta
                                        required property var modelData
                                        width: vistaCaja.anchoTarjeta
                                        height: vistaCaja.altoTarjeta
                                        radius: 12
                                        color: root.alfa(tema.primary, maTarjeta.containsMouse || maX.containsMouse ? 0.16
                                            : tarjeta.modelData.is_focused ? 0.1 : 0.04)
                                        border.width: tarjeta.modelData.is_focused ? 1 : 0
                                        border.color: root.alfa(tema.primary, 0.5)

                                        Item {
                                            id: marco
                                            x: 6
                                            y: 6
                                            width: parent.width - 12
                                            height: width * 0.5625
                                            Image {
                                                id: imgMini
                                                anchors.fill: parent
                                                fillMode: Image.PreserveAspectFit
                                                asynchronous: true
                                                cache: false
                                                source: root.rutaMini(tarjeta.modelData.id)
                                                visible: status === Image.Ready
                                            }
                                            // Sin miniatura todavía (la ventana no tuvo el foco desde que arrancó el dock)
                                            Image {
                                                anchors.centerIn: parent
                                                visible: imgMini.status !== Image.Ready
                                                width: 40
                                                height: 40
                                                sourceSize.width: 80
                                                sourceSize.height: 80
                                                source: vistaCaja.d ? Quickshell.iconPath(vistaCaja.d.icon, "application-x-executable") : ""
                                                opacity: 0.8
                                            }
                                        }
                                        Text {
                                            id: tituloT
                                            anchors.top: marco.bottom
                                            anchors.topMargin: 6
                                            x: 8
                                            width: parent.width - 16
                                            elide: Text.ElideRight
                                            text: tarjeta.modelData.title || vistaCaja.d && vistaCaja.d.name || ""
                                            font.family: "JetBrainsMono Nerd Font"
                                            font.pixelSize: 11
                                            font.bold: tarjeta.modelData.is_focused
                                            color: tema.surfaceText
                                        }
                                        Text {
                                            anchors.top: tituloT.bottom
                                            anchors.topMargin: 1
                                            x: 8
                                            width: parent.width - 16
                                            elide: Text.ElideRight
                                            text: root.textoEspacio(tarjeta.modelData)
                                            font.family: "JetBrainsMono Nerd Font"
                                            font.pixelSize: 9
                                            color: root.alfa(tema.surfaceText, 0.6)
                                        }
                                        // Clic: ir a la ventana · Clic central: cerrarla
                                        MouseArea {
                                            id: maTarjeta
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: m => {
                                                if (m.button === Qt.MiddleButton) root.cerrarVentana(tarjeta.modelData.id)
                                                else { root.enfocar(tarjeta.modelData.id); mon.cerrarVista() }
                                            }
                                        }
                                        // × cerrar (aparece al pasar)
                                        Rectangle {
                                            anchors.top: parent.top
                                            anchors.right: parent.right
                                            anchors.margins: 9
                                            width: 22
                                            height: 22
                                            radius: 11
                                            visible: maTarjeta.containsMouse || maX.containsMouse
                                            color: maX.containsMouse ? "#e05555" : root.alfa(tema.surface, 0.85)
                                            Text {
                                                anchors.centerIn: parent
                                                text: String.fromCodePoint(0xF0156)
                                                font.family: "JetBrainsMono Nerd Font"
                                                font.pixelSize: 12
                                                color: maX.containsMouse ? "white" : tema.surfaceText
                                            }
                                            MouseArea {
                                                id: maX
                                                anchors.fill: parent
                                                anchors.margins: -3
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.cerrarVentana(tarjeta.modelData.id)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ---------- Menú de clic derecho (crece desde el icono) ----------
                        Rectangle {
                            id: menuCaja
                            z: 10
                            property var d: null
                            property var ops: root.opcionesMenu(menuCaja.d)
                            property real escala: mon.menu ? 1 : 0
                            Behavior on escala {
                                enabled: !root.sinAnim
                                NumberAnimation { duration: mon.menu ? 180 : 120; easing.type: mon.menu ? Easing.OutCubic : Easing.InCubic }
                            }
                            Connections {
                                target: mon
                                function onMenuChanged() { if (mon.menu) menuCaja.d = mon.menu }
                            }

                            visible: escala > 0.01
                            scale: escala
                            opacity: Math.min(1, escala)
                            transformOrigin: Item.Bottom
                            width: 210
                            height: colMenu.implicitHeight + 16
                            x: Math.max(8, Math.min(parent.width - width - 8, mon.menuX - width / 2))
                            y: fondo.y - height - 26
                            radius: 16
                            color: Qt.rgba(tema.surface.r, tema.surface.g, tema.surface.b, 0.96)
                            border.color: Qt.rgba(tema.primary.r, tema.primary.g, tema.primary.b, 0.6)
                            border.width: 1.5

                            Column {
                                id: colMenu
                                x: 8
                                y: 8
                                width: parent.width - 16
                                spacing: 2

                                Text {
                                    width: parent.width
                                    leftPadding: 8
                                    bottomPadding: 4
                                    elide: Text.ElideRight
                                    text: menuCaja.d ? menuCaja.d.name : ""
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 11
                                    font.bold: true
                                    color: Qt.rgba(tema.primary.r, tema.primary.g, tema.primary.b, 0.85)
                                }

                                Repeater {
                                    model: menuCaja.ops
                                    delegate: Rectangle {
                                        id: op
                                        required property var modelData
                                        property bool confirmando: op.modelData.id === "cerrar" && menuCaja.d && mon.confirmarCierre === menuCaja.d.clave
                                        width: colMenu.width
                                        height: 34
                                        radius: 10
                                        color: op.confirmando ? Qt.rgba(1, 0.33, 0.33, 0.25)
                                            : Qt.rgba(tema.primary.r, tema.primary.g, tema.primary.b, maOp.containsMouse ? 0.18 : 0)
                                        Behavior on color {
                                            ColorAnimation { duration: 120 }
                                        }
                                        Row {
                                            x: 10
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 10
                                            Text {
                                                text: String.fromCodePoint(op.modelData.icono)
                                                font.family: "JetBrainsMono Nerd Font"
                                                font.pixelSize: 14
                                                color: op.modelData.peligro ? "#ff8a80" : tema.primary
                                            }
                                            Text {
                                                text: op.confirmando ? "¿Seguro? Toca otra vez" : op.modelData.texto
                                                font.family: "JetBrainsMono Nerd Font"
                                                font.pixelSize: 12
                                                color: tema.surfaceText
                                            }
                                        }
                                        MouseArea {
                                            id: maOp
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.elegirOpcion(menuCaja.d, op.modelData.id, mon)
                                        }
                                    }
                                }
                            }
                        }


                        // Fondo: más fino, en forma de píldora
                        Rectangle {
                            id: fondo
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 8
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: fila.width + 28
                            height: root.base + 14
                            radius: height / 2
                            color: root.alfa(tema.surface, 0.82)
                            border.color: root.alfa(tema.primary, 0.55)
                            border.width: 1
                        }

                        Row {
                            id: fila
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: fondo.bottom
                            anchors.bottomMargin: 7
                            spacing: root.separacion

                            Repeater {
                                model: root.elementos

                                delegate: Item {
                                    id: ic
                                    required property var modelData
                                    required property int index
                                    readonly property bool sep: ic.modelData.separador === true

                                    property real zoom: ic.sep ? 1 : mon.zoomPara(ic.index)
                                    property real cerca: root.aumento > 0 ? (zoom - 1) / root.aumento : 0   // 0 = lejos, 1 = encima
                                    property real acumulado: 0   // rueda del touchpad: pasos pequeños

                                    width: ic.sep ? root.anchoSep : root.base * zoom
                                    height: root.base * (1 + root.aumento)

                                    // Separador: línea fina
                                    Rectangle {
                                        visible: ic.sep
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.bottom: parent.bottom
                                        anchors.bottomMargin: root.base * 0.15
                                        width: 1
                                        height: root.base * 0.7
                                        color: root.alfa(tema.surfaceText, 0.25)
                                    }

                                    Image {
                                        id: img
                                        visible: !ic.sep
                                        anchors.bottom: parent.bottom
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: parent.width
                                        height: parent.width
                                        sourceSize.width: 128
                                        sourceSize.height: 128
                                        source: ic.sep ? "" : Quickshell.iconPath(ic.modelData.icon, "application-x-executable")
                                        transform: Translate { id: salto }

                                        // Teñido con tu color; se quita y brilla al acercarte
                                        layer.enabled: !ic.sep
                                        layer.effect: MultiEffect {
                                            colorization: 0.8 * (1 - ic.cerca)
                                            colorizationColor: tema.primary
                                            shadowEnabled: true
                                            shadowColor: tema.primary
                                            shadowBlur: 1.0
                                            shadowOpacity: 0.9 * ic.cerca
                                        }
                                    }

                                    // Etiqueta flotante con el nombre (no con las miniaturas o el menú a la vista)
                                    Rectangle {
                                        visible: !ic.sep
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.bottom: img.top
                                        anchors.bottomMargin: 8
                                        width: etiqueta.width + 18
                                        height: 24
                                        radius: 12
                                        color: tema.primary
                                        opacity: ic.cerca > 0.9 && !mon.menu && !mon.vista ? 1 : 0
                                        Behavior on opacity {
                                            enabled: !root.sinAnim
                                            NumberAnimation { duration: 150 }
                                        }

                                        Text {
                                            id: etiqueta
                                            anchors.centerIn: parent
                                            width: Math.min(implicitWidth, 240)
                                            elide: Text.ElideRight
                                            text: ic.modelData.name
                                            color: tema.primaryText
                                            font.pixelSize: 11
                                            font.bold: true
                                        }
                                    }

                                    // Un punto por ventana abierta (hasta 3); más intensos si la app tiene el foco
                                    Row {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.top: parent.bottom
                                        anchors.topMargin: 2
                                        spacing: 3
                                        visible: !ic.sep
                                        Repeater {
                                            model: Math.min(3, ic.modelData.ventanas.length)
                                            delegate: Rectangle {
                                                width: 4
                                                height: 4
                                                radius: 2
                                                color: tema.primary
                                                opacity: ic.modelData.enfocada ? 1 : 0.5
                                            }
                                        }
                                    }

                                    // Izquierdo: ir / miniaturas / abrir · Medio: nueva ventana · Derecho: menú · Rueda: pasar entre ventanas
                                    MouseArea {
                                        anchors.fill: img
                                        enabled: !ic.sep
                                        hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                                        cursorShape: Qt.PointingHandCursor
                                        onEntered: mon.entrarIcono(ic.modelData, img)
                                        onExited: mon.salirIcono(ic.modelData)
                                        onWheel: w => {
                                            if (ic.modelData.ventanas.length === 0) return
                                            ic.acumulado += w.angleDelta.y
                                            if (Math.abs(ic.acumulado) < 120) return
                                            root.ciclar(ic.modelData, ic.acumulado < 0 ? 1 : -1)
                                            ic.acumulado = 0
                                        }
                                        onClicked: m => {
                                            if (m.button === Qt.RightButton) {
                                                if (mon.menu && mon.menu.clave === ic.modelData.clave) mon.cerrarMenu()
                                                else mon.abrirMenu(ic.modelData, img)
                                                return
                                            }
                                            mon.cerrarMenu()
                                            if (!root.sinAnim) rebote.start()
                                            if (m.button === Qt.MiddleButton && ic.modelData.entrada) { root.lanzar(ic.modelData.entrada); return }
                                            var d = ic.modelData
                                            // Varias ventanas: las miniaturas quedan fijas (segundo clic las cierra)
                                            if (d.ventanas.length > 1 && !d.cajon && !d.especial && root.modoMini !== "no") {
                                                if (mon.vistaFija && mon.vista && mon.vista.clave === d.clave) { mon.cerrarVista(); return }
                                                mon.abrirVista(d, img)
                                                mon.vistaFija = true
                                                return
                                            }
                                            mon.cerrarVista()
                                            root.activar(d, mon.salida)
                                        }
                                    }

                                    // Saltito al hacer clic
                                    SequentialAnimation {
                                        id: rebote
                                        NumberAnimation { target: salto; property: "y"; to: -10; duration: 120; easing.type: Easing.OutQuad }
                                        NumberAnimation { target: salto; property: "y"; to: 0; duration: 220; easing.type: Easing.OutCubic }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
