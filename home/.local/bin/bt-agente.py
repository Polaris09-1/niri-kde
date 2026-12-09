#!/usr/bin/env python3
"""bt-agente.py — agente Bluetooth propio para la barra (hola/AgenteBluetooth.qml), por D-Bus con BlueZ.

Reemplaza a «bluetoothctl --agent»: no hay que leer su salida (cambia con cada versión y su idioma).
Se registra como agente por defecto con capacidad KeyboardDisplay y habla con la barra por líneas JSON:

  stdout (eventos):
    {"ev": "listo"}
    {"ev": "pide", "id": 3, "tipo": "confirmar|autorizar|pin|mostrar", "mac", "nombre", "codigo", "escritas", "servicio", "teclado"}
    {"ev": "cancelado"}                              BlueZ retiró la pregunta (tiempo, el otro canceló)
    {"ev": "fin", "op": "pair|connect|disconnect|remove", "mac", "ok": true|false, "error": "org.bluez.Error.X: texto"}
    {"ev": "estado", "op", "mac", "texto"}           paso intermedio ("buscando el dispositivo…")
  stdin (órdenes, una por línea):
    responder <id> si|no [pin]   ·  cancelar <MAC>  ·  emparejar <MAC>  ·  conectar <MAC>  ·  desconectar <MAC>  ·  olvidar <MAC>
    buscar si|no                 (búsqueda clásica + baja energía: SetDiscoveryFilter Transport=auto)

Al emparejar: si BlueZ ya no tiene el dispositivo (se borra 30 s después de dejar de buscar), busca hasta
25 s a que reaparezca. Tras emparejar: Trusted=true (confianza automática) y Connect.
Teclados con emparejamiento antiguo (RequestPinCode): se inventa un PIN de 6 cifras, se muestra para
escribirlo en el teclado y se devuelve a BlueZ.
"""
import json
import os
import random
import sys

from gi.repository import Gio, GLib

BUS = "org.bluez"
RUTA = "/org/bluez/agente_hola"
XML = """
<node>
  <interface name="org.bluez.Agent1">
    <method name="Release"/>
    <method name="RequestPinCode"><arg type="o" direction="in"/><arg type="s" direction="out"/></method>
    <method name="DisplayPinCode"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
    <method name="RequestPasskey"><arg type="o" direction="in"/><arg type="u" direction="out"/></method>
    <method name="DisplayPasskey"><arg type="o" direction="in"/><arg type="u" direction="in"/><arg type="q" direction="in"/></method>
    <method name="RequestConfirmation"><arg type="o" direction="in"/><arg type="u" direction="in"/></method>
    <method name="RequestAuthorization"><arg type="o" direction="in"/></method>
    <method name="AuthorizeService"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
    <method name="Cancel"/>
  </interface>
</node>
"""

bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
pendientes = {}      # id -> (invocación, tipo, pin propio)
siguiente_id = [1]
adaptador = [None]
buscando = [False]


def emitir(**d):
    sys.stdout.write(json.dumps(d, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def llamar(ruta, interfaz, metodo, args=None, tipo=None, cb=None, timeout=25000):
    """Llamada a BlueZ; con cb es asíncrona: cb(resultado | None, error | None)."""
    if cb is None:
        return bus.call_sync(BUS, ruta, interfaz, metodo, args, tipo, Gio.DBusCallFlags.NONE, timeout, None)

    def hecho(b, res):
        try:
            cb(b.call_finish(res), None)
        except GLib.Error as e:
            cb(None, e)
    bus.call(BUS, ruta, interfaz, metodo, args, tipo, Gio.DBusCallFlags.NONE, timeout, None, hecho)


def objetos():
    r = llamar("/", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects", None, GLib.VariantType("(a{oa{sa{sv}}})"))
    return r.unpack()[0]


def buscar_adaptador():
    for ruta, ifs in objetos().items():
        if "org.bluez.Adapter1" in ifs:
            return ruta
    return None


def ruta_de(mac):
    return f"{adaptador[0]}/dev_{mac.upper().replace(':', '_')}"


def props(ruta):
    try:
        r = llamar(ruta, "org.freedesktop.DBus.Properties", "GetAll", GLib.Variant("(s)", ("org.bluez.Device1",)),
                   GLib.VariantType("(a{sv})"))
        return r.unpack()[0]
    except GLib.Error:
        return {}


def es_teclado(p):
    icono = p.get("Icon", "")
    clase = p.get("Class", 0)
    apariencia = p.get("Appearance", 0)
    return "keyboard" in icono or (clase & 0x1F40) == 0x540 or apariencia == 0x03C1


def error_texto(e):
    if e is None:
        return ""
    nombre = Gio.DBusError.get_remote_error(e) or ""
    msg = Gio.DBusError.strip_remote_error(e) if nombre else e.message
    return f"{nombre}: {msg}" if nombre else msg


# ===== Agente =====
def preguntar(inv, tipo, ruta, codigo="", escritas=0, servicio="", pin_propio=None):
    p = props(ruta)
    i = siguiente_id[0]
    siguiente_id[0] += 1
    if inv is not None:
        pendientes[i] = (inv, tipo, pin_propio)
    emitir(ev="pide", id=i, tipo=tipo, mac=p.get("Address", ""), nombre=p.get("Alias") or p.get("Name") or p.get("Address", ""),
           codigo=codigo, escritas=escritas, servicio=servicio, teclado=es_teclado(p))
    return i


def al_llamar(conn, remitente, ruta, interfaz, metodo, params, inv):
    a = params.unpack()
    if metodo == "Release" or metodo == "Cancel":
        for i, (v, _, _) in list(pendientes.items()):
            v.return_dbus_error("org.bluez.Error.Canceled", "Canceled")
        pendientes.clear()
        emitir(ev="cancelado")
        inv.return_value(None)
    elif metodo == "RequestPinCode":
        p = props(a[0])
        if es_teclado(p):
            # Emparejamiento antiguo de teclado: se inventa el PIN, se muestra y se devuelve ya
            pin = "%06d" % random.randint(0, 999999)
            preguntar(None, "mostrar", a[0], codigo=pin)
            inv.return_value(GLib.Variant("(s)", (pin,)))
        else:
            preguntar(inv, "pin", a[0])
    elif metodo == "RequestPasskey":
        preguntar(inv, "pin", a[0])
    elif metodo == "DisplayPinCode":
        preguntar(None, "mostrar", a[0], codigo=a[1])
        inv.return_value(None)
    elif metodo == "DisplayPasskey":
        preguntar(None, "mostrar", a[0], codigo="%06d" % a[1], escritas=a[2])
        inv.return_value(None)
    elif metodo == "RequestConfirmation":
        preguntar(inv, "confirmar", a[0], codigo="%06d" % a[1])
    elif metodo == "RequestAuthorization":
        preguntar(inv, "autorizar", a[0])
    elif metodo == "AuthorizeService":
        p = props(a[0])
        if p.get("Trusted") and p.get("Paired"):
            inv.return_value(None)           # de confianza: sin preguntar
        else:
            preguntar(inv, "autorizar", a[0], servicio=a[1])
    else:
        inv.return_dbus_error("org.bluez.Error.Rejected", "Desconocido")


def responder(i, si, pin=""):
    d = pendientes.pop(i, None)
    if not d:
        return
    inv, tipo, _ = d
    if not si:
        inv.return_dbus_error("org.bluez.Error.Rejected", "Rechazado")
    elif tipo == "pin":
        nombre = inv.get_method_name()
        if nombre == "RequestPasskey":
            try:
                inv.return_value(GLib.Variant("(u)", (int(pin or "0"),)))
            except ValueError:
                inv.return_dbus_error("org.bluez.Error.Rejected", "PIN no numérico")
        else:
            inv.return_value(GLib.Variant("(s)", (pin,)))
    else:
        inv.return_value(None)


# ===== Órdenes =====
def poner_busqueda(si):
    if si and not buscando[0]:
        try:
            filtro = {"Transport": GLib.Variant("s", "auto"), "DuplicateData": GLib.Variant("b", False)}
            llamar(adaptador[0], "org.bluez.Adapter1", "SetDiscoveryFilter", GLib.Variant("(a{sv})", (filtro,)))
        except GLib.Error:
            pass
        try:
            llamar(adaptador[0], "org.bluez.Adapter1", "StartDiscovery")
            buscando[0] = True
        except GLib.Error as e:
            if "InProgress" in str(e):
                buscando[0] = True
    elif not si and buscando[0]:
        try:
            llamar(adaptador[0], "org.bluez.Adapter1", "StopDiscovery")
        except GLib.Error:
            pass
        buscando[0] = False


def existe(ruta):
    return bool(props(ruta))


def emparejar(mac, intentos=0):
    ruta = ruta_de(mac)
    if not existe(ruta):
        if intentos == 0:
            emitir(ev="estado", op="pair", mac=mac, texto="Buscando el dispositivo…")
            poner_busqueda(True)
        if intentos >= 25:
            emitir(ev="fin", op="pair", mac=mac, ok=False, error="org.bluez.Error.DoesNotExist: no apareció al buscar")
            return
        GLib.timeout_add(1000, lambda: (emparejar(mac, intentos + 1), False)[1])
        return

    def tras_emparejar(r, e):
        if e is not None and "AlreadyExists" not in str(e):
            emitir(ev="fin", op="pair", mac=mac, ok=False, error=error_texto(e))
            return
        # Confianza automática y conexión
        try:
            llamar(ruta, "org.freedesktop.DBus.Properties", "Set",
                   GLib.Variant("(ssv)", ("org.bluez.Device1", "Trusted", GLib.Variant("b", True))))
        except GLib.Error:
            pass
        llamar(ruta, "org.bluez.Device1", "Connect", None, None,
               lambda r2, e2: emitir(ev="fin", op="pair", mac=mac, ok=True, error=error_texto(e2) if e2 else ""), 30000)
    llamar(ruta, "org.bluez.Device1", "Pair", None, None, tras_emparejar, 90000)


def orden(linea):
    p = linea.strip().split()
    if not p:
        return
    o = p[0]
    if o == "responder" and len(p) >= 3:
        responder(int(p[1]), p[2] == "si", p[3] if len(p) > 3 else "")
    elif o == "buscar" and len(p) >= 2:
        poner_busqueda(p[1] == "si")
    elif o == "cancelar" and len(p) >= 2:
        # Cancela un emparejamiento en curso (p. ej. mientras se muestra el código para escribirlo)
        llamar(ruta_de(p[1].upper()), "org.bluez.Device1", "CancelPairing", None, None, lambda r, e: None)
    elif o in ("emparejar", "conectar", "desconectar", "olvidar") and len(p) >= 2:
        mac = p[1].upper()
        ruta = ruta_de(mac)
        if o == "emparejar":
            emparejar(mac)
        elif o == "conectar":
            def fin_c(r, e, mac=mac, ruta=ruta):
                if e is None:
                    try:
                        llamar(ruta, "org.freedesktop.DBus.Properties", "Set",
                               GLib.Variant("(ssv)", ("org.bluez.Device1", "Trusted", GLib.Variant("b", True))))
                    except GLib.Error:
                        pass
                emitir(ev="fin", op="connect", mac=mac, ok=e is None, error=error_texto(e))
            llamar(ruta, "org.bluez.Device1", "Connect", None, None, fin_c, 30000)
        elif o == "desconectar":
            llamar(ruta, "org.bluez.Device1", "Disconnect", None, None,
                   lambda r, e: emitir(ev="fin", op="disconnect", mac=mac, ok=e is None, error=error_texto(e)))
        else:
            llamar(adaptador[0], "org.bluez.Adapter1", "RemoveDevice", GLib.Variant("(o)", (ruta,)), None,
                   lambda r, e: emitir(ev="fin", op="remove", mac=mac, ok=e is None, error=error_texto(e)))


def leer_stdin(fuente, condicion):
    if condicion & (GLib.IO_HUP | GLib.IO_ERR):
        bucle.quit()
        return False
    linea = sys.stdin.readline()
    if linea == "":
        bucle.quit()
        return False
    try:
        orden(linea)
    except Exception as e:                       # una orden mala no tumba al agente
        emitir(ev="error", texto=str(e))
    return True


def main():
    adaptador[0] = buscar_adaptador()
    if not adaptador[0]:
        emitir(ev="error", texto="No hay adaptador Bluetooth")
        return 1
    # BT_AGENTE_PRUEBA=1: no se registra como agente (para probar órdenes sin quitarle el puesto al de la barra)
    prueba = os.environ.get("BT_AGENTE_PRUEBA") == "1"
    if not prueba:
        info = Gio.DBusNodeInfo.new_for_xml(XML)
        bus.register_object(RUTA, info.interfaces[0], al_llamar, None, None)
        llamar("/org/bluez", "org.bluez.AgentManager1", "RegisterAgent", GLib.Variant("(os)", (RUTA, "KeyboardDisplay")))
        llamar("/org/bluez", "org.bluez.AgentManager1", "RequestDefaultAgent", GLib.Variant("(o)", (RUTA,)))
    emitir(ev="listo")
    GLib.io_add_watch(sys.stdin.fileno(), GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR, leer_stdin)
    bucle.run()
    poner_busqueda(False)
    if prueba:
        return 0
    try:
        llamar("/org/bluez", "org.bluez.AgentManager1", "UnregisterAgent", GLib.Variant("(o)", (RUTA,)))
    except GLib.Error:
        pass
    return 0


bucle = GLib.MainLoop()
if __name__ == "__main__":
    sys.exit(main())
