# Niri KDE · AIO Intel 0.4.0

El escritorio en columnas de [niri-kde](../README.md) para una instalación nueva de Arch Linux con gráfica Intel. Incluye la barra, el dock, los widgets, el selector de idioma, la galería de imágenes y vídeo, los colores de Matugen y la pantalla de inicio de sesión de SDDM. El monitor de recursos funciona como un servicio local independiente.

## Conectar con una laptop

[Dupla](../dupla/README.md) permite compartir una ventana, audio y cámara de forma voluntaria, controlar la AIO desde la laptop sin depender de Lan Mouse y compartir texto y capturas. La guía incluye la actualización del temporizador de pantalla de Ajustes → Energía. Es un complemento experimental para dos sesiones ya instaladas. No hace falta reinstalar el escritorio.

## Requisitos básicos

| Componente | Para empezar |
| --- | --- |
| Sistema | Arch Linux x86_64 instalado y actualizado, con systemd, NetworkManager e Internet. Usa una consola de texto y una cuenta normal con sudo. |
| Gráficos | Gráfica Intel con controlador i915 o xe, Mesa y soporte para Wayland. Para acelerar vídeo H.264 hace falta VA-API compatible con intel-media-driver. No se necesita gráfica dedicada. |
| Memoria | **8 GB de RAM** como referencia probada. Para muchas pestañas, compilaciones o máquinas virtuales se sugieren 16 GB. |
| Almacenamiento | Reserva orientativa de 20 GiB libres en la raíz tras instalar Arch. Deja espacio adicional para tus vídeos y su caché. Comprueba el resumen de pacman antes de confirmar. |
| Sesión | Sin un escritorio Niri, tema SDDM o gestor de inicio de sesión alternativo ya configurados. Si tienes un escritorio personalizado, revisa primero [la instalación original](../README.md#instalación). |

**Qué se ha observado.** En un equipo con 8 GB y gráfica integrada Intel UHD 750, el fondo animado se reprodujo con fluidez y el uso total de RAM rondó el 33 % en una lectura puntual de la versión base. La cifra incluye el sistema y las aplicaciones abiertas. No se midió el consumo aislado del escritorio ni se probó un mínimo inferior. La resolución, el códec y las aplicaciones influyen en el resultado. La edición pública se ha probado en simulación.

## Instalación

1. Haz una copia de tus ajustes. Comprueba las [noticias de Arch](https://archlinux.org/news/). Con conexión a Internet y desde una consola del sistema instalado, prepara las herramientas y revisa el plan.

   ```bash
   sudo pacman -Syu --needed git python curl
   git clone https://github.com/Polaris09-1/niri-kde.git
   cd niri-kde/aio
   bash scripts/postinstall-aio.sh --plan
   ```

2. Si ya clonaste el repositorio, basta con entrar en la carpeta `aio`. El plan imprime la lista de paquetes sin realizar cambios. Para instalar, ejecuta el siguiente comando **sin sudo** y escribe `INSTALAR` cuando lo solicite.

   ```bash
   bash scripts/postinstall-aio.sh --apply
   ```

   El instalador comprueba el equipo y descarga las revisiones fijadas del escritorio y del tema. Aplica el parche de vídeo en una copia temporal, ensaya la copia, ejecuta las pruebas y pide permiso para actualizar Arch e instalar los paquetes. Puede actualizar también otros paquetes del sistema. Crea respaldos de los archivos de usuario reemplazados, configura SDDM y activa NetworkManager, los perfiles de energía, el monitor, los temporizadores de TRIM y limpieza de paquetes, y Bluetooth si detecta un adaptador. Solo añade zram si no encuentra intercambio ni configuración previos. No modifica particiones.

3. Cuando termine correctamente, reinicia y elige **Niri** en SDDM. Abre la terminal con **Super + T**. Para revisar los servicios y los módulos desde la carpeta del perfil, ejecuta `bash scripts/validate-node.sh`. Si algo falla, consulta [Recuperación](RECUPERACION.md) antes de repetir la instalación.

## Primeros pasos

| Atajo | Acción |
| --- | --- |
| Super + A | Abre el cajón de aplicaciones. Busca **Monitor AIO** para consultar memoria, carga y espacio disponible. |
| Super + S | Abre los ajustes del escritorio. |
| Super + Shift + D | Organiza los widgets. |
| Super + Shift + W | Elige una imagen o un vídeo propio. |

El primer fondo es un degradado generado localmente. Los vídeos se optimizan a 30 fps por defecto. Si la reproducción consume demasiados recursos, prueba una imagen fija y comprueba la aceleración con `vainfo`. Los archivos originales permanecen intactos.

## Privacidad y alcance

El perfil usa la cuenta local de quien instala. No incluye sesiones, claves, redes guardadas, vídeos ni historial de fondos. La sección para adultos empieza oculta y el difuminado queda activo. Las funciones opcionales de clima y búsqueda de fondos consultan servicios externos al usarlas.

El [monitor](http://127.0.0.1:8765/) escucha únicamente en la propia máquina y muestra métricas de sistema sin el nombre del equipo. Las aplicaciones y otros usuarios locales pueden consultarlo. El instalador no habilita SSH, control compartido, captura de cámara ni micrófono. Para detener el monitor sin cerrar el escritorio, ejecuta `sudo systemctl disable --now niri-aio.service`.

## Código y pruebas

- [Escritorio de referencia](https://github.com/Polaris09-1/niri-kde/tree/a4940b7d28cefb415b4a4dffdf36157c4fe4386f) y [adaptación de vídeo Intel](profiles/intel-video.patch).
- [Tema de Keyitdev](https://github.com/Keyitdev/sddm-astronaut-theme/tree/abb3163c724935af888ba5ea9ac0c4f22afd8048). Se descarga por separado.
- Para ejecutar las pruebas en Linux desde esta carpeta, usa `python3 -B -m unittest discover -s tests -v`.
- [GPL-3.0](../LICENSE). Las dependencias y los temas mantienen sus propias licencias.
