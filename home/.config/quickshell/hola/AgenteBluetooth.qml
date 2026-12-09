import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth

// Agente de emparejamiento Bluetooth + órdenes a bluez (2026-12-08: agente propio).
//
// - ~/.local/bin/bt-agente.py (Python + Gio, D-Bus con BlueZ) se registra como agente por defecto
//   (KeyboardDisplay) y habla por líneas JSON: ya no se lee la salida de bluetoothctl.
// - Las preguntas (código, Sí/No, PIN) se muestran en el panel y en un aviso grande en el centro
//   (VentanaCodigo en shell.qml); la respuesta vuelve por stdin ("responder <id> si|no [pin]").
// - Búsqueda clásica + baja energía (Transport=auto) mientras la página está abierta (buscar si|no).
// - Al emparejar: confianza automática (Trusted) y conexión, dentro del agente.
// - El ESTADO (emparejado/conectado) nunca sale de aquí: sale de las propiedades reales de bluez
//   (Quickshell.Bluetooth, vía D-Bus). Aquí solo se verifica.
Scope {
    id: ag

    property string comando: Quickshell.env("HOME") + "/.local/bin/bt-agente.py"
    property bool activo: Bluetooth.defaultAdapter !== null
    property bool registrado: false

    // Pregunta pendiente del agente:
    // { id, tipo: "confirmar"|"autorizar"|"pin"|"mostrar", codigo, escritas, mac, nombre, servicio, teclado }
    property var solicitud: null
    // Operación en curso: { mac, tipo: "pair"|"connect"|"disconnect"|"remove", texto }
    property var operacion: null
    // Último aviso para el panel: { mac, texto, error }
    property var aviso: null

    signal pidioAtencion()     // llegó una pregunta: hay que mostrar el panel

    // ===== Utilidades =====
    function dispositivo(mac) {
        return Bluetooth.devices.values.find(d => d.address === mac) || null
    }
    function nombre(mac) {
        var d = ag.dispositivo(mac)
        return d ? (d.name || mac) : (mac || "el dispositivo")
    }
    function avisar(mac, texto, error) {
        ag.aviso = { mac: mac, texto: texto, error: error }
    }
    // Errores de bluez en lenguaje claro
    function traducir(t) {
        if (/AuthenticationFailed/i.test(t)) return "El emparejamiento falló: el código no coincidió o no se escribió a tiempo"
        if (/AuthenticationCanceled|Canceled/i.test(t)) return "Se canceló el emparejamiento"
        if (/AuthenticationRejected|Rejected/i.test(t)) return "Se rechazó el emparejamiento"
        if (/AuthenticationTimeout/i.test(t)) return "Se acabó el tiempo para confirmar el código"
        if (/ConnectionAttemptFailed|page.timeout|Host is down|timed? ?out|NoReply/i.test(t)) return "El dispositivo no respondió. Ponlo en modo de emparejar y acércalo"
        if (/AlreadyExists/i.test(t)) return "Ya estaba emparejado"
        if (/InProgress/i.test(t)) return "Ya hay una operación en curso; espera un momento"
        if (/profile.unavailable|NotAvailable/i.test(t)) return "PERFIL"
        if (/NotReady/i.test(t)) return "El Bluetooth no está listo (¿está apagado?)"
        if (/DoesNotExist|not available|no apareció/i.test(t)) return "El dispositivo no apareció al buscar. Ponlo en modo de emparejar y vuelve a tocarlo"
        return "No se pudo completar: " + t
    }

    // ===== Órdenes =====
    function enviar(linea) {
        if (proc.running) proc.write(linea + "\n")
    }
    function empezar(mac, tipo) {
        ag.operacion = { mac: mac, tipo: tipo, texto: "" }
        ag.aviso = null
        vigia.restart()
    }
    function emparejar(mac) { ag.empezar(mac, "pair"); ag.enviar("emparejar " + mac) }
    function conectar(mac) { ag.empezar(mac, "connect"); ag.enviar("conectar " + mac) }
    function desconectar(mac) { ag.empezar(mac, "disconnect"); ag.enviar("desconectar " + mac) }
    function olvidar(mac) { ag.empezar(mac, "remove"); ag.enviar("olvidar " + mac) }
    function cancelar(mac) { ag.solicitud = null; ag.enviar("cancelar " + mac) }
    function buscar(si) { ag.enviar("buscar " + (si ? "si" : "no")) }

    // Respuesta a la pregunta del agente (acepta = true/false; pin opcional)
    function responder(acepta, pin) {
        var s = ag.solicitud
        if (!s) return
        ag.solicitud = null
        if (s.tipo !== "mostrar") ag.enviar("responder " + s.id + " " + (acepta ? "si" : "no") + (pin ? " " + String(pin).replace(/\s/g, "") : ""))
        if (acepta && s.tipo === "confirmar")
            ag.avisar(s.mac, "Si el otro aparato muestra el mismo código, acéptalo también ahí", false)
        if (!acepta && s.tipo !== "mostrar") ag.avisar(s.mac, "Rechazaste el emparejamiento", true)
    }

    function terminar() {
        ag.operacion = null
        vigia.stop()
    }

    // ===== Eventos del agente (JSON por línea) =====
    function evento(l) {
        var e
        try { e = JSON.parse(l) } catch (err) { return }
        if (e.ev === "listo") { ag.registrado = true; return }
        if (e.ev === "pide") {
            ag.solicitud = { id: e.id, tipo: e.tipo, codigo: e.codigo || "", escritas: e.escritas || 0, mac: e.mac,
                             nombre: e.nombre || ag.nombre(e.mac), servicio: e.servicio || "", teclado: !!e.teclado }
            if (ag.operacion && ag.operacion.mac === e.mac) vigia.restart()
            ag.pidioAtencion()
            return
        }
        if (e.ev === "cancelado") {
            var s = ag.solicitud
            ag.solicitud = null
            if (s && ag.operacion && ag.operacion.tipo === "pair") ag.avisar(s.mac, "Se canceló el emparejamiento (tiempo agotado o el otro aparato lo canceló)", true)
            return
        }
        if (e.ev === "estado") {
            if (ag.operacion && ag.operacion.mac === e.mac) ag.operacion = Object.assign({}, ag.operacion, { texto: e.texto })
            return
        }
        if (e.ev === "fin") {
            if (e.op === "pair" || e.op === "connect") {
                // El código ya no hace falta en pantalla
                if (ag.solicitud && ag.solicitud.mac === e.mac) ag.solicitud = null
            }
            if (!e.ok) {
                var t = ag.traducir(e.error || "")
                if (e.op === "connect" && t === "PERFIL")
                    ag.avisar(e.mac, "Está emparejado, pero ahora no hay ningún servicio que conectar (audio, internet). Es normal en celulares: se conecta solo cuando lo usas", false)
                else ag.avisar(e.mac, t === "PERFIL" ? "No se pudo completar" : t, true)
                ag.terminar()
                return
            }
            verificar.esperar(e.mac, e.op === "pair" ? "pair" : e.op === "connect" ? "connect" : e.op === "remove" ? "remove" : "disconnect")
        }
    }

    // Comprueba con las propiedades REALES de bluez antes de decir que salió bien
    Timer {
        id: verificar
        property string mac: ""
        property string tipo: ""
        property int intentos: 0
        interval: 700
        repeat: true
        function esperar(m, t) { verificar.mac = m; verificar.tipo = t; verificar.intentos = 0; verificar.restart() }
        onTriggered: {
            var d = ag.dispositivo(verificar.mac)
            var ok = verificar.tipo === "remove" ? (!d || !d.paired)
                : d && (verificar.tipo === "pair" ? d.paired
                : verificar.tipo === "connect" ? (d.connected && d.paired)
                : !d.connected)
            if (ok || ++verificar.intentos >= 6) {
                stop()
                var n = ag.nombre(verificar.mac)
                if (verificar.tipo === "pair") {
                    if (ok) ag.avisar(verificar.mac, "Emparejado con " + n + (d.trusted ? " (de confianza)" : ""), false)
                    else ag.avisar(verificar.mac, "bluetoothctl dijo que se emparejó, pero bluez no lo confirma. Vuelve a intentarlo", true)
                } else if (verificar.tipo === "connect") {
                    if (ok) ag.avisar(verificar.mac, "Conectado a " + n, false)
                    else ag.avisar(verificar.mac, n + " no quedó conectado (el sistema no lo confirma)", true)
                } else if (verificar.tipo === "remove") {
                    ag.avisar(verificar.mac, ok ? "Se olvidó " + n : "No se pudo olvidar " + n, !ok)
                } else {
                    ag.avisar(verificar.mac, ok ? "Desconectado de " + n : "No se pudo desconectar " + n, !ok)
                }
                ag.terminar()
            }
        }
    }

    // Si no pasa nada en 90 s, avisa y suelta la operación (escribir el código en un teclado lleva su tiempo)
    Timer {
        id: vigia
        interval: 90000
        onTriggered: {
            if (ag.operacion) ag.avisar(ag.operacion.mac, ag.nombre(ag.operacion.mac) + " no respondió a tiempo", true)
            ag.solicitud = null
            ag.operacion = null
        }
    }

    // ===== El proceso del agente =====
    Process {
        id: proc
        command: [ag.comando]
        running: ag.activo
        stdinEnabled: true
        environment: ({ LC_ALL: "C.UTF-8" })
        stdout: SplitParser { onRead: l => ag.evento(l) }
        onExited: {
            ag.registrado = false
            ag.solicitud = null
            if (ag.activo) reinicio.restart()
        }
    }

    Timer {
        id: reinicio
        interval: 3000
        onTriggered: if (ag.activo) proc.running = true
    }

    // ===== Perfiles que ofrece un dispositivo (bluetoothctl info) =====
    property var perfiles: ({})      // mac -> [texto, ...]

    function pedirPerfiles(mac) {
        if (pInfo.running) return
        pInfo.mac = mac
        pInfo.command = ["bluetoothctl", "info", mac]
        pInfo.running = true
    }

    Process {
        id: pInfo
        property string mac: ""
        stdout: StdioCollector {
            onStreamFinished: {
                var t = text
                var l = []
                if (/0000110a-/i.test(t)) l.push("Audio: escuchar el celular en la laptop")
                if (/0000111f-|00001112-/i.test(t)) l.push("Llamadas manos libres")
                if (/0000110e-|0000110c-/i.test(t)) l.push("Controles de música")
                if (/00001116-/i.test(t)) l.push("Compartir internet (anclaje Bluetooth)")
                if (/0000110b-/i.test(t)) l.push("Audio: la laptop suena en el dispositivo")
                if (/00001124-|00001812-/i.test(t)) l.push("Teclado / mouse")
                if (/00001105-/i.test(t)) l.push("Archivos (requiere el paquete bluez-obex)")
                var p = Object.assign({}, ag.perfiles)
                p[pInfo.mac] = l
                ag.perfiles = p
            }
        }
    }
}
