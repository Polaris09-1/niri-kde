#!/usr/bin/env python3
"""Contraseña, QR y punto de acceso de las redes Wi-Fi (panel Wi-Fi y Ajustes → Red).

Órdenes (salida en JSON por stdout):
  clave <uuid>     nombre, tipo, contraseña y QR (PNG en base64) de una red guardada
  copiar <uuid>    copia la contraseña al portapapeles marcada como sensible
                   (cliphist no la guarda en el historial de Mod+V)
  hotspot estado   punto de acceso: perfil, si está encendido, clientes, trabajo en curso
  hotspot guardar  nombre y contraseña por stdin ({"nombre", "clave"}; clave vacía =
                   conservar la de antes o, la primera vez, inventar una)
  hotspot encender / apagar   (largos: la barra los lanza con execDetached y lee estado)
  hotspot nueva-clave         contraseña nueva inventada; si está encendido lo reinicia
                              (desconecta a todos; solo vuelve quien escanee el QR nuevo)
  hotspot dispositivos        conectados al hotspot: nombre, IP, señal, tiempo, datos
                              (sin libnm: rápido; la barra lo pide solo con el panel abierto)
  hotspot vigilar             avisa al conectarse o desconectarse alguien (iw event, sin
                              sondear); lo lanza "encender", lo para "apagar" y se cierra
                              solo si el hotspot se apaga por otra causa (suspensión…)

Nombres: el archivo de concesiones de dnsmasq (/var/lib/NetworkManager) solo lo lee root,
y su dnsmasq no responde DNS en lo (--except-interface=lo); el nombre sale del registro
del sistema (journalctl -t dnsmasq-dhcp, líneas DHCPACK), que el usuario sí puede leer.

Punto de acceso: la tarjeta (rtw89_8852be) admite cliente + AP a la vez solo en el MISMO
canal (iw list: #channels <= 1) y no emite en 5 GHz (DFS / país sin configurar). Por eso,
si tu Wi-Fi va por 5 GHz, encender pasa tu red a 2,4 GHz con "nmcli connection modify
--temporary … band bg" (solo en memoria: un reinicio lo deshace) y apagar lo devuelve.
El AP va en ap0, que crea la regla udev 90-punto-de-acceso.rules (NetworkManager no la
gestiona hasta que la pedimos: "device set ap0 managed yes"). ap0 nace con la MAC de
wlp3s0 y mac80211 no deja levantar las dos: la regla la crea ya con 02:<resto de la
MAC> (administrada localmente). Ponerla en el perfil no basta: NetworkManager levanta
ap0 al gestionarla, antes de aplicar cloned-mac-address (failure 76, nombre no único).

Seguridad: la contraseña sale solo por stdout hacia quien la pidió. Nunca va como
argumento de un comando (se vería en ps), ni a archivos ni a registros: qrencode y
wl-copy la reciben por stdin. Leerla no pide contraseña: polkit da
org.freedesktop.NetworkManager.settings.modify.system al usuario en sesión local.
"""
import base64
import fcntl
import json
import os
import re
import secrets
import subprocess
import sys
import time

import gi

gi.require_version("NM", "1.0")
from gi.repository import GLib, NM  # noqa: E402

# Comandos sin traducir: el código lee su salida (regla del escritorio)
ENTORNO = dict(os.environ, LC_ALL="C.UTF-8")


def salir(datos, codigo=0):
    print(json.dumps(datos, ensure_ascii=False))
    sys.exit(codigo)


def error(texto):
    salir({"ok": False, "error": texto}, 1)


_CLIENTE = None


def cliente():
    # Se guarda en una global: si Python lo libera, sus conexiones dejan de funcionar
    # ("Object is no longer in the client cache")
    global _CLIENTE
    if _CLIENTE is None:
        try:
            _CLIENTE = NM.Client.new(None)
        except Exception:
            error("NetworkManager no responde")
    return _CLIENTE


def red(uuid):
    """Devuelve (ssid, tipo, clave, oculta). tipo: psk, sae, wep, abierta, empresa."""
    c = cliente().get_connection_by_uuid(uuid)
    if c is None:
        error("Esa red ya no está guardada")
    w = c.get_setting_wireless()
    if w is None:
        error("No es una red Wi-Fi")
    datos = w.get_ssid()
    ssid = bytes(datos.get_data()).decode("utf-8", "replace") if datos else c.get_id()
    oculta = bool(w.get_hidden())
    seg = c.get_setting_wireless_security()
    if seg is None:
        return ssid, "abierta", "", oculta
    km = (seg.get_key_mgmt() or "").lower()
    if km in ("wpa-eap", "wpa-eap-suite-b-192", "ieee8021x"):
        return ssid, "empresa", "", oculta
    if km == "owe":
        return ssid, "abierta", "", oculta
    try:
        secretos = c.get_secrets(NM.SETTING_WIRELESS_SECURITY_SETTING_NAME, None)
        c.update_secrets(NM.SETTING_WIRELESS_SECURITY_SETTING_NAME, secretos)
    except Exception as e:
        texto = str(e)
        if "not authorized" in texto.lower() or "permission" in texto.lower():
            error("No tienes permiso para ver esta contraseña")
        error("NetworkManager no dio la contraseña")
    seg = c.get_setting_wireless_security()
    if km == "none":
        clave = seg.get_wep_key(seg.get_wep_tx_keyidx() or 0) or ""
        return ssid, "wep", clave, oculta
    tipo = "sae" if km == "sae" else "psk"
    return ssid, tipo, seg.get_psk() or "", oculta


def escapar(t):
    # Formato WIFI: (ZXing): \ ; , : " van precedidos de \
    for ch in '\\;,:"':
        t = t.replace(ch, "\\" + ch)
    return t


def texto_qr(ssid, tipo, clave, oculta):
    if tipo == "abierta":
        t = "WIFI:T:nopass;S:" + escapar(ssid) + ";"
    else:
        # WPA3 (sae) también va como WPA: los celulares lo entienden así y conectan con WPA3
        t = "WIFI:T:" + ("WEP" if tipo == "wep" else "WPA") + ";S:" + escapar(ssid) + ";P:" + escapar(clave) + ";"
    if oculta:
        t += "H:true;"
    return t + ";"


def qr_png(texto):
    r = subprocess.run(["qrencode", "-t", "PNG", "-o", "-", "-s", "8", "-m", "2", "-l", "M"],
                       input=texto.encode("utf-8"), capture_output=True, env=ENTORNO)
    if r.returncode != 0 or not r.stdout.startswith(b"\x89PNG"):
        error("No se pudo crear el QR")
    return base64.b64encode(r.stdout).decode("ascii")


def orden_clave(uuid):
    ssid, tipo, clave, oculta = red(uuid)
    datos = {"ok": True, "ssid": ssid, "tipo": tipo, "clave": clave, "oculta": oculta, "qr": ""}
    if tipo == "empresa":
        datos["nota"] = "Es una red empresarial (usuario y contraseña): no se puede compartir con QR"
    elif tipo != "abierta" and clave == "":
        datos["nota"] = "NetworkManager no tiene guardada la contraseña de esta red"
    else:
        datos["qr"] = qr_png(texto_qr(ssid, tipo, clave, oculta))
    salir(datos)


def orden_copiar(uuid):
    _, tipo, clave, _ = red(uuid)
    if clave == "":
        error("Esta red no tiene contraseña que copiar")
    try:
        # wl-copy se queda en segundo plano sirviendo el portapapeles: sin heredar nuestras tuberías
        r = subprocess.run(["wl-copy", "--sensitive"], input=clave.encode("utf-8"),
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=ENTORNO, timeout=5)
    except (OSError, subprocess.TimeoutExpired):
        error("No se pudo copiar")
    if r.returncode != 0:
        error("No se pudo copiar")
    salir({"ok": True})


# ===================== Punto de acceso =====================
PERFIL = "Punto de acceso"
AP = "ap0"
RUN = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/run/user/%d" % os.getuid(), "punto-acceso")
TRABAJO = os.path.join(RUN, "trabajo.json")
RESTAURAR = os.path.join(RUN, "restaurar.json")
CERROJO = os.path.join(RUN, "trabajo.lock")
LETRAS = "abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789"   # sin 0/O, 1/l/I


class Fallo(Exception):
    pass


def preparar_run():
    os.makedirs(RUN, mode=0o700, exist_ok=True)


def escribir_json(ruta, datos):
    tmp = ruta + ".tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        json.dump(datos, f, ensure_ascii=False)
    os.replace(tmp, ruta)


def leer_json(ruta):
    try:
        with open(ruta) as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def trabajo(fase, fin=False, fallo=False, orden=""):
    datos = leer_json(TRABAJO) or {}
    datos.update({"fase": fase, "fin": fin, "error": fallo, "hora": time.time()})
    if orden:
        datos["orden"] = orden
    escribir_json(TRABAJO, datos)


def nmcli(*args, timeout=60):
    try:
        r = subprocess.run(["nmcli", *args], capture_output=True, text=True, env=ENTORNO, timeout=timeout)
        return r.returncode, (r.stdout or "") + (r.stderr or "")
    except subprocess.TimeoutExpired:
        return 124, "timeout"


def partir(linea):
    """Campos de nmcli -t respetando los dos puntos escapados con barra."""
    campos, actual, esc = [], "", False
    for ch in linea:
        if esc:
            actual += ch
            esc = False
        elif ch == "\\":
            esc = True
        elif ch == ":":
            campos.append(actual)
            actual = ""
        else:
            actual += ch
    campos.append(actual)
    return campos


def traducir(t):
    if re.search(r"not authorized|insufficient privileges|permission", t, re.I):
        return "No tienes permiso para cambiar la red"
    if re.search(r"timeout|timed out", t, re.I):
        return "Tardó demasiado en responder"
    if re.search(r"dnsmasq", t, re.I):
        return "No se pudo repartir direcciones (dnsmasq)"
    if re.search(r"no suitable device|not available|unavailable", t, re.I):
        return "La tarjeta no está disponible para el punto de acceso"
    if re.search(r"ip configuration could not be reserved|ip-config", t, re.I):
        return "No se pudo configurar la red del punto de acceso"
    m = re.search(r"Error:\s*(.+)", t)
    return "NetworkManager no lo aceptó" + (": " + m.group(1).strip()[:160] if m else "")


def esperar(iniciar, terminar, segundos=30):
    """Corre una llamada asíncrona de libnm y devuelve su resultado."""
    bucle = GLib.MainLoop()
    res = {}

    def cb(obj, resultado, *_):
        try:
            res["v"] = terminar(obj, resultado)
        except Exception as e:  # noqa: BLE001
            res["e"] = e
        bucle.quit()

    iniciar(cb)
    GLib.timeout_add_seconds(segundos, bucle.quit)
    bucle.run()
    if "e" in res:
        raise Fallo(traducir(str(res["e"])))
    if "v" not in res:
        raise Fallo("NetworkManager tardó demasiado en responder")
    return res["v"]


def perfil():
    for c in cliente().get_connections():
        w = c.get_setting_wireless()
        sc = c.get_setting_connection()
        if w and sc and sc.get_id() == PERFIL and w.get_mode() == "ap":
            return c
    return None


SERVICIO_AP = "punto-acceso-ap0.service"


def tipo_ap():
    """Tipo de ap0 según iw ("AP", "managed"…) o "" si no existe."""
    try:
        t = subprocess.run(["iw", "dev", AP, "info"], capture_output=True, text=True,
                           env=ENTORNO, timeout=5).stdout
    except (OSError, subprocess.TimeoutExpired):
        return ""
    m = re.search(r"^\s*type (\S+)", t, re.M)
    return m.group(1) if m else ""


def preparar_ap0():
    """Deja ap0 en tipo AP. wpa_supplicant la devuelve a "managed" cada vez que se apaga el
    hotspot (también al suspender) y la tarjeta solo admite una "managed": así ap0 no levanta.
    Cambiar el tipo necesita root: lo hace punto-acceso-ap0.service, que el usuario puede
    iniciar sin contraseña por la regla de polkit 49-punto-acceso.rules. Devuelve el error o ""."""
    if tipo_ap() == "AP":
        return ""
    if not os.path.exists("/etc/systemd/system/" + SERVICIO_AP):
        return "Falta instalar el ayudante punto-acceso-ap0 (deja ap0 lista como punto de acceso)"
    r = subprocess.run(["systemctl", "--no-ask-password", "start", SERVICIO_AP],
                       capture_output=True, text=True, env=ENTORNO, timeout=30)
    if r.returncode != 0:
        t = r.stderr or ""
        if re.search(r"not found|could not be found|not loaded", t, re.I):
            return "Falta instalar el ayudante punto-acceso-ap0 (deja ap0 lista como punto de acceso)"
        if re.search(r"interactive authentication|access denied|not authorized", t, re.I):
            return "Falta la regla de polkit 49-punto-acceso.rules"
        return "No se pudo preparar ap0"
    if tipo_ap() != "AP":
        return "ap0 no quedó como punto de acceso"
    return ""


def mac_ap():
    """MAC de ap0. Debe ser distinta de la de la tarjeta (mac80211 no levanta dos iguales y
    NetworkManager intenta levantar ap0 en cuanto la gestiona, antes de aplicar la del perfil):
    la regla udev crea ap0 con 02:<resto de la MAC de la tarjeta>. Devuelve "" si choca."""
    try:
        with open("/sys/class/net/%s/address" % AP) as f:
            propia = f.read().strip().lower()
    except OSError:
        return ""
    for d in cliente().get_devices():
        if d.get_iface() != AP and (d.get_hw_address() or "").lower() == propia:
            return ""
    return propia


def construir(uuid, ssid, clave, canal, mac):
    c = NM.SimpleConnection.new()
    sc = NM.SettingConnection.new()
    sc.set_property("id", PERFIL)
    sc.set_property("uuid", uuid)
    sc.set_property("type", "802-11-wireless")
    sc.set_property("interface-name", AP)
    sc.set_property("autoconnect", False)
    c.add_setting(sc)
    sw = NM.SettingWireless.new()
    sw.set_property("ssid", GLib.Bytes.new(ssid.encode("utf-8")))
    sw.set_property("mode", "ap")
    sw.set_property("band", "bg")
    sw.set_property("channel", canal)
    if mac:
        sw.set_property("cloned-mac-address", mac)
    c.add_setting(sw)
    ss = NM.SettingWirelessSecurity.new()
    ss.set_property("key-mgmt", "wpa-psk")
    ss.set_property("proto", ["rsn"])
    ss.set_property("pairwise", ["ccmp"])
    ss.set_property("group", ["ccmp"])
    ss.set_property("psk", clave)
    c.add_setting(ss)
    s4 = NM.SettingIP4Config.new()
    s4.set_property("method", "shared")
    c.add_setting(s4)
    s6 = NM.SettingIP6Config.new()
    s6.set_property("method", "disabled")
    c.add_setting(s6)
    return c


def datos_perfil(p):
    """(ssid, clave, canal, mac) del perfil guardado."""
    w = p.get_setting_wireless()
    ssid = bytes(w.get_ssid().get_data()).decode("utf-8", "replace") if w.get_ssid() else ""
    try:
        sec = p.get_secrets(NM.SETTING_WIRELESS_SECURITY_SETTING_NAME, None)
        p.update_secrets(NM.SETTING_WIRELESS_SECURITY_SETTING_NAME, sec)
    except Exception:  # noqa: BLE001
        pass
    seg = p.get_setting_wireless_security()
    return ssid, (seg.get_psk() if seg else "") or "", w.get_channel(), w.get_cloned_mac_address() or ""


def guardar_perfil(ssid, clave, canal, mac):
    """Crea o reemplaza el perfil (la clave va dentro de la llamada D-Bus, nunca en argv)."""
    p = perfil()
    uuid = p.get_uuid() if p else NM.utils_uuid_generate()
    datos = construir(uuid, ssid, clave, canal, mac).to_dbus(NM.ConnectionSerializationFlags.ALL)
    if p:
        esperar(lambda cb: p.update2(datos, NM.SettingsUpdate2Flags.TO_DISK, None, None, cb),
                lambda o, r: o.update2_finish(r))
    else:
        esperar(lambda cb: cliente().add_connection2(datos, NM.SettingsAddConnection2Flags.TO_DISK
                                                     | NM.SettingsAddConnection2Flags.BLOCK_AUTOCONNECT,
                                                     None, False, None, cb),
                lambda o, r: o.add_connection2_finish(r))
    return uuid


def estacion_dev():
    for d in cliente().get_devices():
        if d.get_device_type() == NM.DeviceType.WIFI and d.get_iface() != AP:
            return d
    return None


def estacion():
    """{uuid, ssid, freq, canal} de la red a la que está conectada la tarjeta, o None."""
    d = estacion_dev()
    if d is None or d.get_state() != NM.DeviceState.ACTIVATED:
        return None
    ac = d.get_active_connection()
    ap = d.get_active_access_point()
    if ac is None or ap is None:
        return None
    ssid = bytes(ap.get_ssid().get_data()).decode("utf-8", "replace") if ap.get_ssid() else ""
    f = ap.get_frequency()
    return {"uuid": ac.get_uuid(), "ssid": ssid, "freq": f, "canal": NM.utils_wifi_freq_to_channel(f),
            "iface": d.get_iface()}


def canal_actual(iface):
    try:
        t = subprocess.run(["iw", "dev", iface, "info"], capture_output=True, text=True,
                           env=ENTORNO, timeout=5).stdout
    except (OSError, subprocess.TimeoutExpired):
        return 0, 0
    m = re.search(r"channel (\d+) \((\d+) MHz\)", t)
    return (int(m.group(1)), int(m.group(2))) if m else (0, 0)


def hay_24(iface, ssid):
    """¿Se ve la misma red en 2,4 GHz? Mira la lista y, si no está, vuelve a buscar una vez."""
    for rescan in ("no", "yes"):
        _, t = nmcli("-t", "-f", "SSID,FREQ", "device", "wifi", "list", "ifname", iface, "--rescan", rescan,
                     timeout=30)
        for linea in t.splitlines():
            c = partir(linea)
            if len(c) >= 2 and c[0] == ssid:
                m = re.match(r"(\d+)", c[1])
                if m and int(m.group(1)) < 2500:
                    return True
    return False


def clientes():
    try:
        t = subprocess.run(["iw", "dev", AP, "station", "dump"], capture_output=True, text=True,
                           env=ENTORNO, timeout=5).stdout
    except (OSError, subprocess.TimeoutExpired):
        return 0
    return len(re.findall(r"^Station ", t, re.M))


def ap_activo():
    d = cliente().get_device_by_iface(AP)
    if d is None:
        return False, "sin-ap0"
    p = perfil()
    ac = d.get_active_connection()
    nuestro = p is not None and ac is not None and ac.get_uuid() == p.get_uuid()
    st = d.get_state()
    if nuestro and st == NM.DeviceState.ACTIVATED:
        return True, "encendido"
    if nuestro:
        return False, "encendiendo"
    return False, "apagado"


def cerrojo():
    preparar_run()
    fd = os.open(CERROJO, os.O_RDWR | os.O_CREAT, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        os.close(fd)
        return None
    return fd


def trabajo_vivo():
    fd = cerrojo()
    if fd is None:
        return True
    os.close(fd)
    return False


def orden_estado():
    preparar_run()
    p = perfil()
    activo, estado_ap = ap_activo()
    t = leer_json(TRABAJO)
    vivo = trabajo_vivo()
    if t and not t.get("fin") and not vivo:
        t.update({"fase": "Se interrumpió", "fin": True, "error": True})
    est = estacion()
    salir({
        "ok": True,
        "ap0": os.path.exists("/sys/class/net/%s" % AP),
        "macDistinta": mac_ap() != "",
        "tipoAp": tipo_ap(),
        "huerfano": os.path.exists(RESTAURAR) and not activo and not vivo,
        "perfil": p is not None,
        "uuid": p.get_uuid() if p else "",
        "ssid": datos_perfil(p)[0] if p else "",
        "activo": activo,
        "estadoAp": estado_ap,
        "clientes": clientes() if activo else 0,
        "vigilando": vigilante_vivo() != 0,
        "canal": canal_actual(AP)[0] if activo else 0,
        "trabajando": vivo,
        "trabajo": t,
        "bandaCambiada": os.path.exists(RESTAURAR),
        "estacion": est,
    })


def orden_guardar():
    try:
        d = json.loads(sys.stdin.read() or "{}")
    except ValueError:
        error("Datos no válidos")
    nombre = str(d.get("nombre", "")).strip()
    clave = str(d.get("clave", ""))
    largo = len(nombre.encode("utf-8"))
    if largo == 0 or largo > 32:
        error("El nombre debe tener entre 1 y 32 caracteres")
    p = perfil()
    canal, mac = 0, ""
    if p:
        _, antes, canal, mac = datos_perfil(p)
        if clave == "":
            clave = antes
    if clave == "":
        clave = "".join(secrets.choice(LETRAS) for _ in range(12))
    if not (8 <= len(clave) <= 63) or any(not (32 <= ord(ch) < 127) for ch in clave):
        error("La contraseña debe tener entre 8 y 63 caracteres, sin tildes ni ñ")
    try:
        uuid = guardar_perfil(nombre, clave, canal, mac)
    except Fallo as e:
        error(str(e))
    activo, _ = ap_activo()
    salir({"ok": True, "uuid": uuid, "aplicarAlEncender": activo})


def volver_banda():
    """Deshace el paso a 2,4 GHz (si lo hubo) y reconecta a la banda de antes."""
    r = leer_json(RESTAURAR)
    if not r:
        return ""
    trabajo("Volviendo a tu banda de antes…")
    aviso = ""
    cod, t = nmcli("connection", "modify", "--temporary", "uuid", r["uuid"], "802-11-wireless.band", r.get("banda", ""))
    if cod != 0:
        aviso = "No se pudo devolver la banda de tu red (se arregla al reiniciar)"
    else:
        # Volver a tu red de antes, también si entretanto se conectó a otra (p. ej. tras suspender)
        dev = estacion_dev()
        if dev is not None and dev.get_state() >= NM.DeviceState.DISCONNECTED:
            trabajo("Volviendo a tu red de antes (unos segundos sin conexión)…")
            cod, t = nmcli("--wait", "45", "connection", "up", "uuid", r["uuid"], "ifname", dev.get_iface(), timeout=60)
            if cod != 0:
                aviso = "Tu Wi-Fi no volvió a tu red de antes: " + traducir(t)
    try:
        os.unlink(RESTAURAR)
    except OSError:
        pass
    return aviso


def soltar_ap():
    p = perfil()
    if p:
        nmcli("connection", "down", "uuid", p.get_uuid(), timeout=30)
    nmcli("device", "set", AP, "managed", "no", timeout=15)
    preparar_ap0()      # wpa_supplicant la dejó en "managed": la próxima vez no levantaría


def _encender():
    if not os.path.exists("/sys/class/net/%s" % AP):
        raise Fallo("Falta la interfaz ap0: instala la regla 90-punto-de-acceso.rules")
    # Antes de tocar tu conexión: ap0 en tipo AP y con su propia MAC
    malo = preparar_ap0()
    if malo:
        raise Fallo(malo)
    mac = mac_ap()
    if mac == "":
        raise Fallo("ap0 tiene la misma MAC que tu Wi-Fi: hace falta la regla nueva (crea ap0 con otra MAC)")
    p = perfil()
    if p is None:
        raise Fallo("Primero pon un nombre y una contraseña")
    ssid, clave, _, _ = datos_perfil(p)
    if clave == "":
        raise Fallo("NetworkManager no dio la contraseña del punto de acceso")
    est = estacion()
    canal = 0
    if est:
        if est["freq"] > 2500:
            trabajo("Buscando tu red en 2,4 GHz…")
            if not hay_24(est["iface"], est["ssid"]):
                raise Fallo("Tu red «%s» solo está en 5 GHz, y ahí la tarjeta no puede dar punto de acceso "
                            "sin desconectarte" % est["ssid"])
            _, banda = nmcli("-g", "802-11-wireless.band", "connection", "show", "uuid", est["uuid"])
            escribir_json(RESTAURAR, {"uuid": est["uuid"], "banda": banda.strip()})
            trabajo("Pasando tu Wi-Fi a 2,4 GHz (unos segundos sin conexión)…")
            cod, t = nmcli("connection", "modify", "--temporary", "uuid", est["uuid"], "802-11-wireless.band", "bg")
            if cod != 0:
                raise Fallo(traducir(t))
            cod, t = nmcli("--wait", "45", "connection", "up", "uuid", est["uuid"], "ifname", est["iface"], timeout=60)
            if cod != 0:
                raise Fallo("Tu red no se conectó en 2,4 GHz: " + traducir(t))
        canal = canal_actual(est["iface"])[0]
        if canal == 0 or canal > 14:
            raise Fallo("No se pudo saber el canal de tu Wi-Fi")
    trabajo("Encendiendo el punto de acceso…")
    levantar_ap(ssid, clave, canal, mac)


def levantar_ap(ssid, clave, canal, mac):
    """Guarda el perfil y levanta ap0 (ya en tipo AP, sin gestionar)."""
    guardar_perfil(ssid, clave, canal, mac)
    cod, t = nmcli("device", "set", AP, "managed", "yes", timeout=15)
    if cod != 0:
        raise Fallo(traducir(t))
    for _ in range(20):                     # ap0 pasa de unmanaged a disconnected
        _, st = nmcli("-g", "GENERAL.STATE", "device", "show", AP, timeout=5)
        if st.strip().startswith(("30", "100")):
            break
        time.sleep(0.25)
    p = perfil()
    cod, t = nmcli("--wait", "30", "connection", "up", "uuid", p.get_uuid(), "ifname", AP, timeout=45)
    if cod != 0:
        raise Fallo(traducir(t))


def orden_encender():
    fd = cerrojo()
    if fd is None:
        error("Ya se está encendiendo o apagando")
    trabajo("Preparando…", orden="encender")
    try:
        _encender()
    except Fallo as e:
        if os.environ.get("WIFI_COMPARTIR_PRUEBA_SIN_DESHACER") == "1":
            # Solo para pruebas a mano: dejarlo como quedó y deshacer después con "hotspot apagar"
            trabajo(str(e) + ". Sin deshacer (prueba): usa «hotspot apagar»", fin=True, fallo=True)
            error(str(e))
        trabajo("Deshaciendo…")
        soltar_ap()
        aviso = volver_banda()
        trabajo(str(e) + (". " + aviso if aviso else ""), fin=True, fallo=True)
        error(str(e))
    with open(INICIO, "w") as f:
        f.write(str(time.time()))
    lanzar_vigilante()
    trabajo("Encendido", fin=True)
    salir({"ok": True})


def orden_nueva_clave():
    """Contraseña nueva inventada. Si está encendido, lo reinicia: todos los dispositivos
    se desconectan y solo vuelve quien tenga la nueva (QR nuevo). No toca tu conexión."""
    fd = cerrojo()
    if fd is None:
        error("Ya se está encendiendo o apagando")
    p = perfil()
    if p is None:
        error("No hay punto de acceso configurado")
    ssid, _, canal, mac = datos_perfil(p)
    clave = "".join(secrets.choice(LETRAS) for _ in range(12))
    activo, _ = ap_activo()
    if not activo:
        try:
            guardar_perfil(ssid, clave, canal, mac)
        except Fallo as e:
            trabajo(str(e), fin=True, fallo=True, orden="nuevaClave")
            error(str(e))
        trabajo("Contraseña cambiada", fin=True, orden="nuevaClave")
        salir({"ok": True, "reiniciado": False})
    trabajo("Cambiando la contraseña y desconectando a todos…", orden="nuevaClave")
    try:
        soltar_ap()                       # baja ap0, la suelta y la deja otra vez en tipo AP
        malo = preparar_ap0()
        if malo:
            raise Fallo(malo)
        est = estacion()
        if est:                           # mismo canal que tu Wi-Fi (no se toca)
            canal = canal_actual(est["iface"])[0] or canal
        levantar_ap(ssid, clave, canal, mac_ap() or mac)
    except Fallo as e:
        # Sin hotspot: tu Wi-Fi sigue igual; volver a tu banda como al apagar
        soltar_ap()
        aviso = volver_banda()
        trabajo("No se pudo reiniciar el punto de acceso: " + str(e) + (". " + aviso if aviso else ""),
                fin=True, fallo=True)
        error(str(e))
    with open(INICIO, "w") as f:
        f.write(str(time.time()))
    lanzar_vigilante()                    # por si se cerró durante el reinicio (tiene su cerrojo)
    trabajo("Contraseña cambiada: escanea el QR nuevo", fin=True)
    salir({"ok": True, "reiniciado": True})


def orden_apagar():
    fd = cerrojo()
    if fd is None:
        error("Ya se está encendiendo o apagando")
    trabajo("Apagando…", orden="apagar")
    parar_vigilante()
    soltar_ap()
    aviso = volver_banda()
    trabajo(aviso or "Apagado", fin=True, fallo=bool(aviso))
    salir({"ok": True, "aviso": aviso})


# ----- Dispositivos conectados -----
INICIO = os.path.join(RUN, "inicio")          # hora de encendido (para leer el registro desde ahí)
VIGILAR_PID = os.path.join(RUN, "vigilar.pid")
VIGILAR_LOCK = os.path.join(RUN, "vigilar.lock")
AJUSTES = os.path.expanduser("~/.config/quickshell/ajustes/ajustes.json")


def estaciones():
    """Bloques de "iw dev ap0 station dump" → {mac: {...}} (salida de iw: no depende del idioma)."""
    try:
        t = subprocess.run(["iw", "dev", AP, "station", "dump"], capture_output=True, text=True,
                           env=ENTORNO, timeout=5).stdout
    except (OSError, subprocess.TimeoutExpired):
        return {}
    res, actual = {}, None
    for linea in t.splitlines():
        m = re.match(r"^Station ([0-9a-f:]{17})", linea)
        if m:
            actual = {"mac": m.group(1), "senal": None, "conectado": 0, "recibido": 0, "enviado": 0,
                      "inactivo": 0, "autorizado": False}
            res[actual["mac"]] = actual
            continue
        if actual is None:
            continue
        clave, _, valor = linea.strip().partition(":")
        valor = valor.strip()
        num = re.match(r"-?\d+", valor)
        if clave == "signal avg" and num:
            actual["senal"] = int(num.group(0))
        elif clave == "signal" and num and actual["senal"] is None:
            actual["senal"] = int(num.group(0))
        elif clave == "connected time" and num:
            actual["conectado"] = int(num.group(0))
        elif clave == "rx bytes" and num:
            actual["enviado"] = int(num.group(0))      # lo que el dispositivo envió (subida)
        elif clave == "tx bytes" and num:
            actual["recibido"] = int(num.group(0))     # lo que el dispositivo recibió (bajada)
        elif clave == "inactive time" and num:
            actual["inactivo"] = int(num.group(0))
        elif clave == "authorized":
            actual["autorizado"] = valor == "yes"
    return res


def vecinos():
    """IP de cada MAC en ap0 (ip -j: JSON, no depende del idioma)."""
    try:
        t = subprocess.run(["ip", "-j", "-4", "neigh", "show", "dev", AP], capture_output=True, text=True,
                           env=ENTORNO, timeout=5).stdout
        return {v.get("lladdr", "").lower(): v.get("dst", "") for v in json.loads(t or "[]") if v.get("lladdr")}
    except (OSError, subprocess.TimeoutExpired, ValueError):
        return {}


def concesiones():
    """{mac: (ip, nombre)} de las líneas DHCPACK de dnsmasq desde que se encendió el hotspot."""
    try:
        with open(INICIO) as f:
            desde = "@%d" % int(float(f.read().strip()))
    except (OSError, ValueError):
        desde = "-6h"
    try:
        t = subprocess.run(["journalctl", "-q", "--no-pager", "-o", "json", "-t", "dnsmasq-dhcp",
                            "--since", desde], capture_output=True, text=True, env=ENTORNO, timeout=10).stdout
    except (OSError, subprocess.TimeoutExpired):
        return {}
    res = {}
    for linea in t.splitlines():
        try:
            m = json.loads(linea).get("MESSAGE", "")
        except ValueError:
            continue
        if isinstance(m, list):
            m = bytes(m).decode("utf-8", "replace")
        p = str(m).split()
        if len(p) >= 3 and p[0] == "DHCPACK(%s)" % AP and re.match(r"[0-9a-f:]{17}$", p[2]):
            res[p[2].lower()] = (p[1], " ".join(p[3:]).strip())
    return res


def dispositivos():
    est = estaciones()
    if not est:
        return []
    ips = vecinos()
    dhcp = concesiones()
    lista = []
    for mac, d in est.items():
        ip_dhcp, nombre = dhcp.get(mac, ("", ""))
        d["ip"] = ips.get(mac) or ip_dhcp
        d["nombre"] = nombre
        # Bit "administrada localmente": MAC inventada por el dispositivo (privacidad)
        d["macAleatoria"] = bool(int(mac[:2], 16) & 0x02)
        lista.append(d)
    lista.sort(key=lambda x: -x["conectado"])
    return lista


def orden_dispositivos():
    salir({"ok": True, "dispositivos": dispositivos()})


def avisos_activados():
    try:
        with open(AJUSTES) as f:
            return json.load(f).get("avisos.puntoAcceso", True) is not False
    except (OSError, ValueError):
        return True


def escapar_aviso(t):
    return t.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def avisar(titulo, cuerpo):
    if not avisos_activados():
        return
    try:
        subprocess.run(["notify-send", "-a", "Punto de acceso", "-i", "network-wireless-hotspot",
                        "-h", "string:x-hola-destino:ajustes:red", titulo, escapar_aviso(cuerpo)],
                       stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                       env=ENTORNO, timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        pass


def ap_sigue():
    """¿Sigue encendido? Con nmcli (un NM.Client sin bucle de GLib no se actualiza)."""
    cod, t = nmcli("-g", "GENERAL.STATE", "device", "show", AP, timeout=10)
    return cod == 0 and t.strip().startswith("100")


def vigilante_vivo():
    try:
        with open(VIGILAR_PID) as f:
            pid = int(f.read().strip())
        with open("/proc/%d/cmdline" % pid, "rb") as f:
            return pid if b"vigilar" in f.read() else 0
    except (OSError, ValueError):
        return 0


def orden_vigilar():
    import selectors
    import signal
    # SIGTERM (apagar) → salir por el finally: cerrar iw event y borrar el pid
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    preparar_run()
    fd = os.open(VIGILAR_LOCK, os.O_RDWR | os.O_CREAT, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        sys.exit(0)                       # ya hay uno
    with open(VIGILAR_PID, "w") as f:
        f.write(str(os.getpid()))
    ev = subprocess.Popen(["iw", "event"], stdout=subprocess.PIPE, stdin=subprocess.DEVNULL,
                          stderr=subprocess.DEVNULL, text=True, env=ENTORNO)
    nombres = {}                          # mac -> nombre visible (para el aviso de desconexión)
    for d in dispositivos():
        nombres[d["mac"]] = d["nombre"] or "Dispositivo desconocido"
    sel = selectors.DefaultSelector()
    sel.register(ev.stdout, selectors.EVENT_READ)
    patron = re.compile(r"^%s\b.*\b(new|del) station ([0-9a-f:]{17})" % re.escape(AP))
    try:
        while True:
            if not sel.select(timeout=20):
                if not ap_sigue():
                    break
                continue
            linea = ev.stdout.readline()
            if linea == "":
                break
            m = patron.match(linea.strip())
            if not m:
                continue
            tipo, mac = m.group(1), m.group(2).lower()
            if tipo == "new":
                ip, nombre = "", ""
                for _ in range(16):       # dar tiempo al DHCP (nombre e IP)
                    time.sleep(0.5)
                    ip, nombre = concesiones().get(mac, ("", ""))
                    ip = vecinos().get(mac) or ip
                    if ip:
                        break
                visible = nombre or "Dispositivo desconocido"
                nombres[mac] = visible
                avisar("Se conectó al punto de acceso", visible + (" · " + ip if ip else ""))
            else:
                visible = nombres.pop(mac, "Dispositivo desconocido")
                if ap_sigue():
                    avisar("Se desconectó del punto de acceso", visible)
    finally:
        ev.terminate()
        try:
            os.unlink(VIGILAR_PID)
        except OSError:
            pass


def lanzar_vigilante():
    subprocess.Popen([os.path.abspath(__file__), "hotspot", "vigilar"], start_new_session=True,
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                     close_fds=True)


def parar_vigilante():
    pid = vigilante_vivo()
    if pid:
        try:
            os.kill(pid, 15)
        except OSError:
            pass


def main():
    a = sys.argv[1:]
    if len(a) == 2 and a[0] == "hotspot":
        try:
            {"estado": orden_estado, "guardar": orden_guardar, "encender": orden_encender,
             "apagar": orden_apagar, "dispositivos": orden_dispositivos, "vigilar": orden_vigilar,
             "nueva-clave": orden_nueva_clave}.get(a[1], lambda: None)()
        except Fallo as e:
            error(str(e))
    if len(a) == 2 and a[0] == "clave":
        orden_clave(a[1])
    if len(a) == 2 and a[0] == "copiar":
        orden_copiar(a[1])
    error("Uso: wifi-compartir.py clave|copiar <uuid> | hotspot estado|guardar|encender|apagar|dispositivos|vigilar|nueva-clave")


if __name__ == "__main__":
    main()
