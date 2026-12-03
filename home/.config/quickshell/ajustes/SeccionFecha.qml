import QtQuick
import Quickshell
import Quickshell.Io

// Fecha, hora e idioma. Zona horaria y hora son del sistema: las cambia systemd por medio de ajustes-fecha.py
// (root.correrFecha) y el agente polkit del escritorio ("permisos") pide la contraseña, salvo zona y hora automática
// con la regla 49-ajustes-fecha.rules (estado.zonaSinClave / ntpSinClave). El idioma es por usuario
// (~/.config/locale.conf, sin contraseña); solo generar idiomas nuevos la pide, una vez (los 6 de los chips juntos).
// Formato de la hora y primer día de la semana (para la barra) los pinta el catálogo debajo.
Column {
    id: c

    property var raiz
    spacing: 8

    readonly property var tema: c.raiz.tema
    function alfa(col, a) { return c.raiz.alfa(col, a) }

    // ===== Estado del sistema =====
    property var estado: null
    Process {
        id: pEstado
        running: true
        command: [c.raiz.bin + "ajustes-fecha.py", "estado"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { c.estado = JSON.parse(text) } catch (e) { return }
                if (!c.borradorTocado) { c.borIdioma = c.estado.idioma || c.estado.sesionIdioma; c.borFormatos = c.estado.formatos || c.estado.sesionFormatos }
            }
        }
    }
    function releer() { pEstado.running = true }
    property bool esperandoHora: false
    Connections {
        target: c.raiz
        function onFechaCambiada(ok, error) {
            if (c.esperandoHora) {
                c.esperandoHora = false
                if (ok) c.raiz.avisar("Hora cambiada.", false)
            }
            c.borradorTocado = false
            c.releer()
        }
    }

    // Hora en vivo (con el formato elegido para la barra)
    property date ahora: new Date()
    Timer { interval: 1000; running: true; repeat: true; onTriggered: c.ahora = new Date() }
    function hora(d) {
        if (c.raiz.valor("reloj.formato") !== "12") return Qt.formatDateTime(d, "HH:mm:ss")
        var h = d.getHours()
        return ((h + 11) % 12 + 1) + Qt.formatDateTime(d, ":mm:ss") + (h < 12 ? " a. m." : " p. m.")
    }

    // ===== Zonas horarias =====
    readonly property var regiones: ({
        "America": "América", "Europe": "Europa", "Asia": "Asia", "Africa": "África", "Atlantic": "Atlántico",
        "Pacific": "Pacífico", "Indian": "Índico", "Australia": "Australia", "Antarctica": "Antártida", "Arctic": "Ártico",
        "Etc": "Genérica", "America/Argentina": "Argentina", "America/Indiana": "Indiana (EE. UU.)",
        "America/Kentucky": "Kentucky (EE. UU.)", "America/North_Dakota": "Dakota del Norte (EE. UU.)"
    })
    // Para encontrar ciudades por su nombre en español
    readonly property string alias: "Nueva York=New_York|Ciudad de México=Mexico_City|Londres=London|Paris=Paris|París=Paris|Roma=Rome|"
        + "Berlín=Berlin|Lisboa=Lisbon|Atenas=Athens|Moscú=Moscow|Tokio=Tokyo|Pekín=Shanghai|China=Shanghai|"
        + "Galápagos=Galapagos|Bogotá=Bogota|Asunción=Asuncion|São Paulo=Sao_Paulo|Sao Paulo=Sao_Paulo|"
        + "Panamá=Panama|Ciudad de Panamá=Panama|Cancún=Cancun|Nueva Delhi=Kolkata|India=Kolkata|Estambul=Istanbul|"
        + "El Cairo=Cairo|Varsovia=Warsaw|Bruselas=Brussels|Viena=Vienna|Estocolmo=Stockholm|Copenhague=Copenhagen|"
        + "Ecuador=Guayaquil|Quito=Guayaquil|Cuenca=Guayaquil|Perú=Lima|Chile=Santiago|Colombia=Bogota|España=Madrid|"
        + "Venezuela=Caracas|Bolivia=La_Paz|Uruguay=Montevideo|Cuba=Havana|La Habana=Havana|Seúl=Seoul|Singapur=Singapore"
    property var zonas: []
    property bool buscandoZona: false
    Process {
        id: pZonas
        command: [c.raiz.bin + "ajustes-fecha.py", "zonas"]
        stdout: StdioCollector { onStreamFinished: { try { c.zonas = JSON.parse(text) } catch (e) {} } }
    }
    function nombreZona(id) {
        if (!id) return ""
        var p = id.split("/")
        var region = p.slice(0, -1).join("/")
        return p[p.length - 1].replace(/_/g, " ") + (region ? " · " + (c.regiones[region] || region.replace(/_/g, " ")) : "")
    }
    readonly property var resultadosZona: {
        var q = c.raiz.normal(campoZona.text.trim())
        if (q === "" || c.zonas.length === 0) return []
        var ali = []
        c.alias.split("|").forEach(par => { var x = par.split("="); if (c.raiz.normal(x[0]).indexOf(q) >= 0) ali.push(x[1]) })
        var l = c.zonas.filter(z => {
            var texto = c.raiz.normal(z.id.replace(/_/g, " ") + " " + c.nombreZona(z.id) + " " + z.desfase)
            return texto.indexOf(q) >= 0 || ali.some(a => z.id.endsWith("/" + a))
        })
        // Primero las que empiezan por lo escrito
        l.sort((a, b) => (c.raiz.normal(a.ciudad).indexOf(q) === 0 ? 0 : 1) - (c.raiz.normal(b.ciudad).indexOf(q) === 0 ? 0 : 1))
        return l.slice(0, 8)
    }
    function ponerZona(z) {
        if (!c.estado || z.id === c.estado.zona) { c.buscandoZona = false; return }
        c.raiz.correrFecha(["zona", z.id], "Zona horaria: " + z.ciudad, { clave: "ext.zona", antes: c.estado.zona })
        c.buscandoZona = false
        campoZona.text = ""
        c.raiz.soltarFoco()
    }

    Etiqueta { s: c.raiz; tema: c.tema; texto: "Zona horaria" }
    Ancla {
        raiz: c.raiz
        opId: "fecha.zona"
        FilaSimple {
            raiz: c.raiz
            t: c.estado ? c.nombreZona(c.estado.zona) + "  (" + c.estado.desfase + ")" : "…"
            a: "Ahora: " + c.hora(c.ahora) + " · " + c.ahora.toLocaleDateString(Qt.locale("es_EC"), "dddd d 'de' MMMM")
            BotonTexto {
                tema: c.tema
                fuente: c.raiz.fuente
                texto: c.buscandoZona ? "Cancelar" : "Cambiar…"
                onClic: {
                    c.buscandoZona = !c.buscandoZona
                    if (c.buscandoZona) {
                        if (c.zonas.length === 0) pZonas.running = true
                        campoZona.forceActiveFocus()
                    } else { campoZona.text = ""; c.raiz.soltarFoco() }
                }
            }
        }
        Rectangle {
            visible: c.buscandoZona
            width: parent.width
            height: 34
            radius: 10
            color: c.alfa(c.tema.surfaceText, 0.07)
            border.width: 1
            border.color: campoZona.activeFocus ? c.tema.primary : c.alfa(c.tema.primary, 0.35)
            TextInput {
                id: campoZona
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                selectByMouse: true
                maximumLength: 60
                font.family: c.raiz.fuente
                font.pixelSize: 12
                color: c.tema.surfaceText
                selectionColor: c.tema.primary
                selectedTextColor: c.tema.primaryText
                onAccepted: if (c.resultadosZona.length > 0) c.ponerZona(c.resultadosZona[0])
                Keys.onEscapePressed: { c.buscandoZona = false; campoZona.text = ""; c.raiz.soltarFoco() }
            }
            Text {
                visible: campoZona.text === ""
                anchors.left: parent.left
                anchors.leftMargin: 12
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                text: "Ciudad o país: Madrid, Lima, Nueva York…"
                font.family: c.raiz.fuente
                font.pixelSize: 12
                color: c.alfa(c.tema.surfaceText, 0.45)
            }
        }
        Text {
            visible: c.buscandoZona && campoZona.text.trim() !== "" && c.resultadosZona.length === 0
            width: parent.width
            wrapMode: Text.Wrap
            text: c.zonas.length === 0 ? "Cargando zonas…" : "Ninguna zona coincide. Prueba con la ciudad grande más cercana."
            font.family: c.raiz.fuente
            font.pixelSize: 11
            color: c.alfa(c.tema.surfaceText, 0.62)
        }
        Repeater {
            model: c.buscandoZona ? c.resultadosZona : []
            delegate: Rectangle {
                id: filaZona
                required property var modelData
                width: parent.width
                height: 34
                radius: 10
                color: c.alfa(c.tema.primary, maZona.containsMouse ? 0.2 : 0.06)
                Text {
                    x: 12
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 24 - desf.width
                    elide: Text.ElideRight
                    text: c.nombreZona(filaZona.modelData.id)
                    font.family: c.raiz.fuente
                    font.pixelSize: 12
                    font.bold: !!c.estado && filaZona.modelData.id === c.estado.zona
                    color: c.tema.surfaceText
                }
                Text {
                    id: desf
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: filaZona.modelData.desfase
                    font.family: c.raiz.fuente
                    font.pixelSize: 11
                    color: c.alfa(c.tema.surfaceText, 0.62)
                }
                MouseArea {
                    id: maZona
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: c.ponerZona(filaZona.modelData)
                }
            }
        }
        Text {
            visible: c.buscandoZona
            width: parent.width
            wrapMode: Text.Wrap
            text: c.estado && c.estado.zonaSinClave ? "Se cambia al elegirla." : "Al elegir una se pedirá tu contraseña."
            font.family: c.raiz.fuente
            font.pixelSize: 10
            color: c.alfa(c.tema.surfaceText, 0.62)
        }
    }

    // ===== Hora automática =====
    Etiqueta { s: c.raiz; tema: c.tema; texto: "Hora" }
    Ancla {
        raiz: c.raiz
        opId: "fecha.automatica"
        FilaSimple {
            raiz: c.raiz
            t: "Poner en hora sola por internet"
            a: !c.estado ? "" : !c.estado.ntp ? "Apagada: la hora no se corrige sola."
                : c.estado.sincronizado ? "Sincronizada." : "Encendida, esperando a sincronizar (hace falta internet)."
            Interruptor {
                tema: c.tema
                visible: !c.estado || c.estado.puedeNtp
                activo: !!c.estado && c.estado.ntp
                ocupado: c.raiz.fechaOcupada || !c.estado
                onCambiado: v => c.raiz.correrFecha(["ntp", v ? "si" : "no"], v ? "Hora automática: encendida" : "Hora automática: apagada",
                                                    { clave: "ext.ntp", antes: c.estado.ntp })
            }
        }
        // A mano, solo con la automática apagada
        Item {
            visible: !!c.estado && !c.estado.ntp
            width: parent.width
            height: 34
            Rectangle {
                id: cajaHora
                anchors.left: parent.left
                anchors.right: botonHora.left
                anchors.rightMargin: 8
                height: 34
                radius: 10
                color: c.alfa(c.tema.surfaceText, 0.07)
                border.width: 1
                border.color: campoHora.activeFocus ? c.tema.primary : c.alfa(c.tema.primary, 0.35)
                TextInput {
                    id: campoHora
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    verticalAlignment: TextInput.AlignVCenter
                    clip: true
                    selectByMouse: true
                    maximumLength: 16
                    inputMask: "9999-99-99 99:99"
                    text: Qt.formatDateTime(new Date(), "yyyy-MM-dd HH:mm")
                    font.family: c.raiz.fuente
                    font.pixelSize: 12
                    color: c.tema.surfaceText
                    selectionColor: c.tema.primary
                    selectedTextColor: c.tema.primaryText
                    onAccepted: botonHora.clic()
                    Keys.onEscapePressed: c.raiz.soltarFoco()
                }
            }
            BotonTexto {
                id: botonHora
                anchors.right: parent.right
                tema: c.tema
                fuente: c.raiz.fuente
                texto: "Poner esta hora"
                onClic: {
                    c.esperandoHora = true
                    c.raiz.correrFecha(["hora", campoHora.text])
                    c.raiz.soltarFoco()
                }
            }
        }
        Text {
            visible: !!c.estado && !c.estado.ntp
            width: parent.width
            wrapMode: Text.Wrap
            text: "Año-mes-día y hora en 24 h. Se pedirá tu contraseña."
            font.family: c.raiz.fuente
            font.pixelSize: 10
            color: c.alfa(c.tema.surfaceText, 0.62)
        }
        Text {
            visible: !!c.estado && c.estado.rtcLocal
            width: parent.width
            wrapMode: Text.Wrap
            text: "El reloj interno del equipo guarda la hora local, no la universal. Es lo normal si también usas Windows en este equipo; si no, da igual."
            font.family: c.raiz.fuente
            font.pixelSize: 10
            color: c.alfa(c.tema.surfaceText, 0.5)
        }
    }

    // ===== Idioma =====
    readonly property var idiomas: [
        { v: "es_EC.UTF-8", t: "Español (Ecuador)" }, { v: "es_ES.UTF-8", t: "Español (España)" },
        { v: "es_MX.UTF-8", t: "Español (México)" }, { v: "en_US.UTF-8", t: "English (US)" },
        { v: "en_GB.UTF-8", t: "English (UK)" }, { v: "pt_BR.UTF-8", t: "Português (Brasil)" }
    ]
    function listaCon(actual) {
        var l = c.idiomas.slice()
        if (actual && !l.some(x => x.v === actual)) l.push({ v: actual, t: actual.replace(".UTF-8", "") })
        return l
    }
    function nombreIdioma(v) { var x = c.listaCon(v).find(i => i.v === v); return x ? x.t : v }
    property string borIdioma: ""
    property string borFormatos: ""
    property bool borradorTocado: false
    readonly property bool hayBorrador: !!c.estado && c.borIdioma !== "" && c.borFormatos !== ""
        && (c.borIdioma !== (c.estado.idioma || c.estado.sesionIdioma) || c.borFormatos !== (c.estado.formatos || c.estado.sesionFormatos))
    readonly property var faltan: !c.estado ? [] : [c.borIdioma, c.borFormatos].filter((x, i, a) => a.indexOf(x) === i && c.estado.generados.indexOf(x) < 0)
    readonly property bool pendienteSesion: !!c.estado && c.estado.idioma !== ""
        && (c.estado.idioma !== c.estado.sesionIdioma || c.estado.formatos !== c.estado.sesionFormatos)
    function ejemplo(loc) {
        var q = Qt.locale(loc.replace(".UTF-8", ""))
        return c.ahora.toLocaleDateString(q, Locale.LongFormat) + " · " + Number(1234.5).toLocaleCurrencyString(q)
    }

    Etiqueta { s: c.raiz; tema: c.tema; texto: "Idioma" }
    Ancla {
        raiz: c.raiz
        opId: "fecha.idioma"
        Text {
            width: parent.width
            wrapMode: Text.Wrap
            text: "Los menús de este escritorio siempre están en español. Esto cambia el idioma de las demás apps (Firefox, Dolphin…) y los avisos del sistema."
            font.family: c.raiz.fuente
            font.pixelSize: 11
            color: c.alfa(c.tema.surfaceText, 0.75)
        }
        Text {
            text: "Idioma de las apps"
            font.family: c.raiz.fuente
            font.pixelSize: 13
            color: c.tema.surfaceText
        }
        Flow {
            width: parent.width
            spacing: 6
            Repeater {
                model: c.listaCon(c.borIdioma)
                delegate: Chip {
                    required property var modelData
                    s: c.raiz; tema: c.tema
                    texto: modelData.t
                    elegido: c.borIdioma === modelData.v
                    onClic: { c.borIdioma = modelData.v; c.borradorTocado = true }
                }
            }
        }
        Text {
            text: "Formatos de fecha, moneda y medidas"
            font.family: c.raiz.fuente
            font.pixelSize: 13
            color: c.tema.surfaceText
        }
        Flow {
            width: parent.width
            spacing: 6
            Repeater {
                model: c.listaCon(c.borFormatos)
                delegate: Chip {
                    required property var modelData
                    s: c.raiz; tema: c.tema
                    texto: modelData.t
                    elegido: c.borFormatos === modelData.v
                    onClic: { c.borFormatos = modelData.v; c.borradorTocado = true }
                }
            }
        }
        Text {
            visible: c.borFormatos !== ""
            width: parent.width
            wrapMode: Text.Wrap
            text: "Ejemplo: " + c.ejemplo(c.borFormatos)
            font.family: c.raiz.fuente
            font.pixelSize: 10
            color: c.alfa(c.tema.surfaceText, 0.62)
        }
        Text {
            visible: c.hayBorrador
            width: parent.width
            wrapMode: Text.Wrap
            text: (c.faltan.length ? "Primero hay que preparar los idiomas de esta lista (tarda unos segundos). Se pedirá tu contraseña solo esta vez. " : "")
                + "Se verá al cerrar sesión y volver a entrar. Los números seguirán con punto decimal en los programas de terminal."
            font.family: c.raiz.fuente
            font.pixelSize: 10
            color: c.alfa(c.tema.surfaceText, 0.62)
        }
        Row {
            visible: c.hayBorrador
            spacing: 8
            BotonTexto {
                tema: c.tema
                fuente: c.raiz.fuente
                lleno: true
                texto: c.raiz.fechaOcupada ? (c.faltan.length ? "Preparando idioma…" : "Aplicando…") : "Aplicar idioma"
                onClic: {
                    if (c.raiz.fechaOcupada) return
                    var antes = { idioma: c.estado.idioma || c.estado.sesionIdioma, formatos: c.estado.formatos || c.estado.sesionFormatos,
                                  usuario: c.estado.porUsuario }
                    c.raiz.correrFecha(["idioma", c.borIdioma, c.borFormatos], "Idioma: " + c.nombreIdioma(c.borIdioma)
                                       + (c.borFormatos !== c.borIdioma ? " · formatos " + c.nombreIdioma(c.borFormatos) : ""),
                                       { clave: "ext.idioma", antes: antes })
                }
            }
            BotonTexto {
                tema: c.tema
                fuente: c.raiz.fuente
                texto: "Descartar"
                onClic: { c.borradorTocado = false; c.borIdioma = c.estado.idioma || c.estado.sesionIdioma; c.borFormatos = c.estado.formatos || c.estado.sesionFormatos }
            }
        }
        Text {
            visible: c.pendienteSesion && !c.hayBorrador
            width: parent.width
            wrapMode: Text.Wrap
            text: "Guardado: " + c.nombreIdioma(c.estado ? c.estado.idioma : "") + ". Se verá al cerrar sesión y volver a entrar."
            font.family: c.raiz.fuente
            font.pixelSize: 11
            font.bold: true
            color: c.tema.primary
        }
        // Volver al del sistema (/etc/locale.conf): borra ~/.config/locale.conf
        FilaSimple {
            visible: !!c.estado && c.estado.porUsuario && !c.hayBorrador
            raiz: c.raiz
            t: "Idioma del sistema"
            a: c.estado ? "Es " + c.nombreIdioma(c.estado.sistemaIdioma) + ". Lo usan también la pantalla de inicio de sesión y las consolas." : ""
            BotonTexto {
                tema: c.tema
                fuente: c.raiz.fuente
                texto: "Usar el del sistema"
                onClic: {
                    if (c.raiz.fechaOcupada) return
                    c.raiz.correrFecha(["idioma-sistema"], "Idioma: el del sistema",
                                       { clave: "ext.idioma", antes: { idioma: c.estado.idioma, formatos: c.estado.formatos, usuario: true } })
                }
            }
        }
    }
}
