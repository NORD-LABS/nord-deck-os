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


if __name__ == '__main__':
    unittest.main()
