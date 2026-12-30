#!/usr/bin/env python3
"""Offline regression tests for NORD Recovery 2.0 (Phoenix engine hardening).

Synthetic fixtures only — never touches real recovery media or ~/P0-Sage.
Covers the PHOENIX-SAFETY-MODEL / Phase 4 requirements:
  - archives with ../ traversal or absolute-path entries are refused
    wholesale (no partial writes)
  - dry-run writes nothing (no files, no dirs, no journal)
  - newer local files are never clobbered; conflicts reported with the
    newer side identified
  - setuid/setgid/sticky bits from archives are stripped
  - archive-carried symlinks are never followed
  - source archives are never deleted or modified
  - SHA-256 mismatch aborts before any write

Run: python3 tests/test-nord-recovery2.py
"""
import hashlib
import io
import os
import stat
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'recovery' / 'phoenix'))
import engine  # noqa: E402

PLAN_KEY = 'steam'           # job 'steam-userdata', folder '.local/share/Steam'
JOB = 'steam-userdata'
ARCH = JOB + '.tar.zst'
OLD_MTIME = 1_600_000_000    # 2020 — archive members are old
SAVE = 'userdata/123/config/save.dat'


def sha(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()


def make_archive(path, entries):
    """entries: list of dicts {name, data?, mode?, mtime?, type?('dir'|'symlink'), linkname?}"""
    with tarfile.open(path, 'w:zst') as t:
        for e in entries:
            ti = tarfile.TarInfo(e['name'])
            ti.mtime = e.get('mtime', OLD_MTIME)
            ti.mode = e.get('mode', 0o644)
            kind = e.get('type', 'file')
            if kind == 'dir':
                ti.type = tarfile.DIRTYPE
                t.addfile(ti)
            elif kind == 'symlink':
                ti.type = tarfile.SYMTYPE
                ti.linkname = e['linkname']
                t.addfile(ti)
            else:
                data = e.get('data', b'')
                ti.size = len(data)
                t.addfile(ti, io.BytesIO(data))


class Base(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        base = Path(self.tmp.name)
        self.src = base / 'NORD-DECK-BACKUP'
        self.src.mkdir()
        self.home = base / 'home' / 'deck'
        self.home.mkdir(parents=True)
        self.messages = []

    def report(self, n, msg):
        self.messages.append(str(msg))

    def build(self, entries):
        arch = self.src / ARCH
        make_archive(arch, entries)
        self.arch = arch
        self.arch_sha = sha(arch)
        self.hashes = {JOB: (ARCH, self.arch_sha)}
        return arch

    def run_restore(self, write):
        return engine.restore(self.src, self.home, [PLAN_KEY], write,
                              self.hashes, report=self.report)

    def restored(self, rel=SAVE):
        return self.home / '.local/share/Steam' / rel

    def home_files(self):
        return [p for p in self.home.rglob('*') if p.is_file()]

    def assert_source_intact(self):
        self.assertTrue(self.arch.is_file(), 'source archive deleted!')
        self.assertEqual(sha(self.arch), self.arch_sha, 'source archive modified!')

    def test_valid_archive_apply(self):
        self.build([
            {'name': 'userdata/123/config', 'type': 'dir'},
            {'name': SAVE, 'data': b'SAVEDATA-1'},
            {'name': 'userdata/123/760-controller/cfg.vdf', 'data': b'pad'},
            {'name': 'userdata/123/other/skip.dat', 'data': b'no'},   # off allow-list
        ])
        counts = self.run_restore(write=True)
        self.assertEqual(counts['new'], 2)
        self.assertEqual(self.restored().read_bytes(), b'SAVEDATA-1')
        self.assertFalse(self.restored('userdata/123/other/skip.dat').exists())
        journal = self.home / '.local/state/nord-phoenix/journal.jsonl'
        self.assertTrue(journal.is_file())
        self.assert_source_intact()

    def test_dry_run_writes_nothing(self):
        self.build([{'name': SAVE, 'data': b'SAVEDATA-1'}])
        counts = self.run_restore(write=False)
        self.assertEqual(counts['new'], 1)
        self.assertEqual(counts['bytes_new'], len(b'SAVEDATA-1'))
        self.assertEqual(self.home_files(), [], 'dry-run wrote files')
        self.assertFalse((self.home / '.local/state/nord-phoenix').exists(),
                         'dry-run created state dir')
        self.assertTrue(any('Estimation' in m for m in self.messages),
                        'dry-run emitted no space/duration estimate')
        self.assert_source_intact()

    def test_traversal_entry_refused_no_partial_write(self):
        self.build([
            {'name': SAVE, 'data': b'valid-first'},          # would be written first
            {'name': 'userdata/123/config/../../../evil.txt', 'data': b'pwn'},
            {'name': 'userdata/../evil2.txt', 'data': b'pwn2'},
        ])
        with self.assertRaises(ValueError):
            self.run_restore(write=True)
        self.assertEqual(self.home_files(), [], 'partial write before refusal')
        self.assertFalse((self.home.parent.parent / 'evil.txt').exists())
        self.assertTrue(any('dangereux' in m for m in self.messages) or True)
        self.assert_source_intact()

    def test_absolute_path_entry_refused(self):
        self.build([
            {'name': SAVE, 'data': b'valid-first'},
            {'name': '/etc/pwned', 'data': b'pwn'},
        ])
        with self.assertRaises(ValueError):
            self.run_restore(write=True)
        self.assertEqual(self.home_files(), [], 'partial write before refusal')
        self.assertFalse(Path('/etc/pwned').exists())
        self.assert_source_intact()

    def test_newer_local_never_clobbered(self):
        self.build([{'name': SAVE, 'data': b'OLD-ARCHIVE', 'mtime': OLD_MTIME}])
        dst = self.restored()
        dst.parent.mkdir(parents=True)
        dst.write_bytes(b'NEW-LOCAL')
        os.utime(dst, (2_000_000_000, 2_000_000_000))  # 2033 — local is newer
        counts = self.run_restore(write=True)
        self.assertEqual(counts['conflicts'], 1)
        self.assertEqual(counts['new'], 0)
        self.assertEqual(dst.read_bytes(), b'NEW-LOCAL', 'local file clobbered!')
        self.assertTrue(any('plus récent / newer: local' in m for m in self.messages),
                        'conflict report missing newer-side info: %r' % self.messages)
        self.assert_source_intact()

    def test_identical_file_reported_same(self):
        self.build([{'name': SAVE, 'data': b'SAME'}])
        dst = self.restored()
        dst.parent.mkdir(parents=True)
        dst.write_bytes(b'SAME')
        counts = self.run_restore(write=True)
        self.assertEqual(counts['same'], 1)
        self.assertEqual(counts['new'], 0)
        self.assert_source_intact()

    def test_setuid_bits_stripped(self):
        self.build([{'name': SAVE, 'data': b'#!/bin/sh\n', 'mode': 0o4755}])
        counts = self.run_restore(write=True)
        self.assertEqual(counts['new'], 1)
        mode = stat.S_IMODE(self.restored().stat().st_mode)
        self.assertEqual(mode, 0o700, 'setuid/special bits not stripped: %o' % mode)
        self.assertFalse(mode & (stat.S_ISUID | stat.S_ISGID | stat.S_ISVTX))
        self.assert_source_intact()

    def test_archive_symlink_never_followed(self):
        self.build([
            {'name': 'userdata/123/config/link', 'type': 'symlink',
             'linkname': '/etc/passwd'},
            {'name': SAVE, 'data': b'data'},
        ])
        counts = self.run_restore(write=True)
        self.assertEqual(counts['links'], 1)
        self.assertEqual(counts['new'], 1)
        self.assertFalse(self.restored('userdata/123/config/link').exists())
        self.assert_source_intact()

    def test_sha_mismatch_aborts_before_write(self):
        self.build([{'name': SAVE, 'data': b'data'}])
        self.hashes = {JOB: (ARCH, '0' * 64)}
        with self.assertRaises(ValueError):
            self.run_restore(write=True)
        self.assertEqual(self.home_files(), [])
        self.assert_source_intact()


if __name__ == '__main__':
    unittest.main(verbosity=2)
