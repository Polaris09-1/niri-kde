import QtQuick

// Todo lo que muestra la app: secciones y opciones. Cada opción se declara una sola vez;
// de aquí salen la pantalla, el buscador y "Restablecer". Una sección nueva solo añade filas.
//
// Tipos de opción: interruptor · deslizador (min, max, paso, unidad) · elegir (lista de {v, t}) ·
// texto (ejemplo) · libre (la pinta la propia sección; aquí solo está para que el buscador la encuentre).
// Las claves "niri." e "infinito." se escriben en ~/.config/niri/ajustes.kdl; las demás, en ajustes.json.
QtObject {
    readonly property var secciones: [
        { id: "apariencia", t: "Apariencia", ic: 0xF03D8, d: "Colores del escritorio, aspecto de las ventanas, cursor y animaciones.",
          restablece: "Vuelve a los colores, ventanas, cursor y animaciones de fábrica. No cambia el fondo." },
        { id: "barra", t: "Barra y píldoras", ic: 0xF056E, d: "Qué se ve en la barra superior y cómo se comporta." },
        { id: "dock", t: "Dock y escritorio", ic: 0xF10A9, d: "Tamaño y ola del dock, sus apps fijadas y el escritorio. Se aplica al instante.",
          restablece: "Vuelve al dock y al escritorio de fábrica. No cambia las apps fijadas ni el diseño del escritorio." },
        { id: "pantalla", t: "Pantalla", ic: 0xF0379, d: "Cada cambio de monitor se prueba y vuelve solo si no lo confirmas.",
          restablece: "Quita lo elegido aquí para cada monitor. No cambia el brillo ni la luz nocturna." },
        { id: "sonido", t: "Sonido", ic: 0xF057E, d: "Salida, entrada y volumen de cada aplicación.", propia: true,
          restablece: "Pone todas las aplicaciones al 100 % y sin silenciar. No cambia la salida ni la entrada." },
        { id: "red", t: "Red y Bluetooth", ic: 0xF05A9, d: "Conexiones, redes guardadas y dispositivos.", sinRestablecer: true },
        { id: "energia", t: "Energía y bloqueo", ic: 0xF0079, d: "Modos de energía, batería y cuándo se bloquea o suspende.",
          restablece: "Vuelve a los tiempos de fábrica. No cambia el modo de energía, el límite de carga ni la cafeína." },
        { id: "entrada", t: "Teclado, mouse y touchpad", ic: 0xF030C, d: "Se aplica al instante. niri comprueba cada cambio antes de usarlo." },
        { id: "atajos", t: "Atajos", ic: 0xF0633, d: "Todos los atajos de teclado y los tuyos propios. niri comprueba cada cambio antes de usarlo.",
          restablece: "Borra tus atajos propios. Los del escritorio no cambian." },
        { id: "avisos", t: "Notificaciones", ic: 0xF009A, d: "Se aplica al instante. Los avisos siempre quedan en el historial de la campana." },
        { id: "apps", t: "Aplicaciones", ic: 0xF003B, d: "Con qué se abre cada tipo de archivo y qué apps arrancan al iniciar sesión.", sinRestablecer: true },
        { id: "terminal", t: "Terminal", ic: 0xF018D, d: "Letra, transparencia y cursor de la terminal, y lo que muestra al abrirla. Las terminales abiertas cambian al instante.",
          restablece: "Vuelve a la letra, la transparencia, el cursor y el prompt de fábrica." },
        { id: "fecha", t: "Fecha, hora e idioma", ic: 0xF0150, d: "Zona horaria, hora automática, idioma de las apps y cómo se ve la hora en la barra.",
          restablece: "Vuelve al formato de la hora y del calendario de fábrica. No cambia la zona horaria, la hora ni el idioma." },
        { id: "acerca", t: "Acerca de", ic: 0xF02FC, d: "Tu equipo y las versiones del escritorio.", sinRestablecer: true }
    ]

    readonly property var opciones: [
        // ---------- Teclado, mouse y touchpad ----------
        // Luz del teclado: la pinta SeccionEntrada.qml ("propia": fuera de los grupos generados); efectosFuera → teclado-rgb.py.
        // Valores de fábrica también en FABRICA de ~/.local/bin/teclado-rgb.py.
        { id: "teclado.luz.modo", s: "entrada", g: "Luz del teclado", tipo: "elegir", def: "fondo", propia: true, t: "Color de la luz",
          lista: [{ v: "fondo", t: "Seguir el fondo" }, { v: "fijo", t: "Color fijo" }, { v: "apagada", t: "Apagada" }],
          p: "rgb retroiluminacion teclas aura led color fondo matugen apagar" },
        { id: "teclado.luz.color", s: "entrada", g: "Luz del teclado", tipo: "libre", def: "#ff5ad2", propia: true, t: "Color fijo del teclado",
          p: "rgb retroiluminacion teclas led color" },
        { id: "teclado.luz.efecto", s: "entrada", g: "Luz del teclado", tipo: "elegir", def: "fijo", propia: true, t: "Efecto",
          lista: [{ v: "fijo", t: "Fija" }, { v: "respirar", t: "Respiración" }], p: "rgb respirar breathing animacion teclado luz" },
        { id: "teclado.luz.velocidad", s: "entrada", g: "Luz del teclado", tipo: "elegir", def: 1, propia: true, t: "Velocidad",
          lista: [{ v: 0, t: "Lenta" }, { v: 1, t: "Normal" }, { v: 2, t: "Rápida" }], p: "rgb respirar teclado luz" },
        { id: "teclado.luz.brillo", s: "entrada", tipo: "libre", t: "Brillo del teclado", p: "rgb retroiluminacion teclas luz intensidad" },
        // Idiomas del teclado: los pinta Idiomas.qml (dentro de SeccionEntrada). Reemplaza a la vieja "Distribución" (niri.kb.layout).
        { id: "niri.kb.idiomas", s: "entrada", tipo: "libre", def: ["us", "latam"], t: "Idiomas del teclado",
          p: "idioma layout distribucion xkb teclado español latino ingles añadir cambiar" },
        // Rueda del X66 (la pinta RuedaAjustes.qml; los modos y círculos están en osd/rueda-circulos.js)
        { id: "rueda.modos", s: "entrada", tipo: "libre", def: ["volumen", "brillo", "espacios", "columnas", "multimedia", "zoom"], t: "Rueda del teclado",
          p: "rueda perilla knob x66 volumen menu circular modos doble pulsacion" },
        { id: "rueda.appsApagadas", s: "entrada", tipo: "libre", def: [], t: "Círculos de la rueda por app", p: "rueda krita gimp navegador atajos" },
        { id: "rueda.ocultos", s: "entrada", tipo: "libre", def: [], t: "Opciones del menú circular", p: "rueda quitar ocultar" },
        { id: "niri.kb.altgr", s: "entrada", g: "Teclado", tipo: "elegir", def: "ralt", t: "Tecla para caracteres especiales (AltGr)",
          a: "La que da @ # ~ { } en Español. Útil en teclados sin AltGr (Mod+; escribe ñ).",
          lista: [{ v: "ralt", t: "Alt derecho" }, { v: "caps", t: "Bloq Mayús" }, { v: "menu", t: "Menú" }, { v: "rctrl", t: "Ctrl derecho" }],
          p: "altgr tercer nivel arroba simbolos lv3" },
        { id: "niri.kb.options", s: "entrada", g: "Teclado", tipo: "texto", def: "", t: "Opciones de teclado",
          a: "Opciones XKB. Por ejemplo, grp:win_space_toggle cambia de distribución.", ejemplo: "ninguna",
          p: "xkb compose ctrl nocaps" },
        { id: "niri.kb.delay", s: "entrada", g: "Teclado", tipo: "deslizador", def: 600, min: 150, max: 1000, paso: 10, unidad: " ms",
          t: "Espera antes de repetir", a: "Tiempo manteniendo una tecla hasta que empieza a repetirse.", p: "repeticion retardo delay tecla" },
        { id: "niri.kb.rate", s: "entrada", g: "Teclado", tipo: "deslizador", def: 25, min: 5, max: 60, paso: 1, unidad: " /s",
          t: "Velocidad de repetición", a: "Cuántas veces por segundo se repite la tecla.", p: "repeticion rate tecla" },
        { id: "niri.kb.numlock", s: "entrada", g: "Teclado", tipo: "interruptor", def: true, t: "Bloq Num al iniciar", p: "numlock numerico" },

        { id: "niri.tp.tap", s: "entrada", g: "Touchpad", tipo: "interruptor", def: true, t: "Tocar para hacer clic", p: "tap clic toque" },
        { id: "niri.tp.natural", s: "entrada", g: "Touchpad", tipo: "interruptor", def: true, t: "Desplazamiento natural",
          a: "El contenido sigue a los dedos.", p: "scroll natural invertido" },
        { id: "niri.tp.speed", s: "entrada", g: "Touchpad", tipo: "deslizador", def: 0, min: -1, max: 1, paso: 0.05, t: "Velocidad del cursor", p: "aceleracion accel sensibilidad" },
        { id: "niri.tp.scroll", s: "entrada", g: "Touchpad", tipo: "deslizador", def: 1, min: 0.1, max: 3, paso: 0.1, unidad: " ×", t: "Velocidad de desplazamiento", p: "scroll factor" },
        { id: "avisos.pantallaCompleta", s: "avisos", g: "Pantalla completa", tipo: "elegir", def: "campanita", t: "Avisos normales",
          lista: [{ v: "campanita", t: "Campanita discreta" }, { v: "silencio", t: "Silencio total" }, { v: "completo", t: "Aviso completo" }],
          p: "pantalla completa notificaciones avisos silencio campanita video" },
        { id: "avisos.puntoAcceso", s: "avisos", g: "Punto de acceso", tipo: "interruptor", def: true, t: "Avisar cuando un dispositivo se conecta o se desconecta",
          p: "hotspot punto de acceso dispositivo conectado desconectado notificaciones" },
        { id: "niri.tp.perfil", s: "entrada", g: "Touchpad", tipo: "elegir", def: "adaptive", t: "Aceleración",
          lista: [{ v: "adaptive", t: "Adaptable" }, { v: "flat", t: "Plana" }], p: "perfil profile accel" },
        { id: "niri.tp.dwt", s: "entrada", g: "Touchpad", tipo: "interruptor", def: false, t: "Desactivar mientras escribes", p: "dwt palma" },
        { id: "niri.tp.externo", s: "entrada", g: "Touchpad", tipo: "interruptor", def: false, t: "Desactivar con un mouse conectado", p: "externo usb" },

        { id: "niri.mouse.speed", s: "entrada", g: "Mouse", tipo: "deslizador", def: 0, min: -1, max: 1, paso: 0.05, t: "Velocidad del cursor", p: "aceleracion accel sensibilidad raton" },
        { id: "niri.mouse.natural", s: "entrada", g: "Mouse", tipo: "interruptor", def: false, t: "Desplazamiento natural", p: "scroll rueda invertido raton" },
        { id: "niri.mouse.scroll", s: "entrada", g: "Mouse", tipo: "deslizador", def: 1, min: 0.1, max: 3, paso: 0.1, unidad: " ×", t: "Velocidad de la rueda", p: "scroll factor raton" },
        { id: "niri.mouse.perfil", s: "entrada", g: "Mouse", tipo: "elegir", def: "adaptive", t: "Aceleración",
          lista: [{ v: "adaptive", t: "Adaptable" }, { v: "flat", t: "Plana" }], p: "perfil profile accel raton" },
        { id: "niri.mouse.zurdo", s: "entrada", g: "Mouse", tipo: "interruptor", def: false, t: "Botones para zurdos", p: "izquierda left handed raton" },

        { id: "infinito.workspaces", s: "entrada", g: "Modo infinito", tipo: "interruptor", def: true, t: "Workspaces en ciclo",
          a: "Super+U/I, Super+rueda y Super + dos dedos dan la vuelta. El escritorio vacío es una parada.", p: "circular vuelta" },
        { id: "infinito.columnas", s: "entrada", g: "Modo infinito", tipo: "interruptor", def: true, t: "Columnas y ventanas en ciclo",
          a: "Super+flechas dan la vuelta entre columnas y dentro de la columna.", p: "circular vuelta" },

        // ---------- Apariencia ----------
        // Colores: los pinta SeccionApariencia.qml (vista previa + Aplicar). Llevan "def", así que Restablecer los incluye.
        { id: "colores.modo", s: "apariencia", tipo: "libre", def: "dark", t: "Modo oscuro o claro", p: "tema oscuro claro dark light noche colores" },
        { id: "colores.esquema", s: "apariencia", tipo: "libre", def: "scheme-fidelity", t: "Estilo de colores",
          p: "esquema paleta matugen fiel tonal expresivo vibrante neutro monocromo arcoiris colores" },
        { id: "colores.contraste", s: "apariencia", tipo: "libre", def: 0, t: "Contraste de los colores", p: "accesibilidad legible colores" },

        { id: "niri.ap.gaps", s: "apariencia", g: "Ventanas", tipo: "deslizador", def: 16, min: 0, max: 40, paso: 2, unidad: " px", cero: "Pegadas",
          t: "Separación entre ventanas", p: "gaps huecos espacio margen" },
        { id: "niri.ap.radio", s: "apariencia", g: "Ventanas", tipo: "deslizador", def: 12, min: 0, max: 24, paso: 1, unidad: " px", cero: "Rectas",
          t: "Esquinas redondeadas", p: "radio bordes redondos corner" },
        { id: "niri.ap.foco", s: "apariencia", g: "Ventanas", tipo: "deslizador", def: 3, min: 0, max: 8, paso: 1, unidad: " px", cero: "Sin borde",
          t: "Borde de la ventana activa", a: "Del color principal del fondo.", p: "focus ring anillo foco resaltar" },
        { id: "niri.ap.sombra", s: "apariencia", g: "Ventanas", tipo: "elegir", def: "normal", t: "Sombra",
          lista: [{ v: "no", t: "Sin sombra" }, { v: "suave", t: "Suave" }, { v: "normal", t: "Normal" }, { v: "marcada", t: "Marcada" }],
          p: "shadow sombras profundidad" },
        { id: "niri.ap.blur", s: "apariencia", g: "Ventanas", tipo: "interruptor", def: true, t: "Vidrio esmerilado",
          a: "Difumina lo que hay detrás de las ventanas transparentes, como la terminal. Apagado gasta menos GPU.", p: "blur desenfoque transparencia" },

        { id: "niri.ap.cursor", s: "apariencia", g: "Cursor", tipo: "elegir", def: "Adwaita", t: "Tema del cursor",
          a: "Las apps que ya estaban abiertas lo toman al volver a abrirlas.",
          lista: [{ v: "Adwaita", t: "Adwaita" }, { v: "capitaine-cursors", t: "Capitaine" }, { v: "capitaine-cursors-light", t: "Capitaine blanco" }],
          p: "puntero raton mouse flecha xcursor" },
        { id: "niri.ap.cursorTam", s: "apariencia", g: "Cursor", tipo: "elegir", def: 24, t: "Tamaño del cursor",
          lista: [{ v: 24, t: "Normal" }, { v: 32, t: "Grande" }, { v: 48, t: "Muy grande" }], p: "puntero raton grande accesibilidad" },

        { id: "niri.ap.anim", s: "apariencia", g: "Animaciones", tipo: "elegir", def: "normal", t: "Velocidad",
          a: "Abrir y cerrar ventanas, cambiar de workspace y la vista general.",
          lista: [{ v: "rapidas", t: "Rápidas" }, { v: "normal", t: "Normales" }, { v: "lentas", t: "Lentas" }, { v: "no", t: "Sin animaciones" }],
          p: "animacion movimiento efectos lento rapido reducir" },

        // ---------- Dock y escritorio ----------
        { id: "dock.fijadas", s: "dock", tipo: "libre", t: "Apps fijadas en el dock", p: "anclar quitar ordenar favoritos accesos" },
        { id: "escritorio.personalizar", s: "dock", tipo: "libre", t: "Personalizar escritorio", p: "widgets reloj iconos editar mover" },
        { id: "escritorio.cambiarFondo", s: "dock", tipo: "libre", t: "Cambiar fondo", p: "fondo pantalla wallpaper galeria imagen video" },
        { id: "dock.tamano", s: "dock", g: "Dock", tipo: "deslizador", def: 26, min: 18, max: 48, paso: 2, unidad: " px", t: "Tamaño de los iconos", p: "grande pequeño" },
        { id: "dock.separacion", s: "dock", g: "Dock", tipo: "deslizador", def: 8, min: 0, max: 20, paso: 1, unidad: " px", t: "Separación entre iconos", p: "espacio" },
        { id: "dock.aumento", s: "dock", g: "Dock", tipo: "deslizador", def: 90, min: 0, max: 150, paso: 10, unidad: " %", cero: "Sin ola",
          t: "Cuánto crecen al pasar el cursor", p: "ola zoom aumento magnificacion" },
        { id: "dock.alcance", s: "dock", g: "Dock", tipo: "deslizador", def: 45, min: 20, max: 100, paso: 5, unidad: " px", t: "Ancho de la ola",
          a: "Cuántos iconos vecinos crecen a la vez.", p: "ola zoom" },
        { id: "dock.esperaOcultar", s: "dock", g: "Dock", tipo: "deslizador", def: 400, min: 0, max: 2000, paso: 50, unidad: " ms", cero: "Al instante",
          t: "Esperar antes de esconderse", p: "ocultar auto tiempo" },
        { id: "dock.ocultar", s: "dock", g: "Dock", tipo: "interruptor", def: true, t: "Ocultar automáticamente", a: "Apagado: siempre a la vista y las ventanas no quedan debajo.", p: "esconder fijo siempre visible autohide" },
        { id: "dock.miniaturas", s: "dock", g: "Miniaturas", tipo: "elegir", def: "pasar", t: "Miniaturas de las ventanas",
          a: "Una imagen de cada ventana de la app, con su título y su espacio de trabajo.",
          lista: [{ v: "pasar", t: "Al pasar el cursor" }, { v: "clic", t: "Al hacer clic" }, { v: "no", t: "Desactivadas" }], p: "vista previa ventanas preview" },
        { id: "dock.tamanoMini", s: "dock", g: "Miniaturas", tipo: "deslizador", def: 220, min: 140, max: 360, paso: 20, unidad: " px", t: "Tamaño de las miniaturas", p: "vista previa ancho" },
        { id: "dock.velo", s: "dock", g: "Dock", tipo: "interruptor", def: true, t: "Oscurecer la pantalla al mostrarlo", p: "velo sombra fondo oscuro" },
        { id: "escritorio.iconos", s: "dock", g: "Escritorio", tipo: "interruptor", def: true, t: "Mostrar los archivos del escritorio",
          a: "Iconos y grupos de la carpeta Desktop. Ocultos conservan su sitio y se ven al personalizar.", p: "iconos desktop archivos carpeta" },
        { id: "escritorio.blur", s: "dock", g: "Escritorio", tipo: "interruptor", def: true, t: "Vidrio esmerilado en los widgets",
          a: "Difumina el fondo detrás de las tarjetas. Con fondo de vídeo gasta algo más de GPU.", p: "blur desenfoque tarjetas widgets" },

        // ---------- Atajos (los pinta SeccionAtajos.qml) ----------
        // niri.atajos: [{ tecla, tipo: "app"|"cmd", app, nombre, cmd }] → bloque binds de ajustes.kdl
        { id: "niri.atajos", s: "atajos", tipo: "libre", def: [], t: "Tus atajos", p: "propio nuevo crear tecla combinacion abrir app comando personalizado" },
        { id: "atajos.lista", s: "atajos", tipo: "libre", t: "Todos los atajos", p: "teclas combinaciones super lista ayuda chuleta" },

        // ---------- Aplicaciones (las pinta SeccionApps.qml) ----------
        { id: "apps.predeterminadas", s: "apps", tipo: "libre", t: "Aplicaciones predeterminadas",
          p: "abrir con navegador archivos imagenes video musica pdf texto correo mime por defecto" },
        { id: "apps.inicio", s: "apps", tipo: "libre", t: "Apps al iniciar sesión", p: "autostart arranque inicio automatico" },

        // ---------- Barra y píldoras ----------
        { id: "barra.islaIzq", s: "barra", g: "Islas", tipo: "interruptor", def: true, t: "Isla de workspaces", a: "Workspaces y ventana activa, a la izquierda.", p: "izquierda" },
        { id: "barra.titulo", s: "barra", g: "Islas", tipo: "interruptor", def: true, t: "Ventana activa", a: "Icono y título de la ventana con el foco.", p: "titulo" },
        { id: "barra.fecha", s: "barra", g: "Islas", tipo: "interruptor", def: true, t: "Fecha junto a la hora", p: "dia reloj" },
        { id: "barra.campana", s: "barra", g: "Islas", tipo: "interruptor", def: true, t: "Campanita de avisos", p: "notificaciones" },
        { id: "barra.bandeja", s: "barra", g: "Islas", tipo: "interruptor", def: true, t: "Bandeja del sistema", p: "tray iconos" },

        { id: "barra.musica", s: "barra", g: "Píldoras", tipo: "interruptor", def: true, t: "Píldora de música", a: "Aparece junto a la hora cuando algo suena.", p: "reproduciendo ondas cancion" },
        { id: "musica.ondasReales", s: "barra", g: "Píldoras", tipo: "interruptor", def: true, t: "Ondas con el sonido real", a: "Apagado: una animación simulada.", p: "cava musica" },
        { id: "musica.esperaOcultar", s: "barra", g: "Píldoras", tipo: "deslizador", def: 10, min: 3, max: 60, paso: 1, unidad: " s", t: "Ocultar la música tras pausar", p: "pausa tiempo" },
        { id: "barra.cafeina", s: "barra", g: "Píldoras", tipo: "interruptor", def: true, t: "Taza de cafeína", a: "Se ve mientras «Mantener despierto» está encendido.", p: "despierto" },
        { id: "barra.idioma", s: "barra", g: "Píldoras", tipo: "interruptor", def: true, t: "Idioma del teclado", a: "Solo con dos o más idiomas. Clic: el siguiente.", p: "teclado distribucion en es" },
        { id: "barra.dispositivos", s: "barra", g: "Píldoras", tipo: "interruptor", def: true, t: "Batería de dispositivos",
          a: "Mouse, teclado, audífonos… con su %. Se esconde si ninguno informa batería.", p: "bluetooth mouse teclado audifonos bateria" },
        { id: "barra.dispBajo", s: "barra", g: "Píldoras", tipo: "deslizador", def: 15, min: 5, max: 40, paso: 1, unidad: " %",
          t: "Batería baja de un dispositivo", a: "Por debajo sale en su propia burbuja; vuelve a la normal al cargar o 5 % más arriba.", p: "umbral dispositivos" },
        { id: "barra.dispCritico", s: "barra", g: "Píldoras", tipo: "deslizador", def: 5, min: 1, max: 20, paso: 1, unidad: " %",
          t: "Batería crítica de un dispositivo", a: "Parpadea suave y avisa una sola vez.", p: "umbral dispositivos aviso" },
        { id: "barra.iconoWifi", s: "barra", g: "Píldoras", tipo: "interruptor", def: true, t: "Wi-Fi en la píldora de estado", p: "red icono" },
        { id: "barra.iconoVolumen", s: "barra", g: "Píldoras", tipo: "interruptor", def: true, t: "Volumen en la píldora de estado", p: "sonido icono" },
        { id: "barra.iconoBateria", s: "barra", g: "Píldoras", tipo: "interruptor", def: true, t: "Batería en la píldora de estado", p: "energia icono" },
        { id: "barra.iconoActualizaciones", s: "barra", g: "Píldoras", tipo: "interruptor", def: true, t: "Actualizaciones en la píldora de estado",
          a: "Cuántas hay, el porcentaje mientras se instalan y ↻ cuando hay que reiniciar.", p: "pacman update paquetes sistema reiniciar icono" },
        { id: "barra.iconoUsb", s: "barra", g: "Píldoras", tipo: "interruptor", def: true, t: "Memorias USB en la píldora de estado",
          a: "Se ve mientras hay una memoria o disco externo abierto; desde Sistema se expulsa.", p: "usb disco externo pendrive expulsar almacenamiento icono" },

        { id: "barra.esconderPC", s: "barra", g: "Pantalla completa", tipo: "interruptor", def: true, t: "Esconder la barra", a: "Baja al acercar el mouse al borde de arriba.", p: "ocultar fullscreen" },
        { id: "barra.altoSensor", s: "barra", g: "Pantalla completa", tipo: "deslizador", def: 3, min: 1, max: 12, paso: 1, unidad: " px", t: "Alto de la zona que la hace bajar", p: "sensor borde" },

        { id: "panel.wifi", s: "barra", g: "Panel rápido", tipo: "interruptor", def: true, t: "Mosaico de Wi-Fi", a: "En el panel de la batería. Clic derecho en un mosaico abre sus ajustes.", p: "mosaicos panel estado red" },
        { id: "panel.bluetooth", s: "barra", g: "Panel rápido", tipo: "interruptor", def: true, t: "Mosaico de Bluetooth", p: "mosaicos panel estado" },
        { id: "panel.nocturna", s: "barra", g: "Panel rápido", tipo: "interruptor", def: true, t: "Mosaico de luz nocturna", p: "mosaicos panel estado" },
        { id: "panel.limite", s: "barra", g: "Panel rápido", tipo: "interruptor", def: true, t: "Mosaico del límite de carga", p: "mosaicos panel estado bateria 80" },
        { id: "panel.cafeina", s: "barra", g: "Panel rápido", tipo: "interruptor", def: true, t: "Mosaico de «Mantener despierto»", p: "mosaicos panel estado cafeina" },
        { id: "panel.perfiles", s: "barra", g: "Panel rápido", tipo: "interruptor", def: true, t: "Modos de energía", a: "Ahorro, Equilibrado y Rendimiento.", p: "panel estado perfil" },
        { id: "panel.sistema", s: "barra", g: "Panel rápido", tipo: "interruptor", def: true, t: "CPU, RAM y temperatura", p: "panel estado monitor" },
        { id: "barra.abrirAlPasar", s: "barra", g: "Paneles", tipo: "interruptor", def: true, t: "Abrir al pasar el cursor", a: "Hora, campanita y píldora de estado.", p: "hover" },
        { id: "barra.esperaAbrir", s: "barra", g: "Paneles", tipo: "deslizador", def: 60, min: 0, max: 500, paso: 10, unidad: " ms", t: "Espera para abrir", p: "tiempo retardo hover" },
        { id: "barra.esperaCerrar", s: "barra", g: "Paneles", tipo: "deslizador", def: 150, min: 0, max: 1000, paso: 10, unidad: " ms", t: "Espera para cerrar", p: "tiempo retardo hover" },

        // ---------- Energía: tiempos (el resto lo pinta SeccionEnergia.qml) ----------
        { id: "energia.perfil", s: "energia", tipo: "libre", t: "Modo de energía", p: "ahorro equilibrado rendimiento perfil" },
        { id: "energia.limite", s: "energia", tipo: "libre", t: "Límite de carga de la batería", p: "80 salud bateria upower" },
        { id: "energia.cafeina", s: "energia", tipo: "libre", t: "Mantener despierto", p: "cafeina suspender" },
        { id: "energia.bloquearMin", s: "energia", g: "Inactividad", tipo: "deslizador", def: 10, min: 0, max: 120, paso: 1, unidad: " min", cero: "Nunca",
          t: "Bloquear tras", a: "Sin usar el equipo y sin que nada se reproduzca.", p: "bloqueo inactividad tiempo pantalla" },
        { id: "energia.atenuarSeg", s: "energia", g: "Inactividad", tipo: "deslizador", def: 30, min: 0, max: 120, paso: 5, unidad: " s", cero: "No",
          t: "Oscurecer antes de bloquear", a: "Cualquier tecla o movimiento lo cancela.", p: "atenuar aviso" },
        { id: "energia.modoPantalla", s: "energia", g: "Inactividad", tipo: "elegir", def: "bloqueo",
          t: "Apagado de pantalla", a: "Solo afecta a las pantallas de este equipo. El bloqueo y la suspensión siguen sus propios horarios.",
          lista: [{ v: "bloqueo", t: "Tras bloquear" }, { v: "inactividad", t: "Por inactividad" }, { v: "nunca", t: "Siempre encendida" }],
          p: "monitor nunca apagar mantener encendida dpms" },
        { id: "energia.pantallaMin", s: "energia", g: "Inactividad", tipo: "deslizador", def: 15, min: 1, max: 240, paso: 1, unidad: " min",
          t: "Tiempo sin actividad", a: "En «Por inactividad», desde el último uso. Respeta Cafeína y la reproducción multimedia.", p: "apagar pantalla minutos" },
        { id: "energia.apagarSeg", s: "energia", g: "Inactividad", tipo: "deslizador", def: 30, min: 0, max: 600, paso: 10, unidad: " s", cero: "Nunca",
          t: "Espera tras el bloqueo", a: "Solo para «Tras bloquear».", p: "monitor dpms" },
        { id: "energia.suspenderMin", s: "energia", g: "Inactividad", tipo: "deslizador", def: 30, min: 0, max: 240, paso: 5, unidad: " min", cero: "Nunca",
          t: "Suspender con batería tras", a: "Enchufado no se suspende solo.", p: "dormir reposo" },

        // ---------- Pantalla (la pinta SeccionPantalla.qml) ----------
        { id: "pantalla.uso", s: "pantalla", tipo: "libre", t: "Uso de los monitores", p: "extender reflejar espejo duplicar proyector" },
        { id: "pantalla.orden", s: "pantalla", tipo: "libre", t: "Ordenar monitores", p: "arrastrar posicion izquierda derecha arriba externo hdmi displayport usb" },
        { id: "pantalla.monitores", s: "pantalla", tipo: "libre", t: "Resolución, frecuencia y escala", p: "monitor salida orientacion rotacion girar hz vrr hdmi principal activar desactivar" },
        { id: "pantalla.brillo", s: "pantalla", tipo: "libre", t: "Brillo", p: "luz pantalla" },
        { id: "pantalla.luz", s: "pantalla", tipo: "libre", t: "Luz nocturna", p: "calidez noche ubicacion sol wlsunset" },

        // ---------- Red y Bluetooth (la pinta SeccionRed.qml) ----------
        { id: "red.wifi", s: "red", tipo: "libre", t: "Wi-Fi", p: "redes conectar contraseña" },
        { id: "red.actual", s: "red", tipo: "libre", t: "Conexión activa", p: "ip dns puerta enlace" },
        { id: "red.guardadas", s: "red", tipo: "libre", t: "Redes guardadas", p: "olvidar conectar sola autoconectar contraseña qr compartir" },
        { id: "red.puntoAcceso", s: "red", tipo: "libre", t: "Punto de acceso", p: "hotspot compartir internet anclaje zona wifi qr" },
        { id: "red.oculta", s: "red", tipo: "libre", t: "Conectar a una red oculta", p: "wifi ssid" },
        { id: "red.avanzado", s: "red", tipo: "libre", t: "VPN, IP fija y proxy", p: "avanzado editor conexiones" },
        { id: "bt.activo", s: "red", tipo: "libre", t: "Bluetooth", p: "emparejar visible" },
        { id: "bt.dispositivos", s: "red", tipo: "libre", t: "Dispositivos Bluetooth", p: "audifonos confianza olvidar bateria" },

        // ---------- Terminal (ajustes-terminal.py → alacritty/ajustes.toml y bash/ajustes.sh) ----------
        // Los valores de fábrica también están en ~/.config/alacritty/base.toml y en ajustes-terminal.py (FABRICA)
        { id: "terminal.fuente", s: "terminal", tipo: "libre", def: "JetBrainsMono Nerd Font", t: "Tipo de letra de la terminal",
          p: "fuente font letra alacritty monoespaciada nerd" },
        { id: "terminal.abrir", s: "terminal", tipo: "libre", t: "Abrir una terminal", p: "alacritty consola probar" },
        { id: "terminal.tamano", s: "terminal", g: "Ventana", tipo: "deslizador", def: 11, min: 8, max: 20, paso: 0.5, unidad: " pt",
          t: "Tamaño de la letra", a: "En una sola ventana: Ctrl + = agranda, Ctrl + − achica y Ctrl + 0 vuelve a este tamaño.", p: "fuente grande pequeño zoom alacritty" },
        { id: "terminal.opacidad", s: "terminal", g: "Ventana", tipo: "deslizador", def: 85, min: 40, max: 100, paso: 5, unidad: " %",
          t: "Opacidad del fondo", a: "100 % = opaca. Con «Vidrio esmerilado» (Apariencia) lo de detrás se ve difuminado.",
          p: "transparencia transparente alacritty fondo" },
        { id: "terminal.margen", s: "terminal", g: "Ventana", tipo: "deslizador", def: 12, min: 0, max: 32, paso: 2, unidad: " px", cero: "Sin margen",
          t: "Margen alrededor del texto", p: "padding borde espacio alacritty" },
        { id: "terminal.historial", s: "terminal", g: "Ventana", tipo: "elegir", def: 10000, t: "Líneas que se guardan",
          a: "Cuánto puedes subir con la rueda o Shift+RePág.",
          lista: [{ v: 1000, t: "1 000" }, { v: 10000, t: "10 000" }, { v: 50000, t: "50 000" }, { v: 100000, t: "100 000" }],
          p: "scrollback historial desplazamiento alacritty" },
        { id: "terminal.cursor", s: "terminal", g: "Cursor", tipo: "elegir", def: "Block", t: "Forma del cursor",
          lista: [{ v: "Block", t: "Bloque" }, { v: "Beam", t: "Barra" }, { v: "Underline", t: "Subrayado" }], p: "caret alacritty" },
        { id: "terminal.parpadeo", s: "terminal", g: "Cursor", tipo: "interruptor", def: false, t: "Cursor que parpadea", p: "blink caret alacritty" },
        { id: "terminal.prompt", s: "terminal", g: "Al abrirla", tipo: "interruptor", def: true, t: "Prompt de colores",
          a: "Píldoras con la carpeta, git y lo que tardó cada orden (starship). Apagado: el prompt simple de bash. Vale para las terminales nuevas.",
          p: "starship ps1 bash colores" },
        { id: "terminal.fastfetch", s: "terminal", g: "Al abrirla", tipo: "interruptor", def: true, t: "Resumen del equipo en la primera terminal",
          a: "fastfetch, solo en la primera terminal que abras en cada sesión. Siempre puedes escribir «fastfetch».",
          p: "fastfetch neofetch logo arch bienvenida" },

        // ---------- Fecha, hora e idioma (SeccionFecha.qml + ajustes-fecha.py; el formato de la hora, aquí) ----------
        { id: "fecha.zona", s: "fecha", tipo: "libre", t: "Zona horaria", p: "huso horario timezone pais ciudad utc gmt" },
        { id: "fecha.automatica", s: "fecha", tipo: "libre", t: "Hora automática", p: "ntp internet sincronizar poner en hora reloj manual" },
        { id: "fecha.idioma", s: "fecha", tipo: "libre", t: "Idioma y formatos", p: "lenguaje locale español ingles english region moneda medidas traduccion" },
        { id: "reloj.formato", s: "fecha", g: "Reloj y calendario", tipo: "elegir", def: "24", t: "Formato de la hora",
          a: "En la barra y el calendario. El reloj del escritorio tiene su propia opción.",
          lista: [{ v: "24", t: "24 horas · 14:30" }, { v: "12", t: "12 horas · 2:30 p. m." }], p: "am pm reloj barra 12 24 horas formato" },
        { id: "reloj.segundos", s: "fecha", g: "Reloj y calendario", tipo: "interruptor", def: false, t: "Segundos en la barra", p: "reloj hora barra" },
        { id: "calendario.primerDia", s: "fecha", g: "Reloj y calendario", tipo: "elegir", def: "lunes", t: "La semana empieza el",
          lista: [{ v: "lunes", t: "Lunes" }, { v: "domingo", t: "Domingo" }], p: "calendario semana domingo lunes" },

        // ---------- Acerca de (SeccionAcerca.qml + ajustes-acerca.py) ----------
        { id: "acerca.equipo", s: "acerca", tipo: "libre", t: "Información del equipo",
          p: "procesador cpu memoria ram grafica gpu nvidia disco almacenamiento version kernel sistema modelo arch niri quickshell" },

        // ---------- Sonido (la pinta SeccionSonido.qml; aquí, para el buscador) ----------
        { id: "sonido.volSalida", s: "sonido", tipo: "libre", t: "Volumen de salida", p: "altavoces audifonos parlantes" },
        { id: "sonido.apps", s: "sonido", tipo: "libre", t: "Volumen por aplicación", p: "app firefox mezclador" },
        { id: "sonido.salida", s: "sonido", tipo: "libre", t: "Dispositivo de salida", p: "altavoces audifonos parlantes bluetooth hdmi" },
        { id: "sonido.volEntrada", s: "sonido", tipo: "libre", t: "Volumen del micrófono", p: "entrada mic" },
        { id: "sonido.entrada", s: "sonido", tipo: "libre", t: "Dispositivo de entrada", p: "microfono mic" }
    ]
}
