"""El perfil se selecciona por el dispositivo gráfico disponible."""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]


class GraphicsTests(unittest.TestCase):
    def probe(self, devices):
        with TemporaryDirectory() as tmp:
            for i, (vendor, driver) in enumerate(devices):
                device = Path(tmp) / f"renderD{128 + i}" / "device"
                device.mkdir(parents=True)
                (device / "vendor").write_text(vendor + "\n")
                driver_dir = Path(tmp) / driver
                driver_dir.mkdir(exist_ok=True)
                (device / "driver").symlink_to(driver_dir)
            return subprocess.run(
                ["bash", ROOT / "scripts/check-intel.sh", tmp], check=False
            ).returncode

    def test_intel(self):
        for driver in ("xe", "i915"):
            self.assertEqual(self.probe([("0x8086", driver)]), 0)

    def test_multiple_devices(self):
        self.assertEqual(self.probe([("0x1002", "amdgpu"), ("0x8086", "xe")]), 0)

    def test_unsupported(self):
        for devices in ([], [("0x1002", "amdgpu")], [("0x8086", "unknown")],
                        [("0x1234", "i915")]):
            self.assertEqual(self.probe(devices), 1)
