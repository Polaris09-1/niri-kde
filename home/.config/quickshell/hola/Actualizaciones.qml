import QtQuick
import Quickshell
import Quickshell.Io

// Estado de las actualizaciones (lo dibuja PaginaActualizaciones.qml y la píldora de la barra).
// Todo el trabajo lo hace ~/.local/bin/actualizaciones.py:
//   revisar  → ~/.cache/actualizaciones/revision.json (checkupdates, AUR si hay yay/paru, fwupd, noticias de Arch)
//   iniciar  → proceso aparte con su propia sesión: sigue aunque se cierre el panel o se recargue la barra
//   estado   → revisión + trabajo en curso + si hay que reiniciar
Item {
    id: a

    readonly property string script: Quickshell.env("HOME") + "/.local/bin/actualizaciones.py"

    property var revision: ({})
    property var trabajo: ({})
    property var reiniciar: []            // paquetes que piden reiniciar (hasta el siguiente arranque)
    property bool reinicioSimulado: false
    property bool revisando: false

    readonly property int cuenta: (a.revision.pacman || []).length
    readonly property int cuentaAur: ((a.revision.aur || {}).lista || []).length
    readonly property int cuentaFirmware: (a.revision.firmware || []).length
    readonly property int total: a.cuenta + a.cuentaAur + a.cuentaFirmware
    readonly property bool trabajando: a.trabajo.estado === "clave" || a.trabajo.estado === "corriendo"
    readonly property bool hayQueReiniciar: a.reiniciar.length > 0
    // Al terminar, el propio trabajo vuelve a buscar (trabajo.revisando) antes de soltar el cerrojo
    readonly property bool buscando: a.revisando || a.trabajo.revisando === true

    function leer() { if (!pEstado.running) pEstado.running = true }
    function buscar() {
        if (pRevisar.running || a.trabajando || a.trabajo.revisando === true) return
        a.revisando = true
        pRevisar.running = true
    }
    // Lanza la actualización (o el firmware) aparte: execDetached, porque una recarga mata a los hijos de la barra
    function iniciar(tipo, simular) {
        if (a.trabajando) return
        var args = [a.script, "iniciar", tipo]
        if (simular) args.push("--simular=" + simular)
        Quickshell.execDetached(args)
        a.trabajo = { estado: "clave", tipo: tipo, fase: "Esperando la contraseña", progreso: 0 }
        rapido.restart()
    }

    Process {
        id: pEstado
        command: [a.script, "estado"]
        environment: ({ LC_ALL: "C.UTF-8" })
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(text)
                    a.revision = d.revision || {}
                    a.trabajo = d.trabajo || {}
                    a.reiniciar = d.reiniciar || []
                    a.reinicioSimulado = d.reinicioSimulado === true
                } catch (e) {}
            }
        }
    }
    Process {
        id: pRevisar
        command: [a.script, "revisar"]
        environment: ({ LC_ALL: "C.UTF-8" })
        onExited: { a.revisando = false; a.leer() }
    }

    // Mientras actualiza o vuelve a buscar al terminar, cada segundo; si no, cada minuto
    Timer {
        id: rapido
        interval: a.trabajando || a.trabajo.revisando === true ? 1000 : 60000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: a.leer()
    }
    // Buscar: 3 minutos tras arrancar (sin competir con el inicio de sesión) y luego cada 3 horas
    Timer {
        interval: 3 * 60 * 1000
        running: true
        onTriggered: { a.buscar(); cadaTres.start() }
    }
    Timer {
        id: cadaTres
        interval: 3 * 60 * 60 * 1000
        repeat: true
        onTriggered: a.buscar()
    }
    // Al terminar una actualización el propio script vuelve a revisar; aquí solo se relee
    onTrabajandoChanged: if (!a.trabajando) { a.leer(); otraVez.restart() }
    Timer { id: otraVez; interval: 5000; onTriggered: a.leer() }

    // Cuánto hace de la última revisión, en palabras
    function hace(seg) {
        if (!seg) return "nunca"
        var d = Math.max(0, Math.floor(Date.now() / 1000 - seg))
        if (d < 90) return "hace un momento"
        if (d < 3600) return "hace " + Math.round(d / 60) + " min"
        if (d < 86400) return "hace " + Math.round(d / 3600) + " h"
        return "hace " + Math.round(d / 86400) + " días"
    }
}
