# niri-kde

Escritorio para **Arch Linux** con [niri](https://github.com/niri-wm/niri) (gestor de ventanas en
columnas desplazables) y una interfaz propia hecha con [Quickshell](https://quickshell.org): barra
superior en islas, dock, cajón de aplicaciones, portapapeles, galería de fondos con vídeo y
transiciones, escritorio personalizable con widgets, avisos, OSD y pantalla de bloqueo. Todo toma sus colores del fondo de pantalla con
[matugen](https://github.com/InioX/matugen): la interfaz, las apps GTK y Qt/KDE, la terminal, niri y
la pantalla de inicio de sesión.

[**Instalar la edición AIO Intel 0.4.0**](aio/README.md) · [Conectar dos equipos, compartir capturas y configurar el apagado de pantalla](dupla/README.md) · [Instalación original](#instalación) · [Atajos](#atajos)

![Escritorio](capturas/escritorio.jpg)

| Calendario y música | Galería de fondos |
|---|---|
| ![Calendario](capturas/calendario.jpg) | ![Galería](capturas/galeria.jpg) |

| Pantalla de bloqueo | OSD de volumen y brillo |
|---|---|
| ![Bloqueo](capturas/bloqueo.jpg) | ![OSD](capturas/osd.png) |

> Los fondos de las capturas no se incluyen en el repositorio (son de sus autores). El clima, los recordatorios, la música, los avisos y los nombres muestran datos de ejemplo.

## [Edición AIO Intel 0.4.0](aio/README.md)

**Para una instalación nueva con gráfica Intel integrada, empieza por [la guía AIO](aio/README.md#instalación).** Incluye los fondos animados con aceleración de vídeo cuando está disponible, SDDM y un monitor local de recursos. Puedes usar el escritorio sin una GPU dedicada.

| Requisitos básicos | Referencia |
| --- | --- |
| Sistema | Arch Linux x86_64, systemd, Internet y cuenta con sudo |
| Gráfica | Intel compatible con Wayland y controlador i915 o xe |
| Memoria | 8 GB probados en la versión base. Se sugieren 16 GB para multitarea intensa. |
| Disco | Reserva orientativa de 20 GiB libres tras instalar Arch, más espacio para los fondos. |

En un equipo de 8 GB con Intel UHD 750, el fondo animado se vio fluido con un **33 % de RAM total en uso** en una lectura puntual. El resultado varía según el vídeo y las aplicaciones abiertas.

Para otros equipos o si ya personalizaste tu sesión, consulta la [instalación original](#instalación). Elige una sola de las dos opciones.

## Qué incluye

Cada pieza es una instancia aparte de Quickshell (`~/.config/quickshell/<módulo>/shell.qml`) que
arranca niri:

| Módulo | Qué hace |
|---|---|
| `hola` | Barra superior en islas: workspaces y ventana activa · hora (calendario + música) y campanita (avisos, No molestar) · bandeja y píldora de estado (wifi, bluetooth, audio, sistema, energía, capturas y grabación, modos de energía, luz nocturna y límite de carga). Los paneles crecen desde su botón. Es también el servidor de notificaciones. Con una ventana a pantalla completa se esconde como en macOS: baja al acercar el mouse al borde de arriba. |
| `dock` | Dock flotante abajo, se oculta solo, efecto ola, puntito de apps abiertas, menú de clic derecho. |
| `cajon` | Cajón de aplicaciones con buscador. Mantén pulsada una app y arrástrala para dejarla en el escritorio. |
| `portapapeles` | Historial del portapapeles (texto e imágenes) estilo Win+V, que pega en la ventana anterior. |
| `escritorio` | Escritorio personalizable: widgets e iconos de `~/Desktop` sobre una cuadrícula, con un diseño propio por fondo si quieres (ver más abajo). |
| `galeria` | Galería de fondos (imágenes, vídeos y GIF): carrusel infinito, ancho y centrado. Las tarjetas laterales son paralelogramos que pierden opacidad y nitidez con la distancia; la del centro se endereza y crece. El vídeo o GIF elegido se reproduce solo en ella (decodificado en la GPU), sobre la imagen fija difuminada. Debajo, el nombre, la paleta y una maqueta de la barra con esos colores. Todo con un único shader. |
| `fondo` | Fondo de pantalla con transiciones por shader (círculo desde el clic, ola, barrido, fundido) y vídeo, que se pausa con ventanas maximizadas. |
| `osd` | Aviso discreto de volumen, micrófono, brillo y Bloq Mayús. |
| `bloqueo` | Pantalla de bloqueo (PAM) con música, avisos sin ver, batería y botones de energía; bloqueo automático por inactividad, que no salta mientras algo se reproduce. |
| `permisos` | Agente polkit: diálogo propio (en español) cuando una app pide la contraseña de administrador. |

Además:

- **Escritorio personalizable** (<kbd>Super</kbd>+<kbd>Shift</kbd>+<kbd>D</kbd> o clic derecho en un hueco): cuadrícula con arrastre y tamaños S, M y L, sin que nada se solape; con ventanas abiertas pasa a un workspace vacío y al salir vuelve.
  - **Widgets**: reloj japonés, calendario, clima ([Open-Meteo](https://open-meteo.com), sin cuenta ni API key), recordatorios locales y música (MPRIS), en tarjetas translúcidas con el desenfoque de niri. Cada uno tiene sus opciones en un engranaje. Se detienen si una ventana tapa el escritorio.
  - **Iconos**: cada archivo de `~/Desktop` se coloca por separado; uno nuevo va al primer hueco libre. Quitar un acceso directo no desinstala la app, y un archivo real va a la papelera tras confirmar.
  - **Grupos** como en el celular: mantén un icono 0,5 s sobre otro para agruparlos; se abren en un panel flotante donde puedes renombrarlos y meter o sacar iconos.
  - **Añadir**: selector con buscador de todas las apps instaladas (al escritorio o a un grupo) y catálogo de widgets.
- **Diseños por fondo**: al salir del modo edición eliges entre guardar solo para ese fondo, usarlo en todos o descartar. Al cambiar de fondo se carga su diseño, o el general si no tiene, con un fundido. Se puede volver al general en cualquier momento.
- **Píldora de música**: aparece sola junto a la hora cuando algo suena (MPRIS o audio de PipeWire), con el icono de la app y ondas que siguen el sonido real ([cava](https://github.com/karlstav/cava), con una animación simulada si falla). Al pasar el cursor muestra el título y los botones anterior, reproducir/pausar y siguiente; con un clic abre el calendario con la música. Al pausar, las ondas se quedan quietas y se oculta a los 10 s; en pantalla completa se esconde con la barra. `cava` solo corre mientras suena algo y la barra se ve. Un vídeo sin sonido ni MPRIS no la activa.
- **Inactividad y cafeína**: no se atenúa, bloquea ni suspende mientras un programa pide evitarlo, un reproductor está en marcha (MPRIS) o sale audio (PipeWire); sirve también para los vídeos con DRM, en ventana o a pantalla completa. Al pausar, el contador vuelve a correr. Además, la tarjeta **Mantener despierto** del panel activa una cafeína manual, con una taza en la barra que la apaga con un clic.
- **Pantalla completa como en macOS**: al poner una ventana a pantalla completa (F11, la F de YouTube o <kbd>Super</kbd>+<kbd>Shift</kbd>+<kbd>F</kbd>) la barra sube y deja todo el espacio a la ventana; baja encima al acercar el mouse al borde de arriba (con sus paneles) y el dock aparece desde el borde de abajo. Mientras dura, los avisos normales van directo al historial; los urgentes, el OSD, el portapapeles y el bloqueo siguen saliendo encima. Se detecta por monitor con el `event-stream` de niri.
- **Energía**: modos Ahorro / Equilibrado / Rendimiento (power-profiles-daemon) en el panel; **luz nocturna** con wlsunset que se enciende sola al ponerse el sol (o siempre), con su calidez ajustable y vista previa; **límite de carga al 80 %** con UPower (sin sudo ni contraseña: polkit lo permite al usuario de la sesión), con la salud de la batería. Pon tu latitud/longitud en `~/.config/quickshell/hola/luz-nocturna.json` (en el repo vienen en 0,0).
- **Terminal**: prompt de [starship](https://starship.rs) en píldoras redondeadas como la barra y [fastfetch](https://github.com/fastfetch-cli/fastfetch) en español, los dos con los colores del fondo (plantillas de matugen). fastfetch sale solo en la primera terminal que abras tú en la sesión con <kbd>Super</kbd>+<kbd>T</kbd>, el cajón o el dock (luego, escribiendo `fastfetch`); nunca por SSH, dentro de herramientas como Claude Code o VS Code, ni en terminales abiertas desde otras apps. No muestra usuario, equipo ni IP. Alacritty usa JetBrainsMono Nerd Font. `install.sh` añade una línea a `~/.bashrc` que carga `~/.config/bash/escritorio.sh`.
- **Actualizaciones sin terminal**: la píldora de estado muestra cuántas hay (`checkupdates`, sin bloquear pacman; cada 3 h y al abrir la página). En el panel, la lista con los paquetes que pedirán reiniciar, las noticias de Arch publicadas desde tu última actualización, el firmware (fwupd) y el AUR (solo se cuenta, si tienes `yay` o `paru`). **Actualizar todo** pide la contraseña en el diálogo propio y corre `pacman -Syu` en un proceso aparte con registro (`~/.local/state/actualizaciones/registros/`): sigue aunque cierres el panel o se reinicie la barra, el equipo no se suspende ni se apaga mientras dura, y con batería baja sin cargador no deja empezar. Al terminar avisa, y si cambió el kernel, nvidia o systemd, pide reiniciar hasta que lo hagas. `~/.local/bin/actualizaciones.py` (`revisar`, `estado`, `iniciar sistema|firmware [--simular]`).
- **Memorias USB y discos externos sin terminal**: se abren solos al conectarlos (UDisks2, sin contraseña ni `udiskie`; nunca toca los discos internos) y avisan con **Expulsar** en el propio aviso; clic = Dolphin ahí. En el panel → Sistema, el espacio libre del disco (con *Ver qué ocupa* en Filelight) y cada dispositivo con su espacio, Abrir y Expulsar; si algún programa lo está usando, dice cuál. Los cifrados (LUKS) piden la contraseña en el mismo panel. Si se quita uno sin expulsar, avisa. `~/.local/bin/almacenamiento.py` (`lista`, `vigilar`, `expulsar`, `simular conectar|quitar` para probar sin hardware).
- **Chuleta de atajos** (<kbd>Super</kbd>+<kbd>Shift</kbd>+<kbd>/</kbd> o «Atajos de teclado» en el cajón): todos los atajos que valen ahora, leídos de la configuración de niri, en español, por grupos y con buscador; los equivalentes van juntos (← / H, Super+1…9). Solo corre mientras se ve. «Editar en Ajustes» lleva a Ajustes → Atajos (comparten los textos).
- **Copiar texto de la pantalla (OCR)**: Panel → Capturas → **Texto**: eliges un área y su texto (español e inglés, [tesseract](https://github.com/tesseract-ocr/tesseract)) va al portapapeles; también desde una captura guardada. Necesita `tesseract tesseract-data-spa tesseract-data-eng`. El texto nunca pasa por argumentos ni por el aviso.
- **Luz del teclado RGB** (portátiles ASUS con `asus-wmi`, una zona; probado en un TUF A15 FA507NU): en Ajustes → Teclado, mouse y touchpad eliges **Seguir el fondo** (el color principal de matugen, más vivo para que se vea en los LED), **Color fijo** o **Apagada**, efecto fijo o respiración y el brillo, con vista previa. `~/.local/bin/teclado-rgb.py` lo aplica al iniciar sesión y con cada cambio de colores; nunca guarda en la BIOS. Para cambiar el color hace falta la regla udev opcional de `install.sh` (paso 5); el brillo funciona sin ella.
- **Wi-Fi: contraseña, QR y punto de acceso**: en el panel Wi-Fi y en Ajustes → Red, la contraseña de la red conectada y de las guardadas (oculta, con botón para verla y copiarla; al copiarla no entra en el historial del portapapeles) y **Compartir con QR** (`WIFI:T:WPA;S:…;P:…;;`, la cámara del celular lo lee). **Punto de acceso** con nombre y contraseña, su QR, la lista de dispositivos conectados (IP, señal, tiempo y datos, solo mientras se ve) y avisos al conectarse o desconectarse alguien (se apagan en Notificaciones); «Cambiar contraseña y desconectar a todos». Lo hace `~/.local/bin/wifi-compartir.py` con NetworkManager; la contraseña nunca va como argumento de un comando. El punto de acceso sin desconectarte necesita el paso opcional 6 de `install.sh` y solo está probado con una Realtek RTL8852BE: esa tarjeta solo lo da en 2,4 GHz y en el mismo canal que tu Wi-Fi, así que al encenderlo tu red pasa a 2,4 GHz unos segundos (al apagarlo vuelve).
- **niri**: animaciones propias sin rebote (abrir/cerrar con shader), sombras y borde con los colores del fondo.
- **Modo infinito**: la navegación da la vuelta al llegar al extremo. <kbd>Super</kbd>+<kbd>U</kbd> / <kbd>I</kbd> y <kbd>Super</kbd>+rueda recorren los workspaces en ciclo, con el workspace vacío del final (donde se ve el escritorio) como una parada más; si no hay ventanas, no hacen nada. <kbd>Super</kbd>+<kbd>←</kbd> <kbd>→</kbd> recorre las columnas y <kbd>Super</kbd>+<kbd>↑</kbd> <kbd>↓</kbd> las ventanas de la columna. Con el touchpad, <kbd>Super</kbd> + dos dedos. **Límite de niri**: dentro de <kbd>Super</kbd>+<kbd>O</kbd> solo da la vuelta con <kbd>Super</kbd> pulsado, y los gestos de tres dedos no dan la vuelta en ningún caso.
- **matugen**: plantillas para Quickshell, niri, alacritty, fuzzel, swaylock, GTK 3/4 (adw-gtk3), Qt (qt5ct/qt6ct), KDE (`kdeglobals`) y SDDM.
- **Scripts** en `~/.local/bin`: `wallpaper.sh` (pone el fondo y regenera los colores), `fondo-fotograma.sh`, `fondo-arrancar.sh` (arranca el fondo con decodificación por hardware si puede), `fondo-optimizar.sh` (copia del vídeo a tamaño de pantalla), `fondo-login.sh` (pasa el fondo a la pantalla de inicio de sesión, aunque cambies de fondo o apagues enseguida), `aplicar-colores-apps.sh`, `bloquear.sh` y `workspace-circular.sh` (workspaces en ciclo).
- **SDDM**: tema [sddm-astronaut](https://github.com/Keyitdev/sddm-astronaut-theme) con un diseño propio (`Tarjeta.qml`) igual a la pantalla de bloqueo de Quickshell: tarjeta centrada translúcida, fondo actual (fotograma si es vídeo) difuminado, colores de matugen, fecha en español, campos de usuario y contraseña en pastilla, contador de intentos fallidos (5 → espera 2 min), selección de sesión y energía con cuenta atrás. Se guarda solo el parche, no el tema entero; para volver al diseño original: `MainScript=Main.qml` en `metadata.desktop`.

## Instalación

Esta es la instalación original para Arch Linux. Los paquetes proceden de los repositorios oficiales. Para el perfil Intel en un equipo nuevo, sigue únicamente la [guía AIO](aio/README.md).

```bash
git clone https://github.com/Polaris09-1/niri-kde.git
cd niri-kde
./install.sh --simular   # muestra lo que haría, sin cambiar nada
./install.sh             # instala (pregunta antes de cada paso)
```

`install.sh`:

1. Instala los paquetes de [`paquetes.txt`](paquetes.txt) con `sudo pacman -S --needed`.
2. Copia los archivos de [`archivos.txt`](archivos.txt) a tu `$HOME`. **Antes de sobrescribir cualquier archivo lo respalda** en `~/respaldos-limpieza/<fecha>-niri-kde-install/`. Adapta las rutas y el nombre del saludo a tu usuario.
3. Instala el tema SDDM: clona sddm-astronaut en la versión probada, aplica el parche y lo elige en `/etc/sddm.conf.d/theme.conf` (respalda el anterior).
4. **Opcional** (pregunta, y por defecto no): instala [`polkit/49-ajustes-fecha.rules.in`](polkit/49-ajustes-fecha.rules.in) en `/etc/polkit-1/rules.d/` con tu nombre de usuario, para que Ajustes cambie la zona horaria y la hora automática sin pedir la contraseña (solo tu usuario, desde tu sesión local; la hora a mano la sigue pidiendo). Quitarla: `sudo rm /etc/polkit-1/rules.d/49-ajustes-fecha.rules`.
5. **Opcional** (pregunta, y por defecto no; solo si el equipo tiene `/sys/class/leds/asus::kbd_backlight/kbd_rgb_mode`): instala [`udev/90-teclado-rgb.rules.in`](udev/90-teclado-rgb.rules.in) en `/etc/udev/rules.d/` con tu nombre de usuario, que te hace dueño de ese archivo para que Ajustes cambie el color del teclado sin contraseña. Quitarla: `sudo rm /etc/udev/rules.d/90-teclado-rgb.rules` (vale desde el siguiente arranque).
6. **Opcional** (pregunta, y por defecto no; solo con una tarjeta Wi-Fi Realtek RTL8852BE, driver `rtw89_8852be`): el punto de acceso sin desconectar el Wi-Fi. Instala [`udev/90-punto-de-acceso.rules`](udev/90-punto-de-acceso.rules) (crea la interfaz `ap0` con su propia MAC), el ayudante [`punto-acceso/punto-acceso-ap0`](punto-acceso/punto-acceso-ap0) con su servicio (vuelve a poner `ap0` en modo punto de acceso: al apagarlo queda en modo cliente y ya no levanta) y [`polkit/49-punto-acceso.rules.in`](polkit/49-punto-acceso.rules.in) con tu nombre de usuario (te deja iniciar solo ese servicio sin contraseña, desde tu sesión local). Quitarlo: `sudo rm /etc/udev/rules.d/90-punto-de-acceso.rules /usr/local/bin/punto-acceso-ap0 /etc/systemd/system/punto-acceso-ap0.service /etc/polkit-1/rules.d/49-punto-acceso.rules && sudo systemctl daemon-reload`.

Opciones: `--sin-paquetes`, `--sin-sddm`, `--sin-polkit`, `--sin-udev`, `--sin-punto-acceso`, `--si` (no preguntar; las reglas de polkit y udev y el punto de acceso no los instala), `--ayuda`.
No lo ejecutes con `sudo`: el script pide la contraseña solo cuando la necesita.

Después:

1. Activa los servicios si hace falta: `sudo systemctl enable --now NetworkManager bluetooth power-profiles-daemon` (y `sudo systemctl enable sddm` si no usas otro gestor de inicio de sesión).
2. Copia imágenes o vídeos a `~/Pictures/wallpapers/`.
3. Cierra sesión, elige **niri** en SDDM y entra.
4. Abre la galería con <kbd>Super</kbd>+<kbd>Shift</kbd>+<kbd>W</kbd> y elige un fondo: matugen pintará todo con sus colores.
5. Pulsa <kbd>Super</kbd>+<kbd>Shift</kbd>+<kbd>D</kbd> para colocar tu escritorio. Si añades el clima, elige tu ciudad en su engranaje: el repositorio no trae ninguna.

## Atajos

<kbd>Super</kbd> es la tecla de Windows. <kbd>Super</kbd>+<kbd>Shift</kbd>+<kbd>/</kbd> muestra todos los atajos de niri.

### Del escritorio

| Atajo | Acción |
|---|---|
| <kbd>Super</kbd>+<kbd>A</kbd> | Cajón de aplicaciones |
| <kbd>Super</kbd>+<kbd>Shift</kbd>+<kbd>W</kbd> | Galería de fondos |
| <kbd>Super</kbd>+<kbd>Shift</kbd>+<kbd>D</kbd> | Personalizar el escritorio |
| <kbd>Super</kbd>+<kbd>V</kbd> | Historial del portapapeles (pega al elegir) |
| <kbd>Super</kbd>+<kbd>Shift</kbd>+<kbd>S</kbd> | Panel de capturas |
| <kbd>Impr</kbd> · <kbd>Ctrl</kbd>+<kbd>Impr</kbd> · <kbd>Alt</kbd>+<kbd>Impr</kbd> | Captura de área · pantalla · ventana |
| <kbd>Shift</kbd>+<kbd>Impr</kbd> | Grabar la pantalla (inicia/detiene) |
| <kbd>Super</kbd>+<kbd>Alt</kbd>+<kbd>L</kbd> | Bloquear la pantalla |
| <kbd>Ctrl</kbd>+<kbd>Alt</kbd>+<kbd>Shift</kbd>+<kbd>L</kbd> | Rescate del bloqueo (si la pantalla de bloqueo se colgara: cambia a swaylock) |
| <kbd>Super</kbd>+<kbd>T</kbd> · <kbd>Super</kbd>+<kbd>D</kbd> | Terminal (Alacritty) · lanzador (fuzzel) |
| Teclas de volumen, micro y brillo | Cambian el valor y muestran el OSD |
| Teclas multimedia | Reproducir/pausa, anterior, siguiente (playerctl) |

### Ventanas y workspaces (niri)

| Atajo | Acción |
|---|---|
| <kbd>Super</kbd>+<kbd>Q</kbd> | Cerrar la ventana |
| <kbd>Super</kbd>+<kbd>O</kbd> | Vista general de workspaces |
| <kbd>Super</kbd>+<kbd>←</kbd> <kbd>→</kbd> <kbd>↑</kbd> <kbd>↓</kbd> (o <kbd>H</kbd> <kbd>J</kbd> <kbd>K</kbd> <kbd>L</kbd>) | Mover el foco (da la vuelta entre columnas y dentro de la columna) |
| <kbd>Super</kbd>+<kbd>Ctrl</kbd>+flechas | Mover la ventana/columna |
| <kbd>Super</kbd>+<kbd>1</kbd>…<kbd>9</kbd> | Ir al workspace |
| <kbd>Super</kbd>+<kbd>Ctrl</kbd>+<kbd>1</kbd>…<kbd>9</kbd> | Mover la columna a ese workspace |
| <kbd>Super</kbd>+<kbd>U</kbd> / <kbd>I</kbd> (o <kbd>AvPág</kbd> / <kbd>RePág</kbd>) | Workspace de abajo / de arriba (da la vuelta) |
| <kbd>Super</kbd>+rueda del mouse | Cambiar de workspace (da la vuelta) |
| <kbd>Super</kbd> + dos dedos en el touchpad | Vertical: workspaces · horizontal: columnas (da la vuelta) |
| <kbd>Super</kbd>+<kbd>F</kbd> · <kbd>Super</kbd>+<kbd>Shift</kbd>+<kbd>F</kbd> | Maximizar la columna · pantalla completa |
| <kbd>Super</kbd>+<kbd>R</kbd> | Cambiar el ancho de la columna (1/3, 1/2, 2/3) |
| <kbd>Super</kbd>+<kbd>-</kbd> / <kbd>=</kbd> | Ancho −10 % / +10 % |
| <kbd>Super</kbd>+<kbd>C</kbd> | Centrar la columna |
| <kbd>Super</kbd>+<kbd>W</kbd> | Columna en pestañas |
| <kbd>Super</kbd>+<kbd>,</kbd> / <kbd>.</kbd> | Meter / sacar la ventana de la columna |
| <kbd>Super</kbd>+<kbd>Espacio</kbd> | Ventana flotante |
| <kbd>Super</kbd>+<kbd>Shift</kbd>+<kbd>P</kbd> | Apagar las pantallas |
| <kbd>Super</kbd>+<kbd>Shift</kbd>+<kbd>E</kbd> | Cerrar sesión |

## Mantener el repositorio al día

Cuando cambies algo en tu escritorio:

```bash
./sincronizar.sh           # copia tu configuración actual al repo (y revisa la privacidad)
git status && git diff     # mira qué cambió
git add -A && git commit -m "Describe el cambio"
git push
```

`sincronizar.sh` cambia tus datos personales por marcadores (`@HOME@`, `@NOMBRE@`) y al final
ejecuta [`revisar-privacidad.sh`](revisar-privacidad.sh), que busca llaves, tokens, correos,
direcciones MAC/IP, tu ruta personal, el nombre del equipo y **los nombres de tus redes Wi-Fi
guardadas**. Si avisa de algo, corrígelo antes de hacer `git push`.

Del escritorio **no se suben** tus recordatorios, la ciudad del clima, los nombres de tus archivos y
grupos ni el nombre del saludo. Se conserva la distribución global de los widgets. Los diseños por fondo
y los nombres de tus vídeos se quedan en tu equipo.

## Estructura

```
niri-kde/
├── aio/                    perfil Intel, pruebas y monitor local
├── install.sh              instalador (con --simular y respaldo previo)
├── sincronizar.sh          sistema → repositorio
├── revisar-privacidad.sh   busca datos privados antes de subir
├── archivos.txt            qué archivos forman el escritorio
├── paquetes.txt            paquetes de los repos oficiales
├── LICENSE                 licencia GPL-3.0
├── home/                   los archivos, con la misma ruta que en $HOME
│   ├── .config/{niri,quickshell,matugen,alacritty,fuzzel,swaylock,qt5ct,qt6ct,environment.d}
│   ├── .config/{fastfetch,bash}   fastfetch y lo que carga ~/.bashrc (prompt y fastfetch)
│   ├── .config/starship.toml      prompt de la terminal
│   └── .local/{bin,share/{applications,dbus-1/services}}
├── sddm/                   parche del tema sddm-astronaut, tema niri-matugen y theme.conf
├── polkit/                 reglas opcionales: zona horaria y hora automática; servicio del punto de acceso
├── udev/                   reglas opcionales: color del teclado RGB (ASUS); interfaz ap0 del punto de acceso
├── punto-acceso/           ayudante opcional (root) que deja ap0 en modo punto de acceso
└── capturas/
```

## Licencia

[GPL-3.0](LICENSE). Los programas y temas de terceros que se usan aquí conservan sus propias licencias (ver Créditos).

## Créditos

- [niri](https://github.com/niri-wm/niri), [Quickshell](https://quickshell.org) y [matugen](https://github.com/InioX/matugen), con sus respectivas licencias.
- Tema SDDM: [sddm-astronaut-theme](https://github.com/Keyitdev/sddm-astronaut-theme) de Keyitdev (GPL-3.0). Aquí solo hay un parche sobre él.
- Fuente JetBrains Mono Nerd Font e iconos Papirus.
- Ideas tomadas de shells como Caelestia, DankMaterialShell, Noctalia e iNiR.
