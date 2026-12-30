"""Offline regression tests. No real mounts or updates."""
import sys
sys.dont_write_bytecode = True  # never pollute profile/airootfs with __pycache__
import pathlib
import runpy
import subprocess
import tempfile
import unittest
from unittest.mock import Mock, patch

engine = pathlib.Path(__file__).resolve().parents[1] / 'profile/airootfs/usr/local/bin/nord-updated'
g = runpy.run_path(str(engine))['ensure_snapshots_topology'].__globals__


class Home(unittest.TestCase):
    def test_mounts(self):
        for home, snaps, valid in [
            ('/@home a', '/@snapshots a', True),
            ('/@ a', '/@snapshots a', False),
            ('/@home b', '/@snapshots a', False),
            ('/@home a', '', False),
            ('', '/@snapshots a', False),
        ]:
            values = iter(['/@ a', home, snaps])
            def command(args):
                self.assertEqual(args[0], 'findmnt')
                return subprocess.CompletedProcess(args, 0, 'btrfs ' + next(values))
            with patch.dict(g, run_cmd=command):
                if valid:
                    g['ensure_snapshots_topology']()
                else:
                    with self.assertRaises(RuntimeError):
                        g['ensure_snapshots_topology']()

    def test_failed_unmount(self):
        with tempfile.TemporaryDirectory() as tmp:
            top = pathlib.Path(tmp) / 'volume'
            save = top / '@home/deck/save'
            save.parent.mkdir(parents=True)
            save.write_bytes(b'progress')
            cmd = Mock(side_effect=[None, OSError('busy')])
            with patch.dict(g, run_cmd=cmd), patch.object(tempfile, 'mkdtemp', return_value=str(top)):
                with self.assertRaises(OSError):
                    with g['mounted_top_level']('dummy'):
                        raise RuntimeError('injected error')
            self.assertEqual(save.read_bytes(), b'progress')
            self.assertEqual(cmd.call_args.args[0][0], 'umount')
            self.assertTrue(cmd.call_args.kwargs['check'])


class DaemonPaths(unittest.TestCase):
    """Crucible IV scenario 15: symlink/containment guard on daemon-owned paths."""

    def test_require_daemon_path(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp) / 'state'
            (root / 'esp-backups').mkdir(parents=True)
            outside = pathlib.Path(tmp) / 'outside'
            outside.mkdir()
            rdp = g['require_daemon_path']
            # Plain dir inside root: accepted
            rdp(root / 'esp-backups', root)
            # Symlinked leaf: refused
            (root / 'esp-backups').rmdir()
            (root / 'esp-backups').symlink_to(outside)
            with self.assertRaises(RuntimeError):
                rdp(root / 'esp-backups', root)
            # Symlinked ancestor (root itself): refused
            (root / 'esp-backups').unlink()
            real_root = pathlib.Path(tmp) / 'real-state'
            real_root.mkdir()
            link_root = pathlib.Path(tmp) / 'link-state'
            link_root.symlink_to(real_root)
            with self.assertRaises(RuntimeError):
                rdp(link_root / 'esp-backups', link_root)
            # Escaping path: refused even with no symlinks at all
            with self.assertRaises(RuntimeError):
                rdp(outside, real_root)

    def test_esp_backup_symlink_refused_before_any_write(self):
        with tempfile.TemporaryDirectory() as tmp:
            state = pathlib.Path(tmp) / 'state'
            snap = pathlib.Path(tmp) / 'snaps'
            outside = pathlib.Path(tmp) / 'outside'
            (state / 'esp-backups').mkdir(parents=True)
            snap.mkdir()
            outside.mkdir()
            (state / 'esp-backups').rmdir()
            (state / 'esp-backups').symlink_to(outside)
            cmd = Mock()  # must never be reached: guard fires before tar/snapshot
            overrides = {
                'STATE_DIR': state, 'ESP_BACKUP_DIR': state / 'esp-backups',
                'SNAP_DIR': snap, 'ROOT_DIR': pathlib.Path(tmp),
                'ensure_snapshots_topology': Mock(),
                'run_cmd': cmd,
            }
            with patch.dict(g, **overrides):
                with self.assertRaises(RuntimeError):
                    g['create_snapshot_and_esp_backup']('20261230-000000-ab12')
            cmd.assert_not_called()
            self.assertEqual(list(outside.iterdir()), [])  # zero bytes written outside

    def test_esp_archive_symlink_refused(self):
        with tempfile.TemporaryDirectory() as tmp:
            real = pathlib.Path(tmp) / 'real.tar.zst'
            real.write_bytes(b'x')
            link = pathlib.Path(tmp) / 'link.tar.zst'
            link.symlink_to(real)
            with self.assertRaises(RuntimeError):
                g['verify_esp_archive'](link)


if __name__ == '__main__':
    unittest.main()
