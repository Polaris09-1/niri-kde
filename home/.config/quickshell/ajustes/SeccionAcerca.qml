import QtQuick
import Quickshell
import Quickshell.Io

// Acerca de: datos del equipo y versiones (ajustes-acerca.py, solo lectura). Copiar la información la manda a
// wl-copy por stdin (nunca como argumento).
Column {
    id: c

    property var raiz
    spacing: 8

    readonly property var tema: c.raiz.tema
    function alfa(col, a) { return c.raiz.alfa(col, a) }

    property var d: null
    Process {
        id: pDatos
        running: true
        command: [c.raiz.bin + "ajustes-acerca.py"]
        stdout: StdioCollector { onStreamFinished: { try { c.d = JSON.parse(text) } catch (e) {} } }
    }

    function num(x) { return String(x).replace(".", ",") }
    readonly property var filas: {
        if (!c.d) return []
        var l = []
        l.push({ t: "Procesador", v: c.d.procesador + " · " + c.d.nucleos + " hilos" })
        c.d.graficas.forEach((g, i) => l.push({ t: i === 0 ? "Gráficos" : "", v: g.nombre + "  (driver " + g.driver + ")" }))
        l.push({ t: "Memoria", v: c.num(c.d.memoria) + " GB" })
        if (c.d.bateria) l.push({ t: "Batería", v: "Salud " + c.d.bateria.salud + " %" + (c.d.bateria.ciclos > 0 ? " · " + c.d.bateria.ciclos + " ciclos" : "") })
        l.push({ t: "Nombre en la red", v: c.d.nombreEquipo })
        return l
    }
    readonly property var filasSistema: {
        if (!c.d) return []
        return [
            { t: "Sistema", v: c.d.sistema + " · Linux " + c.d.kernel },
            { t: "Escritorio", v: "niri " + c.d.niri + " · Quickshell " + c.d.quickshell },
            { t: "Programas", v: c.d.paquetes.pacman + " paquetes" + (c.d.paquetes.flatpak ? " · " + c.d.paquetes.flatpak + " Flatpak" : "") },
            { t: "Encendido hace", v: c.d.encendido }
        ]
    }
    function textoCopiar() {
        if (!c.d) return ""
        var l = [c.d.modelo]
        c.filas.concat(c.filasSistema).forEach(f => { if (f.t !== "Nombre en la red") l.push((f.t || "") + (f.t ? ": " : "  ") + f.v) })
        if (c.d.disco) l.push("Disco: " + c.num(c.d.disco.usado) + " de " + c.num(c.d.disco.total) + " GB usados")
        return l.join("\n") + "\n"
    }
    Process {
        id: pCopiar
        command: ["wl-copy"]
        stdinEnabled: true
        property string texto: ""
        onStarted: { pCopiar.write(pCopiar.texto); pCopiar.stdinEnabled = false }
        onExited: code => c.raiz.avisar(code === 0 ? "Copiado: pega la información donde la necesites." : "No se pudo copiar.", code !== 0)
    }

    // ===== Cabecera =====
    Ancla {
        raiz: c.raiz
        opId: "acerca.equipo"
        Item {
            width: parent.width
            height: Math.max(logo.height, cab.implicitHeight) + 8
            Rectangle {
                id: logo
                width: 64
                height: 64
                radius: 20
                anchors.verticalCenter: parent.verticalCenter
                color: c.tema.primary
                Text {
                    anchors.centerIn: parent
                    text: c.raiz.ic(0xF08C7)        // logo de Arch
                    font.family: c.raiz.fuente
                    font.pixelSize: 36
                    color: c.tema.primaryText
                }
            }
            Column {
                id: cab
                anchors.left: logo.right
                anchors.leftMargin: 16
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3
                Text {
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: c.d ? c.d.modelo : "Leyendo…"
                    font.family: c.raiz.fuente
                    font.pixelSize: 17
                    font.bold: true
                    color: c.tema.surfaceText
                }
                Text {
                    width: parent.width
                    wrapMode: Text.Wrap
                    visible: !!c.d
                    text: c.d ? c.d.sistema + " · niri " + c.d.niri + " · Quickshell " + c.d.quickshell : ""
                    font.family: c.raiz.fuente
                    font.pixelSize: 11
                    color: c.alfa(c.tema.surfaceText, 0.7)
                }
            }
        }
    }

    // ===== Equipo =====
    component Fila: Item {
        id: fila
        required property var modelData
        width: parent ? parent.width : 400
        height: Math.max(et.implicitHeight, val.implicitHeight) + 4
        Text {
            id: et
            width: 150
            wrapMode: Text.Wrap
            text: fila.modelData.t
            font.family: c.raiz.fuente
            font.pixelSize: 12
            color: c.alfa(c.tema.surfaceText, 0.62)
        }
        Text {
            id: val
            anchors.left: et.right
            anchors.leftMargin: 10
            anchors.right: parent.right
            wrapMode: Text.Wrap
            text: fila.modelData.v
            textFormat: Text.PlainText
            font.family: c.raiz.fuente
            font.pixelSize: 12
            color: c.tema.surfaceText
        }
    }

    Etiqueta { s: c.raiz; tema: c.tema; texto: "Equipo" }
    Ancla {
        raiz: c.raiz
        Repeater { model: c.filas; delegate: Fila {} }
    }

    // ===== Almacenamiento =====
    Etiqueta { visible: !!c.d && !!c.d.disco; s: c.raiz; tema: c.tema; texto: "Almacenamiento" }
    Ancla {
        visible: !!c.d && !!c.d.disco
        raiz: c.raiz
        Text {
            width: parent.width
            wrapMode: Text.Wrap
            text: c.d && c.d.disco ? c.num(c.d.disco.usado) + " GB usados de " + c.num(c.d.disco.total) + " GB · quedan " + c.num(c.d.disco.libre) + " GB" : ""
            font.family: c.raiz.fuente
            font.pixelSize: 12
            color: c.tema.surfaceText
        }
        Rectangle {
            width: parent.width
            height: 10
            radius: 5
            color: c.alfa(c.tema.surfaceText, 0.12)
            Rectangle {
                readonly property real parte: c.d && c.d.disco ? c.d.disco.usado / Math.max(1, c.d.disco.total) : 0
                width: parent.width * parte
                height: parent.height
                radius: 5
                color: parte > 0.9 ? "#e05555" : c.tema.primary
            }
        }
        FilaSimple {
            raiz: c.raiz
            t: "¿Qué ocupa espacio?"
            a: "Filelight dibuja tus carpetas por tamaño."
            BotonTexto {
                tema: c.tema
                fuente: c.raiz.fuente
                texto: "Abrir Filelight"
                onClic: c.raiz.ejecutar(["sh", "-c", "command -v filelight >/dev/null && exec filelight \"$HOME\""])
            }
        }
    }

    // ===== Sistema =====
    Etiqueta { s: c.raiz; tema: c.tema; texto: "Sistema" }
    Ancla {
        raiz: c.raiz
        Repeater { model: c.filasSistema; delegate: Fila {} }
    }

    Row {
        spacing: 8
        BotonTexto {
            tema: c.tema
            fuente: c.raiz.fuente
            texto: "Copiar información"
            onClic: {
                if (!c.d || pCopiar.running) return
                pCopiar.texto = c.textoCopiar()
                pCopiar.stdinEnabled = true
                pCopiar.running = true
            }
        }
        BotonTexto {
            tema: c.tema
            fuente: c.raiz.fuente
            texto: "Actualizar datos"
            onClic: pDatos.running = true
        }
    }
}
