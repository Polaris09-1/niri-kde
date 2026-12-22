# Dupla · decisiones técnicas y verificación

La compatibilidad se evalúa por función y en las dos direcciones. Ejecutar dos sesiones de Niri permite apagar uno de los equipos sin perder el escritorio del otro.

## Entrada

[Lan Mouse](https://github.com/feschber/lan-mouse#usage) documenta la captura con layer-shell, la emulación con puntero y teclado virtuales, el perfil TOML y la autorización por huella. Está [empaquetado para Arch](https://archlinux.org/packages/extra/x86_64/lan-mouse/). El [modelo de seguridad de Niri](https://niri-wm.github.io/niri/Security-Model.html) describe los protocolos utilizados por esos clientes.

Se comprueban los protocolos anunciados con wayland-info. Es una señal de compatibilidad, no una prueba de que funcionen todos los modificadores o teclas especiales. El programa de entrada se ejecuta localmente, por separado del canal audiovisual. La autorización en la pantalla receptora es una decisión manual. Nunca se copia una identidad desde la red a la lista de confianza.

## Imagen y voz

[Niri ofrece selección de ventanas mediante PipeWire y el portal de GNOME](https://niri-wm.github.io/niri/Screencasting.html). Las funciones [getDisplayMedia](https://developer.mozilla.org/en-US/docs/Web/API/MediaDevices/getDisplayMedia) y [getUserMedia](https://developer.mozilla.org/en-US/docs/Web/API/MediaDevices/getUserMedia) las invoca cada navegador en su origen local por una acción del usuario. Las pistas se incorporan a una conexión WebRTC mediante [replaceTrack](https://developer.mozilla.org/en-US/docs/Web/API/RTCRtpSender/replaceTrack). Un emisor puede enviar una pista de vídeo y una de voz. Cambiar de vídeo cierra la fuente anterior tras una sustitución correcta.

[RTCPeerConnection](https://developer.mozilla.org/en-US/docs/Web/API/RTCPeerConnection/RTCPeerConnection) se inicia sin servidores externos de STUN ni TURN. La señalización va por un socket TLS independiente. El navegador negocia sus propios puertos de medios. La red puede bloquear la negociación aunque la clave sea válida. La selección de ventana y la captura en segundo plano dependen del portal, de las reglas de Niri y del navegador.

## Transporte y límites de confianza

- El servidor TCP se enlaza a la dirección elegida por la ruta local y solo considera conexiones de la otra IPv4. Usa [TLS 1.3 con PSK de Python y OpenSSL](https://docs.python.org/3/library/ssl.html#ssl.SSLContext.set_psk_server_callback) con 16 bytes aleatorios nuevos por sesión. No se guardan las claves en el perfil ni se pasan por la línea de comandos. Quien tenga la clave y acceso desde la IP permitida puede emparejarse. Protege ambas terminales y su historial visible.
- El panel en 127.0.0.1 usa puerto aleatorio, secreto efímero en fragmento, cabecera de sesión y validación de origen y de Host. Se debe confiar en las aplicaciones locales y en el perfil del navegador. No se debe reenviar el enlace.
- Además del portapapeles opcional se intercambian las señales de negociación, el estado declarado de las fuentes y el porcentaje de RAM del monitor local cuando está disponible. Los mensajes no pueden iniciar cámara, micrófono, shell ni lecturas de archivos. Cerrar la sesión detiene las pistas cuando el navegador procesa el cierre. Usa los indicadores nativos para comprobarlo.
- El canal del mouse tiene su propia autorización y ciclo de vida. Las [reglas de firewalld](https://firewalld.org/documentation/man-pages/firewall-cmd.html) se limitan a un origen, destino, puerto y tiempo. No se crean reglas permanentes.
- El perfil directo usa [NetworkManager](https://networkmanager.dev/docs/api/latest/nm-settings-nmcli.html) con IPv4 manual y never-default. No activa encaminamiento ni comparte el Wi-Fi. El filtro de rutas es conservador y debe repetirse si cambia la VPN.

## Portapapeles y energía

[wl-clipboard](https://man.archlinux.org/man/wl-clipboard.1) permite observar nuevas selecciones bajo Wayland. Cada equipo solicita el envío y la recepción desde su propio panel. Se descarta la oferta inicial y se filtran estados sensibles y tipos de archivos. Las aplicaciones no siempre marcan sus secretos. No se escribe el contenido en disco desde Dupla. El destino y su gestor local de historial pueden conservarlo.

El socket TLS lleva una cabecera JSON por turno y, si se activó el intercambio, los bytes de una copia de tamaño limitado. Las activaciones tienen identificadores nuevos para invalidar copias en tránsito al pausar. Un contador lógico con desempate por rol y una huella en memoria evitan conflictos y rebotes. El navegador solo recibe el estado del portapapeles. El cambio de borde invoca localmente la [CLI de Lan Mouse](https://github.com/feschber/lan-mouse/blob/main/lan-mouse-cli/src/lib.rs) desde la laptop.

El controlador de bloqueo en Quickshell usa un IdleMonitor independiente para el tiempo de pantalla. El cambio de modo no modifica la duración del bloqueo ni la de suspensión.

## Verificación

Desde la carpeta dupla, ejecuta:

```bash
python -B -m unittest discover -s tests -v
node tests/panel.cjs
node tests/energia.cjs
```

Node solo se utiliza para las pruebas. En desarrollo se probaron dos direcciones de loopback con TLS real, rechazo de claves distintas, intercambio de mensajes, límites del panel HTTP, filtrado de métricas, errores de rutas, perfiles de cable simulados y conservación de la configuración anterior de Lan Mouse. La prueba del portapapeles usa TLS real y simula las selecciones de Wayland. JavaScript usa dobles de WebRTC y ejecuta la lógica de tiempos extraída del QML. Falta validar la integración con dos escritorios físicos. No mide calidad, latencia, rendimiento ni gasto de RAM en los equipos físicos.

### Lista de comprobación en dos sesiones reales

1. Comprueba primero el control físico en ambos lados y el retorno del puntero. Prueba escritura, acentos, modificadores y liberación sin abrir contraseñas.
2. Comprueba que el panel se conecta sin activar ningún sensor. Deniega acceso a la cámara y verifica que la sesión sigue activa.
3. Comparte una ventana sin información privada. Comprueba que la AIO muestra solo la seleccionada. Activa cámara y micrófono en sentido contrario.
4. Prueba desconectar y retirar el cable. Verifica que se apagan los indicadores locales. Comprueba que el monitor local sigue respondiendo y que el Wi-Fi sigue funcionando.
5. Repite con la ventana real del asistente. Mide el consumo con el monitor en reposo y compartiendo. Deja la cámara y el micrófono apagados cuando termines.
