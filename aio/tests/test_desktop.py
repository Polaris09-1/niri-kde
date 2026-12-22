import contextlib
import io
import json
from pathlib import Path
import os
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
import desktop


class DesktopTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.work = Path(temp.name)
        self.src = self.work / 'src'
        self.file = self.src / 'home' / desktop.KEY
        self.file.parent.mkdir(parents=True)
        self.file.write_text('spawn "@HOME@/test"\n')
        (self.src / 'archivos.txt').write_text(desktop.KEY+'\n')
        self.home = self.work / 'home'
        self.local = self.home / desktop.KEY
        self.local.parent.mkdir(parents=True)
        self.local.write_text('spawn "' + str(self.home) + '/test"\n')

    def compare(self):
        with contextlib.redirect_stdout(io.StringIO()):
            return desktop.compare(self.src, self.home)

    def gallery(self, data):
        file = self.src / "home/.config/quickshell/galeria/ajustes.json"
        file.parent.mkdir(parents=True)
        file.write_text(json.dumps(data))
        return file

    def test_gallery_private_defaults(self):
        file = self.gallery(dict(seccion18=True, whTamano="4k", whDifuminar=False,
                                 whDifuminarExpuesto=False, adultos=True, wh18=True,
                                 desbloqueado18=True, private_value="discard"))
        desktop.configure_gallery(self.src)
        self.assertEqual(json.loads(file.read_text()), dict(seccion18=False, whTamano="4k",
                         whDifuminar=True, whDifuminarExpuesto=True))
        before = file.read_bytes()
        desktop.configure_gallery(self.src)
        self.assertEqual(file.read_bytes(), before)

    def test_gallery_invalid_schema(self):
        file = self.gallery({"otro": 1})
        before = file.read_bytes()
        with self.assertRaises(ValueError):
            desktop.configure_gallery(self.src)
        self.assertEqual(file.read_bytes(), before)

    def test_gallery_rejects_symlink(self):
        file = self.gallery({})
        file.unlink()
        file.symlink_to(self.local)
        before = self.local.read_bytes()
        with self.assertRaises(ValueError):
            desktop.configure_gallery(self.src)
        self.assertEqual(self.local.read_bytes(), before)

    def test_gallery_compare_preserves_local(self):
        file = self.gallery(dict(seccion18=False))
        rel = file.relative_to(self.src / "home")
        (self.src / "archivos.txt").write_text(str(rel) + "\n")
        dest = self.home / rel
        dest.parent.mkdir(parents=True)
        dest.write_bytes(file.read_bytes())
        self.assertEqual(self.compare()["igual"], 1)
        desktop.configure_gallery(self.src)
        self.assertEqual(self.compare()["distinto"], 1)
        self.assertIs(json.loads(dest.read_text())["seccion18"], False)

    def test_markers(self):
        self.assertEqual(self.compare()['igual'], 1)

    def test_keep_local_modification(self):
        self.local.write_text('mi configuración local')
        self.assertEqual(self.compare()['distinto'], 1)
        self.assertEqual(self.local.read_text(), 'mi configuración local')

    def test_do_not_recreate_absent_file(self):
        self.local.unlink()
        self.assertEqual(self.compare()['ausente'], 1)
        self.assertFalse(self.local.exists())

    def test_reject_escape(self):
        (self.src/'archivos.txt').write_text('.config/../../otro')
        with self.assertRaises(ValueError):
            self.compare()

    def test_symlink_outside(self):
        self.file.unlink()
        self.file.symlink_to(self.local)
        with self.assertRaises(ValueError):
            self.compare()

    def test_immutable_reference(self):
        with self.assertRaises(ValueError):
            desktop.fetch(self.work/'tmp', 'invalid', 'main')

    def test_manifest(self):
        names = desktop.package_names(ROOT/'profiles/niri-packages.txt', ROOT/'profiles/aio-packages.txt')
        self.assertTrue({'niri','quickshell','matugen','sddm','intel-media-driver','lan-mouse',
                         'xdg-desktop-portal-gnome','xdg-desktop-portal-gtk'}.issubset(names))
        self.assertFalse(set(names) & {'plasma-desktop','cuda','nvidia-open','xdg-desktop-portal-kde'})
        self.assertEqual(len(names), len(set(names)))

    def test_reject_bad_packages(self):
        f = self.work / 'bad'
        f.write_text('niri --overwrite')
        with self.assertRaises(ValueError):
            desktop.package_names(f)

    def test_no_shortcut_override(self):
        self.assertNotIn('Shortcut', (ROOT/'profiles/niri-aio.desktop').read_text())
        diff = (ROOT/'profiles/intel-video.patch').read_text()
        self.assertEqual([l for l in diff.splitlines() if l.startswith('+++ ')],
                         ['+++ b/home/.local/bin/fondo-arrancar.sh','+++ b/home/.local/bin/fondo-optimizar.sh'])

    def test_safe_default(self):
        before = self.local.read_bytes()
        result = subprocess.run(['bash', ROOT/'scripts/postinstall-aio.sh'], cwd=self.home,
                                env=dict(os.environ,HOME=str(self.home)), check=True,
                                capture_output=True, text=True)
        self.assertIn(desktop.PIN, result.stdout)
        self.assertEqual(self.local.read_bytes(), before)

    def test_invalid_mode(self):
        result = subprocess.run(['bash', ROOT/'scripts/postinstall-aio.sh','--force'],
                                cwd=self.home,capture_output=True)
        self.assertEqual(result.returncode, 2)

    def test_source_isolated(self):
        target = self.work / 'expanded'
        subprocess.run(['git','init','-q', self.src],check=True)
        def git(*args):
            return subprocess.check_output(['git','-C', self.src,*args],text=True).strip()
        git('add','.')
        git('-c','user.name=Test','-c','user.email=test@localhost','-c','commit.gpgsign=false',
            '-c','core.hooksPath=/dev/null','commit','-qm','fixture')
        old = self.file.read_bytes()
        self.file.write_text('pendiente')
        desktop.fetch(target,'unused',git('rev-parse','HEAD'),local=self.src)
        self.assertEqual((target/'home'/desktop.KEY).read_bytes(), old)
        self.assertEqual(self.file.read_text(),'pendiente')
