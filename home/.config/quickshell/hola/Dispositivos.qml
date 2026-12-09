import QtQuick
import Quickshell
import Quickshell.Services.UPower

// Batería de los dispositivos (mouse, teclado, audífonos, mando…) para la píldora «Dispositivos» (2026-12-08).
// Fuente: UPower (que ya importa la batería de BlueZ y la de los receptores USB); todo por eventos de D-Bus.
// Niveles con histéresis: bajo < umbralBajo · crítico < umbralCritico · vuelve a normal al cargar o > umbralBajo + 5.
// Al pasar a crítico: UN aviso por dispositivo (se rearma al volver a normal).
Scope {
    id: dsp

    property int umbralBajo: 15
    property int umbralCritico: 5
    readonly property int umbralNormal: dsp.umbralBajo + 5
    signal critico(string nombre, int pct)

    function icono(t) {
        if (t === UPowerDeviceType.Mouse || t === UPowerDeviceType.Touchpad) return 0xF037D
        if (t === UPowerDeviceType.Keyboard) return 0xF030C
        if (t === UPowerDeviceType.Headset || t === UPowerDeviceType.Headphones || t === UPowerDeviceType.Speakers
            || t === UPowerDeviceType.OtherAudio) return 0xF02CB
        if (t === UPowerDeviceType.GamingInput) return 0xF0297
        if (t === UPowerDeviceType.Phone) return 0xF011C
        if (t === UPowerDeviceType.Tablet || t === UPowerDeviceType.Pen) return 0xF04CE
        if (t === UPowerDeviceType.Wearable) return 0xF0897
        return 0xF00AF
    }

    // Lectura: se reevalúa sola cuando UPower avisa un cambio de porcentaje o estado
    readonly property var lectura: {
        if (dsp.prueba) return dsp.prueba
        var l = []
        UPower.devices.values.forEach(d => {
            if (!d.ready || d.powerSupply || d.isLaptopBattery) return
            if (d.type === UPowerDeviceType.LinePower || d.type === UPowerDeviceType.Battery || d.type === UPowerDeviceType.Ups) return
            if (!(d.percentage > 0)) return
            l.push({ id: d.nativePath, nombre: d.model || "Dispositivo", pct: Math.round(d.percentage * 100),
                     cargando: d.state === UPowerDeviceState.Charging || d.state === UPowerDeviceState.FullyCharged,
                     icono: dsp.icono(d.type) })
        })
        l.sort((a, b) => a.nombre.localeCompare(b.nombre))
        return l
    }

    property var niveles: ({})      // id → "normal" | "bajo" | "critico"
    property var avisados: ({})     // id → true (ya se avisó el crítico)

    onLecturaChanged: dsp.revisar()
    onUmbralBajoChanged: dsp.revisar()
    onUmbralCriticoChanged: dsp.revisar()

    function revisar() {
        var n = {}, av = Object.assign({}, dsp.avisados)
        dsp.lectura.forEach(x => {
            var antes = dsp.niveles[x.id] || "normal"
            var ahora
            if (x.cargando || x.pct >= dsp.umbralNormal) ahora = "normal"
            else if (x.pct < dsp.umbralCritico) ahora = "critico"
            else if (x.pct < dsp.umbralBajo) ahora = "bajo"
            else ahora = antes === "normal" ? "normal" : "bajo"     // entre bajo y normal: se queda (histéresis)
            if (ahora === "normal") delete av[x.id]
            if (ahora === "critico" && !av[x.id]) {
                av[x.id] = true
                dsp.critico(x.nombre, x.pct)
            }
            n[x.id] = ahora
        })
        dsp.niveles = n
        dsp.avisados = av
    }

    readonly property var todos: dsp.lectura.map(x => Object.assign({ nivel: dsp.niveles[x.id] || "normal" }, x))
    readonly property var normales: dsp.todos.filter(x => x.nivel === "normal")
    readonly property var bajos: dsp.todos.filter(x => x.nivel !== "normal")

    // Pruebas sin dispositivos reales: lista inventada que reemplaza a la lectura (null = la real)
    property var prueba: null
    property string encima: ""      // nombre del dispositivo bajo el cursor (lo pone la píldora)
}
