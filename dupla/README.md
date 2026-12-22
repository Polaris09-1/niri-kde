# Dupla · conexión local entre dos equipos con Niri

Versión experimental para Arch Linux. La AIO y la laptop conservan sus sesiones. Puedes usar el mouse de la laptop en la AIO, compartir una ventana en directo y enviar imagen o voz en sentido contrario. El monitor de recursos de la AIO puede funcionar sin la laptop. **Cada función se inicia a petición**.

## Actualizar ambos equipos

Si ya tienes la carpeta de Dupla, cierra los paneles anteriores. Con la sesión desbloqueada, ejecuta en cada equipo

```bash
git -C ~/niri-dupla pull --ff-only &&
cd ~/niri-dupla/dupla &&
python actualizar_pantalla.py
```

El último paso instala únicamente los ajustes de energía. Comprueba las versiones antes de escribir y guarda los archivos anteriores en `~/.local/state/niri-dupla/pantalla-…`. Si hay cambios locales se detiene. No toca `ajustes.json`, los temas o las teclas. Guarda el trabajo, cierra la sesión de escritorio y vuelve a entrar una vez. Para revertir copia los dos archivos del respaldo a sus mismas subcarpetas de `~/.config/quickshell/` y vuelve a iniciar sesión.

### Ajustes → Energía → Inactividad

La elección se guarda en cada equipo y funciona con Dupla cerrada. Afecta a todas las pantallas conectadas a ese equipo.

- **Tras bloquear** mantiene el comportamiento anterior. Ajusta la espera en segundos después del bloqueo.
- **Por inactividad** utiliza **Tiempo sin actividad** de 1 a 240 minutos. Se cuenta desde el último uso, incluso si la sesión se bloquea antes. Respeta los inhibidores multimedia y Cafeína.
- **Siempre encendida** desactiva el apagado automático de pantalla. Sigue siendo posible bloquear, apagar la pantalla manualmente o suspender. Para evitar la suspensión automática mientras usas batería, hay un ajuste aparte que puedes poner en **Nunca**. El cierre de la tapa se gestiona por separado.

El apagado por inactividad puede ocurrir antes de que el equipo se bloquee. Apagar una pantalla no protege la sesión.


## 1. Preparar los dos equipos

Desde cada escritorio, abre una terminal. Usa una red local de confianza que permita comunicaciones entre clientes. Antes de actualizar Arch, revisa sus [avisos](https://archlinux.org/news/).

```bash
sudo pacman -Syu --needed git python iproute2 lan-mouse firefox wayland-utils wl-clipboard python-pillow
git clone --depth 1 https://github.com/Polaris09-1/niri-kde.git ~/niri-dupla
cd ~/niri-dupla/dupla
python dupla.py estado
```

Si esa copia ya existe, actualízala con `git -C ~/niri-dupla pull --ff-only`. No ejecutes de nuevo los instaladores del escritorio. En cada terminal nueva, entra en `~/niri-dupla/dupla`. No uses sudo para ejecutar Python.

Apunta la IPv4 Wi-Fi de cada equipo. Sustituye `IP_AIO` e `IP_LAPTOP` en los ejemplos por esas direcciones. Evita las de VPN, Docker o máquinas virtuales. Mantén el teclado y el mouse físicos al alcance.

## 2. Pasar el mouse y el teclado

Cierra otras instancias de Lan Mouse. En la **AIO**, ejecuta primero:

```bash
python dupla.py raton IP_LAPTOP
```

En la **laptop**, si la AIO está a la derecha, ejecuta:

```bash
python dupla.py raton IP_AIO right
```

- Cambia `right` por `left`, `top` o `bottom` según la posición física. Aceptar la creación del perfil hace que ese borde se active cada vez que abras Lan Mouse. El archivo solo se crea si aún no existe. Con un perfil previo, usa **Add** en la laptop, pon la IP de la AIO, elige el borde y activa el cliente.
- En **General** de la laptop, consulta la huella. En la AIO, en **Incoming Connections → Authorize**, autoriza únicamente la huella exacta de la laptop que tienes delante. La IP por sí sola no identifica al otro equipo.
- Cruza el borde con el mouse. Con el perfil creado aquí, pulsa **A + S + D + F** simultáneamente en la laptop para recuperar el puntero. Si usas un perfil previo, comprueba su combinación de liberación. Prueba el retorno y los modificadores en un editor vacío antes de trabajar.
- Para apagar el control, desactiva el cliente y sal de Lan Mouse en ambos equipos. Revoca la huella en la AIO cuando dejes de confiar en el emisor. Cerrar el panel de vídeo no cierra Lan Mouse. Detén el control antes de bloquear la sesión o introducir datos sensibles.
- El perfil creado se guarda en `$XDG_CONFIG_HOME/lan-mouse/config.toml` o `~/.config/lan-mouse/config.toml`. Si cambias de IP, actualízala en Lan Mouse y en tu perfil. Para revertir, renombra únicamente el archivo que hayas creado con esta herramienta.

## 3. Abrir los paneles de Dupla

Usa otra terminal en cada equipo. El panel requiere Python 3.13 o posterior con `ssl.HAS_PSK`, navegador actual y una sesión gráfica. Primero, en la **AIO**:

```bash
cd ~/niri-dupla/dupla
python dupla.py aio IP_LAPTOP
```

En la **laptop**:

```bash
cd ~/niri-dupla/dupla
python dupla.py laptop IP_AIO
```

Transcribe en la laptop los ocho grupos de cuatro caracteres de la AIO. Los espacios se admiten. La entrada permanece oculta. No envíes la clave ni los enlaces privados por chat. La invitación dura cinco minutos y se cierra al aceptar un par.

Se abrirá un panel en cada navegador. Si no se abre, copia la URL privada en Firefox en la misma máquina. Al recargar o cerrar el panel, reinicia la sesión desde ambas terminales.

| Acción | Dónde |
| --- | --- |
| Mostrar Friday u otra aplicación | En la laptop pulsa **Compartir ventana** y elige solo esa ventana en el selector de Niri. En la AIO pulsa **Pantalla completa**. |
| Enviar la cámara de la AIO | En la AIO pulsa **Cámara** y acepta el permiso del navegador. La cámara reemplaza el vídeo enviado desde ese equipo. |
| Enviar la voz de la AIO | Pulsa **Micrófono** en la AIO y **Escuchar** en la laptop. Usa auriculares para evitar eco. |
| Dejar de compartir localmente | Pulsa **Detener audio y vídeo** en el equipo que transmite. Para terminar ambos sentidos pulsa **Desconectar** y comprueba el indicador del navegador. |

Si ya está activo el monitor local compatible en el puerto 8765, la laptop recibe el porcentaje de RAM de la AIO durante la sesión. No se comparte el nombre de equipo. La sesión no inicia servicios remotos, no graba archivos y no transmite audio del sistema.

**Alcance.** Compartir una ventana no crea un escritorio extendido ni traslada el proceso. Para ver Friday desde la laptop, su ventana debe permanecer abierta allí. La cámara y el micrófono se reproducen en el navegador del otro equipo. Aún no son dispositivos virtuales para otras aplicaciones ni entradas del núcleo de un asistente. La sesión multimedia requiere ambos equipos encendidos.

### Mover la AIO

Con Lan Mouse abierto y el cliente activo en la laptop, en su panel de Dupla elige **Izquierda**, **Derecha**, **Arriba** o **Abajo**. Se mueve el borde por el que pasa el puntero y el teclado lo sigue. La pantalla de la otra computadora conserva su propio escritorio. Si usas el perfil generado y sin personalizaciones, se guarda la posición. Para otros perfiles solo se solicita el cambio en vivo. En la laptop también puedes usar `python dupla.py posicion IP_AIO izquierda` sin iniciar el panel. Si la aplicación no reconoce la IP, confirma en Lan Mouse que solo hay una entrada activa para la AIO y usa su menú **position**.

### Copiar y pegar en las dos direcciones

1. Pulsa **Compartir** en la tarjeta **Portapapeles** de ambos paneles. Espera a que los dos indiquen **Activo**. No necesitas Lan Mouse, cámara ni vídeo.
2. Copia texto con **Ctrl+C**, cambia de equipo y pega con **Ctrl+V**. En la terminal suele ser **Ctrl+Shift+C** y **Ctrl+Shift+V**.
3. Haz una captura que copie la imagen al portapapeles. Si tu herramienta solo guarda un archivo, abre la imagen y copia su contenido. Pégala en un chat o editor de imágenes del otro equipo. Prueba también al revés.
4. Pulsa **Pausar** en cualquiera de los equipos antes de copiar contraseñas, claves, códigos o datos privados. Para terminar el enlace pulsa **Desconectar**. Cierra Lan Mouse por separado.

Se envía la última copia nueva de texto plano UTF-8 (256 KiB) o imagen PNG/JPEG (16 MiB, hasta 24 megapíxeles). No sincroniza carpetas, archivos ni historial. Los formatos sensibles señalizados se omiten, pero otras aplicaciones pueden copiar secretos como texto normal. El portapapeles receptor se reemplaza y gestores como cliphist pueden conservar copias. Pausar no las borra. Comprueba lo que pegas antes de ejecutar órdenes.

Si falta algún paquete instala `sudo pacman -Syu --needed wl-clipboard python-pillow` en el equipo afectado. Usa dos terminales dentro de Niri y la misma versión de Dupla en ambos. El proceso necesita soporte de control del portapapeles en Wayland. El panel debe seguir abierto mientras compartes. Tras desconectar hay que aceptar otra vez en ambos.


## 4. Cable directo opcional

Conecta los puertos Ethernet con un latiguillo RJ45 Cat 6 recto. Conserva el Wi-Fi. Consulta `nmcli device status` en cada equipo y sustituye `INTERFAZ` por el nombre real de su Ethernet. Antes de activar, revisa que la interfaz esté libre y que ninguna ruta ni VPN utilice la subred propuesta. Si NetworkManager ya conectó un perfil, comprueba su uso antes de desconectarlo.

```bash
# Solo en la AIO
python dupla.py cable aio INTERFAZ
python dupla.py cable aio INTERFAZ --aplicar

# Solo en la laptop
python dupla.py cable laptop INTERFAZ
python dupla.py cable laptop INTERFAZ --aplicar
```

El primer comando muestra el plan. El segundo pide escribir `CABLE`. La AIO queda en `10.77.0.2/30` y la laptop en `10.77.0.1/30`. No hay puerta de enlace, DNS nuevo ni puente con Internet. Comprueba `ip route`, `ping -c 3 IP_DEL_OTRO` y `ping -c 3 archlinux.org`. Reinicia el emparejamiento con las IP del cable. El navegador elige por ICE la ruta multimedia y puede utilizar otra interfaz local activa.

El perfil es manual. En otra sesión usa `nmcli connection up niri-direct-aio` o `nmcli connection up niri-direct-laptop`. Para retirarlo, usa `nmcli connection down NOMBRE` y después `nmcli connection delete NOMBRE` solo para el perfil que creaste.

## Si algo falla

- Si no hay enlace, comprueba que ambos equipos estén en la misma subred, sin aislamiento de clientes. No abras puertos en el router ni desactives el cortafuegos.
- Si se detecta firewalld, la AIO pregunta antes de solicitar mediante sudo una regla temporal para la pareja de direcciones. TCP 48765 permite el emparejamiento durante cinco minutos. UDP 4242 permite Lan Mouse durante una hora. Las reglas expiran por tiempo, no al salir. Para otra sesión puedes repetir los comandos. Otros cortafuegos requieren revisión manual.
- Para pantalla negra o selector ausente revisa `systemctl --user status pipewire wireplumber xdg-desktop-portal xdg-desktop-portal-gnome`. Un portal inactivo puede iniciarse cuando se solicita. Si la negociación de medios falla, revisa permisos, mDNS y las políticas UDP. No se abren rangos de puertos automáticamente.
- Si hay un error de permisos de entrada, comprueba los protocolos indicados por `estado`. No ejecutes Lan Mouse con sudo ni cambies los permisos globales de los dispositivos de entrada.

[Fuentes, diseño y pruebas](INVESTIGACION.md)
