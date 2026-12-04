import QtQuick
import Quickshell
import Quickshell.Io

// Discos y memorias USB (lo pinta PaginaSistema.qml; avisa al conectar). El trabajo, en ~/.local/bin/almacenamiento.py:
//   vigilar  → proceso hijo que escucha a UDisks2, monta solo lo que se conecta (una vez por sesión: una
//              recarga de la barra no lo repite) y da una línea JSON por evento
//   expulsar → desmonta, cierra lo cifrado y apaga el dispositivo; si algo lo usa, dice qué programa
// Avisos con destino usb:<drive>|<montaje> (Avisos.qml): clic abre Dolphin ahí, botón Expulsar.
Item {
    id: a

    readonly property string script: Quickshell.env("HOME") + "/.local/bin/almacenamiento.py"

    property var sistema: []          // [{montaje, nombre, total, usado}]
    property var externos: []         // [{drive, nombre, detalle, montado, volumenes:[…]}]
    property string error: ""
    property var ocupado: ({})        // drive → "expulsando" | "montando" | "desbloqueando"
    property var motivos: ({})        // drive → último error (se muestra en la tarjeta)

    readonly property int cuentaMontados: a.externos.filter(d => d.montado).length

    function pon(obj, clave, valor) {
        var o = Object.assign({}, obj)
        if (valor === undefined) delete o[clave]
        else o[clave] = valor
        return o
    }
    function avisar(titulo, texto, destino, icono, urgente) {
        var cmd = ["notify-send", "-a", "Almacenamiento", "-i", icono || "drive-removable-media-usb",
                   "-h", "string:x-hola-destino:" + destino]
        if (urgente) cmd.push("-u", "critical")
        else cmd.push("-t", "6000")
        Quickshell.execDetached(cmd.concat(["--", titulo, texto]))
    }
    function porDrive(drive) { return a.externos.find(d => d.drive === drive) || null }
    function releer() { if (!pLista.running) pLista.running = true }

    // ----- vigilante (si muere, vuelve a arrancar a los 3 s) -----
    Process {
        id: pVigilar
        command: [a.script, "vigilar"]
        running: true
        environment: ({ LC_ALL: "C.UTF-8" })
        stdout: SplitParser {
            onRead: linea => a.evento(linea)
        }
        onExited: reintentar.start()
    }
    Timer { id: reintentar; interval: 3000; onTriggered: pVigilar.running = true }

    function evento(linea) {
        var e
        try { e = JSON.parse(linea) } catch (x) { return }
        if (e.tipo === "lista") {
            a.sistema = e.datos.sistema || []
            a.externos = e.datos.externos || []
            a.error = e.datos.error || ""
            // Lo que ya no está no deja estados colgados
            var hay = a.externos.map(d => d.drive)
            Object.keys(a.ocupado).forEach(k => { if (hay.indexOf(k) < 0) a.ocupado = a.pon(a.ocupado, k) })
            Object.keys(a.motivos).forEach(k => { if (hay.indexOf(k) < 0) a.motivos = a.pon(a.motivos, k) })
        } else if (e.tipo === "montado") {
            a.avisar(e.nombre + " conectado", e.detalle + ". Haz clic para abrirlo.", "usb:" + e.drive + "|" + e.montaje)
        } else if (e.tipo === "cifrado") {
            a.avisar(e.nombre + " está cifrado", "Escribe su contraseña en Sistema para abrirlo.", "pagina:sistema",
                     "drive-removable-media-usb", false)
        } else if (e.tipo === "noMontado") {
            a.motivos = a.pon(a.motivos, e.drive, e.motivo)
            a.avisar("No se pudo abrir " + e.nombre, e.motivo, "pagina:sistema", "dialog-warning", false)
        } else if (e.tipo === "quitadoSinExpulsar") {
            a.avisar(e.nombre + " se quitó sin expulsar",
                     "Expúlsalo antes de desconectarlo: lo que se estaba copiando puede quedar incompleto.",
                     "pagina:sistema", "dialog-warning", false)
        }
    }

    // ----- lista a demanda (al abrir la página: el espacio usado cambia sin eventos) -----
    Process {
        id: pLista
        command: [a.script, "lista"]
        environment: ({ LC_ALL: "C.UTF-8" })
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(text)
                    a.sistema = d.sistema || []
                    a.externos = d.externos || []
                    a.error = d.error || ""
                } catch (x) {}
            }
        }
    }

    // ----- acciones: una a la vez por dispositivo, cada una con su proceso -----
    // Expulsar: execDetached no daría el resultado; un Process basta (desmontar tarda poco y si la barra
    // se recarga a mitad, el script sigue hasta el final igual que antes: UDisks hace el trabajo).
    Component {
        id: cAccion
        Process {
            id: pr
            property string drive: ""
            property string nombre: ""
            property string tipo: ""
            property string clave: ""        // solo desbloquear: va por stdin y se borra
            environment: ({ LC_ALL: "C.UTF-8" })
            stdinEnabled: pr.tipo === "desbloqueando"
            stdout: StdioCollector { id: salida }
            onStarted: {
                if (pr.tipo !== "desbloqueando") return
                pr.write(pr.clave + "\n")
                pr.clave = ""
                pr.stdinEnabled = false          // cierra stdin
            }
            onExited: code => {
                var r = {}
                try { r = JSON.parse(salida.text) } catch (x) { r = { ok: false, motivo: "No se pudo (error " + code + ")." } }
                a.terminado(pr.drive, pr.nombre, pr.tipo, r)
                pr.destroy()
            }
        }
    }
    function accion(drive, tipo, args, clave) {
        if (a.ocupado[drive]) return
        var d = a.porDrive(drive)
        a.ocupado = a.pon(a.ocupado, drive, tipo)
        a.motivos = a.pon(a.motivos, drive)
        var p = cAccion.createObject(a, { drive: drive, nombre: d ? d.nombre : "El dispositivo", tipo: tipo,
                                           clave: clave || "", command: [a.script].concat(args) })
        p.running = true
    }
    function expulsar(drive) { a.accion(drive, "expulsando", ["expulsar", drive]) }
    function montar(drive, bloque) { a.accion(drive, "montando", ["montar", bloque]) }
    function desbloquear(drive, bloque, clave) { a.accion(drive, "desbloqueando", ["desbloquear", bloque], clave) }
    function abrir(montaje) { if (montaje) Quickshell.execDetached(["dolphin", "--new-window", montaje]) }

    signal resultado(string drive, bool ok, string texto)
    function terminado(drive, nombre, tipo, r) {
        a.ocupado = a.pon(a.ocupado, drive)
        if (!r.ok) {
            a.motivos = a.pon(a.motivos, drive, r.motivo || "No se pudo.")
            if (tipo === "expulsando")
                a.avisar("No se pudo expulsar " + nombre, r.motivo || "", "pagina:sistema", "dialog-warning", false)
        } else if (tipo === "expulsando") {
            a.avisar("Ya puedes desconectar " + nombre, r.aviso || "Se expulsó de forma segura.", "pagina:sistema",
                     "drive-removable-media-usb", false)
        } else if (tipo === "desbloqueando" || tipo === "montando") {
            if (r.motivo) a.motivos = a.pon(a.motivos, drive, r.motivo)
            if (r.montaje) a.abrir(r.montaje)
        }
        a.resultado(drive, !!r.ok, r.ok ? (r.aviso || "") : (r.motivo || ""))
        a.releer()
    }

    // Para el IPC de prueba
    function simular(orden, modo) {
        Quickshell.execDetached([a.script, "simular", orden].concat(modo ? [modo] : []))
    }
}
