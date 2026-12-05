import QtQuick
import QtMultimedia
import Quickshell
import Quickshell.Io

// Vista previa animada de la galería: reproduce en bucle y sin sonido el vídeo o GIF elegido,
// aunque no esté aplicado. Los vídeos se reproducen desde la copia optimizada de
// fondo-optimizar.sh (pantalla, 30 fps; la misma caché que usa el módulo "fondo"), nunca desde el
// original 4K. Si la copia aún no existe, se crea en segundo plano y mientras tanto queda la
// imagen fija. ruta = "" detiene todo (al cerrar la galería).
// La tarjeta del centro no decodifica nada: copia esta imagen con un ShaderEffectSource.
Item {
    id: pa

    property string ruta: ""
    property int anchoV: 1920
    property int altoV: 1080
    property int fps: 30
    readonly property string script: Quickshell.env("HOME") + "/.local/bin/fondo-optimizar.sh"

    property var optimizados: ({})        // "ruta|AnchoxAlto" -> copia ("" = no se pudo)
    // La copia tiene la forma de la tarjeta: de pie para celular o un monitor vertical (antes salía una franja
    // de 1920×1080 recortada del vídeo vertical, muy ampliada en la tarjeta)
    readonly property string tam: pa.anchoV + "x" + pa.altoV
    function clave(r) { return r + "|" + pa.tam }
    onTamChanged: if (pa.ruta !== "") { pa.detener(); espera.interval = 0; espera.restart() }
    property string reproduciendo: ""     // ruta original que se está viendo
    property bool listo: false            // ya hay un fotograma pintado de "reproduciendo"
    readonly property bool esGif: /\.gif$/i.test(pa.reproduciendo)

    function detener() {
        reproductor.stop()
        reproductor.source = ""
        gif.source = ""
        pa.listo = false
        pa.reproduciendo = ""
    }

    // Cada cambio detiene lo anterior y espera a que la selección se asiente (no decodifica
    // nada mientras recorres el carrusel deprisa). La primera vez (al abrir) no hay nada que
    // asentar: empieza en la siguiente vuelta del bucle de eventos.
    property bool primera: true
    onRutaChanged: {
        pa.detener()
        if (pa.ruta === "") { espera.stop(); return }
        espera.interval = pa.primera ? 0 : 250
        pa.primera = false
        espera.restart()
    }

    Timer {
        id: espera
        interval: 250
        onTriggered: pa.empezar()
    }

    function empezar() {
        var r = pa.ruta
        if (r === "") return
        if (/\.gif$/i.test(r)) {
            pa.reproduciendo = r
            gif.source = "file://" + r
            return
        }
        if (pa.optimizados[pa.clave(r)] !== undefined) { pa.usar(r, pa.optimizados[pa.clave(r)]); return }
        if (optimizar.running) return      // al terminar el que va, se vuelve a intentar
        optimizar.para = r
        optimizar.claveDe = pa.clave(r)
        optimizar.command = [pa.script, r, String(pa.anchoV), String(pa.altoV), String(pa.fps)]
        optimizar.running = true
    }

    function usar(r, copia) {
        if (r !== pa.ruta || copia === "") return
        pa.reproduciendo = r
        reproductor.source = "file://" + copia
        reproductor.play()
    }

    Process {
        id: optimizar
        property string para: ""
        property string claveDe: ""
        stdout: SplitParser {
            onRead: linea => {
                var copia = Object.assign({}, pa.optimizados)
                if (linea.startsWith("LISTO ")) {
                    copia[optimizar.claveDe] = linea.slice(6)
                    pa.optimizados = copia
                    if (optimizar.claveDe === pa.clave(optimizar.para)) pa.usar(optimizar.para, copia[optimizar.claveDe])
                } else if (linea.startsWith("FALLO")) {
                    copia[optimizar.claveDe] = ""
                    pa.optimizados = copia
                }
                // ORIGINAL: la copia se está creando; mientras, queda la imagen fija
            }
        }
        onRunningChanged: if (!running && pa.ruta !== "" && (pa.reproduciendo !== pa.ruta || optimizar.claveDe !== pa.clave(pa.ruta))) espera.restart()
    }

    MediaPlayer {
        id: reproductor
        loops: MediaPlayer.Infinite
        videoOutput: salida
        // Sin audioOutput: nunca suena
        onErrorOccurred: (codigo, texto) => console.warn("galeria: error de vídeo:", texto)
    }

    VideoOutput {
        id: salida
        anchors.fill: parent
        visible: !pa.esGif
        fillMode: VideoOutput.PreserveAspectCrop
        // Se muestra al llegar el primer fotograma de verdad (sin parpadeo negro y sin esperar de más)
        Connections {
            target: salida.videoSink
            function onVideoFrameChanged() {
                if (!pa.listo && !pa.esGif && pa.reproduciendo !== ""
                    && reproductor.playbackState === MediaPlayer.PlayingState)
                    pa.listo = true
            }
        }
    }

    AnimatedImage {
        id: gif
        anchors.fill: parent
        visible: pa.esGif
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        playing: source != ""
        onStatusChanged: if (status === Image.Ready && pa.esGif) pa.listo = true
    }

    function info() {
        return { ruta: pa.ruta, reproduciendo: pa.reproduciendo, listo: pa.listo,
            fuente: pa.esGif ? gif.source.toString() : reproductor.source.toString(),
            estado: reproductor.playbackState, optimizando: optimizar.running }
    }
}
