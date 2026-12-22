"""Inicio de Dupla con salidas parciales de iproute2."""
import json
from pathlib import Path
import sys
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import escritorio as app
import dupla as d


class Startup(unittest.TestCase):
    def test_empty_rows_before_wifi(self):
        rows = [{}, None, {"ifname":None}, {"ifname":"eth1","addr_info":None},
                {"ifname":"docker0","addr_info":[{"local":"172.17.0.1"}]},
                {"ifname":"wlan0","link_type":"ether",
                 "addr_info":[None, {}, {"local":"fe80::1"},
                              {"local":"10.8.0.2","prefixlen":24}]}, {}]
        route = [{}, {"dev":"wlan0","prefsrc":"10.8.0.2"}]
        with patch.object(Path,"exists",lambda path:"wlan0" in path.parts), \
             patch.object(d,"run",side_effect=list(map(json.dumps,[rows,route,rows]))):
            hub = app.Hub()
            self.assertEqual(hub.ips,["10.8.0.2"])
            self.assertEqual(d.route("10.8.0.3"),("10.8.0.2","wlan0"))

    def test_no_valid_interfaces(self):
        with patch.object(d,"run",return_value='[{},{"ifname":""}]'):
            hub = app.Hub()
            self.assertEqual(hub.status()["ips"],[])
            self.assertTrue(hub.note)
            with self.assertRaises(ValueError):
                d.route("10.8.0.2")

    def test_firefox_fallback(self):
        hub=Mock()
        hub.dead.is_set.return_value=False
        hub.loaded.wait.side_effect=[False,True]
        hub.loaded.is_set.return_value=False
        with patch.object(app.webbrowser,"open",return_value=False), \
             patch.object(app.shutil,"which",return_value="/usr/bin/firefox"), \
             patch.object(app.subprocess,"Popen") as proc:
            app.open_browser(hub,"http://localhost/","auto")
            self.assertEqual(proc.call_args.args[0],["/usr/bin/firefox","--new-tab","http://localhost/"])

    def test_loaded_or_manual_never_opens_second_browser(self):
        hub=Mock()
        hub.loaded.wait.return_value=True
        with patch.object(app.webbrowser,"open"),patch.object(app.subprocess,"Popen") as proc:
            app.open_browser(hub,"http://localhost/","auto")
            app.open_browser(hub,"http://localhost/","manual")
            proc.assert_not_called()
