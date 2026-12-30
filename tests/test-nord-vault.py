#!/usr/bin/env python3
"""test-nord-vault.py — offline unit tests for NØRD Vault (MOSS Phase 3).

Label: unit, stubbed engine — a STUB `restic` binary is placed on PATH
(fixtures only; no real repository). Covers: scanner on a synthetic home,
manifest correctness, backup flow calls, retention gating (refuses when
verify fails), and newer-file merge protection (an older backup must NOT
clobber a newer local file; conflicts are reported).

Run: python3 tests/test-nord-vault.py
"""

import hashlib
import json
import os
import pathlib
import shutil
import stat
import subprocess
import sys
import tempfile
import textwrap
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
CLI = ROOT / "profile/airootfs/usr/local/bin/nord-vault"

STUB_RESTIC = r'''
import fnmatch, hashlib, json, os, pathlib, shutil, sys

def log(argv):
    lf = os.environ.get("STUB_LOG")
    if lf:
        with open(lf, "a") as f:
            f.write(json.dumps(argv) + "\n")

def main():
    argv = sys.argv[1:]
    log(argv)
    repo = None
    if "-r" in argv:
        repo = pathlib.Path(argv[argv.index("-r") + 1])
        argv = argv[2:]
    cmd = argv[0]
    if cmd == "init":
        repo.mkdir(parents=True, exist_ok=True)
        (repo / "config").write_text("{}")
        print(json.dumps({"message_type": "initialized"}))
        return 0
    if cmd == "backup":
        ff = argv[argv.index("--files-from-verbatim") + 1]
        paths = [l.strip() for l in open(ff) if l.strip()]
        store = repo / ".stub" / "latest"
        if store.exists():
            shutil.rmtree(store)
        nfiles = nbytes = 0
        for p in paths:
            src = pathlib.Path(p)
            rel = src.relative_to("/")
            dst = store / rel
            if src.is_dir():
                for f in src.rglob("*"):
                    if f.is_file() and not f.is_symlink():
                        d = store / f.relative_to("/")
                        d.parent.mkdir(parents=True, exist_ok=True)
                        shutil.copy2(f, d)
                        nfiles += 1
                        nbytes += f.stat().st_size
            elif src.is_file():
                dst.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(src, dst)
                nfiles += 1
                nbytes += src.stat().st_size
        snap = "stub" + hashlib.sha256(
            "\n".join(sorted(paths)).encode()).hexdigest()[:8]
        (repo / ".stub" / "snapshots.json").write_text(json.dumps(
            [{"id": snap, "time": "2026-01-01T00:00:00Z",
              "paths": paths, "tags": ["nord-vault"]}]))
        print(json.dumps({
            "message_type": "summary", "snapshot_id": snap,
            "files_new": nfiles, "total_files_processed": nfiles,
            "total_bytes_processed": nbytes}))
        return 0
    if cmd == "snapshots":
        sj = repo / ".stub" / "snapshots.json"
        print(sj.read_text() if sj.exists() else "[]")
        return 0
    if cmd == "check":
        if os.environ.get("STUB_CHECK_FAIL"):
            print(json.dumps({"message_type": "error",
                              "error": "stub: repository corrupt"}))
            return 1
        print(json.dumps({"message_type": "summary",
                          "message": "no errors found"}))
        return 0
    if cmd == "restore":
        target = pathlib.Path(argv[argv.index("--target") + 1])
        includes = [argv[i + 1] for i, a in enumerate(argv)
                    if a == "--include"]
        store = repo / ".stub" / "latest"
        if not store.exists():
            print("stub: no snapshot", file=sys.stderr)
            return 1
        for f in store.rglob("*"):
            if not f.is_file():
                continue
            orig = "/" + str(f.relative_to(store))
            if includes and not any(
                    fnmatch.fnmatch(orig, pat) or orig.startswith(pat)
                    for pat in includes):
                continue
            d = target / f.relative_to(store)
            d.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(f, d)
        return 0
    if cmd == "forget":
        return 0
    print("stub: unhandled " + cmd, file=sys.stderr)
    return 1

sys.exit(main())
'''


def make_home(base: pathlib.Path) -> pathlib.Path:
    """Synthetic Deck-like home inside base/home."""
    h = base / "home"
    steam = h / ".local/share/Steam"
    (steam / "userdata/102938475/config").mkdir(parents=True)
    (steam / "userdata/102938475/config/shortcuts.vdf").write_bytes(b"\x00vdf\x00")
    (steam / "userdata/102938475/config/localconfig.vdf").write_text("localcfg")
    (steam / "userdata/102938475/config/controller_configs").mkdir()
    (steam / "userdata/102938475/config/controller_configs/gc.vdf").write_text("cfg")
    saves = (steam / "steamapps/compatdata/1111110/pfx/drive_c/users/steamuser"
             / "Saved Games/TestGame")
    saves.mkdir(parents=True)
    (saves / "savegame0.sav").write_bytes(b"SAVE-DATA-v1")
    (saves / "settings.ini").write_text("[video]")
    (h / ".config/decky").mkdir(parents=True)
    (h / ".config/decky/settings.json").write_text("{}")
    (h / "Emulation/saves/snes").mkdir(parents=True)
    (h / "Emulation/saves/snes/game.srm").write_bytes(b"\x01" * 64)
    (h / ".minecraft/saves/world1").mkdir(parents=True)
    (h / ".minecraft/saves/world1/level.dat").write_bytes(b"level")
    (h / "Documents").mkdir()
    (h / "Documents/notes.txt").write_text("docs")
    return h


class VaultTestBase(unittest.TestCase):
    def setUp(self):
        self.td = pathlib.Path(tempfile.mkdtemp(prefix="nord-vault-test-"))
        self.addCleanup(shutil.rmtree, self.td, True)
        self.home = make_home(self.td)
        self.repo = self.td / "microsd" / "nord-vault"
        self.repo.mkdir(parents=True)
        self.stub_dir = self.td / "bin"
        self.stub_dir.mkdir()
        stub = self.stub_dir / "restic"
        stub.write_text("#!/usr/bin/env python3\n" + STUB_RESTIC)
        stub.chmod(0o755)
        self.log = self.td / "stub.log"
        cfg = {
            "schema": 1,
            "default_destination": "microsd",
            "destinations": {"microsd": {"type": "local",
                                         "path": str(self.repo)}},
        }
        (self.home / ".config/nord").mkdir(parents=True)
        (self.home / ".config/nord/vault.json").write_text(json.dumps(cfg))

    def env(self, **extra):
        env = {
            "PATH": f"{self.stub_dir}:/usr/bin:/bin",
            "HOME": str(self.home),
            "NORD_VAULT_FAKE_HOME": str(self.home),
            "NORD_VAULT_RESTIC": str(self.stub_dir / "restic"),
            "STUB_LOG": str(self.log),
        }
        env.update(extra)
        return env

    def run_cli(self, *args, env_extra=None, check=True):
        proc = subprocess.run(
            [sys.executable, str(CLI), *args],
            capture_output=True, text=True, env=self.env(**(env_extra or {})),
            timeout=120)
        if check and proc.returncode != 0:
            self.fail(f"nord-vault {' '.join(args)} rc={proc.returncode}\n"
                      f"stderr: {proc.stderr}")
        return proc

    def json_out(self, proc):
        try:
            return json.loads(proc.stdout)
        except json.JSONDecodeError:
            self.fail(f"non-JSON stdout: {proc.stdout[:500]}")

    def stub_calls(self):
        if not self.log.exists():
            return []
        return [json.loads(l) for l in self.log.read_text().splitlines()]

    def cmd_names(self):
        out = []
        for argv in self.stub_calls():
            a = argv[2:] if "-r" in argv else argv
            out.append(a[0])
        return out


class TestScanner(VaultTestBase):
    def test_category_table(self):
        data = self.json_out(self.run_cli("scan"))
        cats = data["categories"]
        expected = {"steam_userdata", "steam_shortcuts", "controller_profiles",
                    "proton_saves", "wine_prefixes", "heroic", "ubisoft_saves",
                    "decky", "unifideck", "emulator_saves", "minecraft_worlds",
                    "native_games", "custom_dirs", "documents"}
        self.assertEqual(set(cats), expected)
        for name, c in cats.items():
            for field in ("present", "paths", "size_bytes", "file_count",
                          "newest_mtime", "cloud_status", "sensitive"):
                self.assertIn(field, c, f"{name} missing {field}")
        self.assertTrue(cats["steam_userdata"]["present"])
        self.assertEqual(cats["steam_userdata"]["cloud_status"], "cloud-unknown",
                         "Steam Cloud must never be claimed without an API")
        self.assertTrue(cats["steam_userdata"]["sensitive"])
        self.assertTrue(cats["heroic"]["sensitive"])
        self.assertTrue(cats["steam_shortcuts"]["present"])
        self.assertTrue(cats["controller_profiles"]["present"])
        self.assertTrue(cats["proton_saves"]["present"])
        self.assertGreater(cats["proton_saves"]["size_bytes"], 0)
        self.assertTrue(cats["emulator_saves"]["present"])
        self.assertTrue(cats["minecraft_worlds"]["present"])
        self.assertTrue(cats["decky"]["present"])
        self.assertFalse(cats["wine_prefixes"]["present"])
        # documents is opt-in: off by default
        self.assertFalse(cats["documents"]["present"])
        self.assertEqual(cats["documents"].get("enabled"), False)
        for name, c in cats.items():
            self.assertIn(c["cloud_status"],
                          {"local-only", "cloud-unknown"},
                          f"{name} has a non-vocab cloud_status")

    def test_documents_opt_in(self):
        cfg = json.loads((self.home / ".config/nord/vault.json").read_text())
        cfg["documents_opt_in"] = True
        (self.home / ".config/nord/vault.json").write_text(json.dumps(cfg))
        cats = self.json_out(self.run_cli("scan"))["categories"]
        self.assertTrue(cats["documents"]["present"])
        self.assertGreater(cats["documents"]["file_count"], 0)

    def test_pretty_output(self):
        proc = self.run_cli("--pretty", "scan")
        self.assertIn("steam_userdata", proc.stdout)
        self.assertIn("TOTAL", proc.stdout)


class TestBackupAndManifest(VaultTestBase):
    def test_init_backup_manifest(self):
        init = self.json_out(self.run_cli("init", "microsd"))
        self.assertTrue(init["ok"])
        self.assertTrue(init["key_generated"])
        key = self.home / ".config/nord/vault.key"
        self.assertTrue(key.exists())
        self.assertEqual(stat.S_IMODE(key.stat().st_mode), 0o600,
                         "restic password key must be 0600")
        out = self.json_out(self.run_cli("backup"))
        self.assertTrue(out["ok"])
        self.assertTrue(out["snapshot_id"].startswith("stub"))
        man = pathlib.Path(out["manifest"])
        self.assertTrue(man.exists())
        m = json.loads(man.read_text())
        for field in ("schema", "snapshot_id", "time", "duration_s", "host",
                      "vault_version", "destination", "categories"):
            self.assertIn(field, m)
        self.assertEqual(m["snapshot_id"], out["snapshot_id"])
        self.assertTrue(m["sensitive"])
        self.assertIn("proton_saves", m["categories"])
        self.assertEqual(m["categories"]["proton_saves"]["file_count"], 2)

    def test_backup_flow_calls_and_key_exclusion(self):
        self.run_cli("init", "microsd")
        self.run_cli("backup", "--pre-update")
        names = self.cmd_names()
        self.assertEqual(names, ["init", "backup"])
        backup_argv = self.stub_calls()[1]
        self.assertIn("--files-from-verbatim", backup_argv)
        self.assertIn("nord-vault", backup_argv)
        self.assertIn("pre-update", backup_argv)
        # the restic password key must NEVER be part of a backup set
        key = str(self.home / ".config/nord/vault.key")
        ff = backup_argv[backup_argv.index("--files-from-verbatim") + 1]
        # files-from file is deleted by the CLI after the call; instead
        # confirm via the stub's stored snapshot record paths
        snaps = json.loads(
            (self.repo / ".stub/snapshots.json").read_text())
        all_paths = " ".join(" ".join(s["paths"]) for s in snaps)
        self.assertNotIn(key, all_paths)
        store = self.repo / ".stub/latest"
        staged = [str(f) for f in store.rglob("*") if f.is_file()]
        self.assertFalse(any("vault.key" in f for f in staged),
                         "vault.key was staged by the engine — excluded failed")

    def test_list(self):
        self.run_cli("init", "microsd")
        self.run_cli("backup")
        data = self.json_out(self.run_cli("list"))
        self.assertEqual(data["count"], 1)
        self.assertTrue(data["snapshots"][0]["id"].startswith("stub"))


class TestRetentionGating(VaultTestBase):
    def test_retention_refuses_when_verify_fails(self):
        self.run_cli("init", "microsd")
        self.run_cli("backup")
        proc = self.run_cli("retention", "--keep-last", "2",
                            env_extra={"STUB_CHECK_FAIL": "1"}, check=False)
        self.assertNotEqual(proc.returncode, 0)
        data = self.json_out(proc)
        self.assertTrue(data["refused"])
        self.assertIn("verify", data["reason"])
        self.assertNotIn("forget", self.cmd_names(),
                         "forget must never run when verify failed")

    def test_retention_runs_only_after_verify_and_spot_restore(self):
        self.run_cli("init", "microsd")
        self.run_cli("backup")
        data = self.json_out(self.run_cli("retention", "--keep-last", "2"))
        self.assertTrue(data["ok"])
        self.assertFalse(data["refused"])
        names = self.cmd_names()
        # order: init, backup, check (verify), restore (spot), forget
        self.assertEqual(names, ["init", "backup", "check", "restore",
                                 "forget"])
        forget = self.stub_calls()[-1]
        self.assertIn("--prune", forget)
        self.assertIn("--keep-last", forget)
        spot = data["spot_restore"]
        self.assertTrue(spot["ok"])
        self.assertIn("proton_saves", spot["categories"])
        self.assertGreater(spot["categories"]["proton_saves"]
                           ["staged_files"], 0)


class TestNewerFileMerge(VaultTestBase):
    def setUp(self):
        super().setUp()
        self.run_cli("init", "microsd")
        self.run_cli("backup")
        self.save = (self.home / ".local/share/Steam/steamapps/compatdata"
                     "/1111110/pfx/drive_c/users/steamuser/Saved Games"
                     "/TestGame/savegame0.sav")
        self.assertEqual(self.save.read_bytes(), b"SAVE-DATA-v1")

    def test_newer_local_never_clobbered(self):
        # local file becomes NEWER than the backup
        self.save.write_bytes(b"SAVE-DATA-v2-LOCAL-NEWER")
        future = self.save.stat().st_mtime + 100
        os.utime(self.save, (future, future))
        proc = self.run_cli("restore", "--snapshot", "latest", "--execute")
        data = self.json_out(proc)
        self.assertTrue(data["executed"])
        self.assertEqual(self.save.read_bytes(), b"SAVE-DATA-v2-LOCAL-NEWER",
                         "older backup clobbered a newer local file")
        conflicts = {(c["path"], c["reason"]) for c in data["conflicts"]}
        self.assertIn((str(self.save), "local-newer"), conflicts)

    def test_older_local_is_replaced(self):
        # local file becomes OLDER than the backup
        self.save.write_bytes(b"OLD")
        past = self.save.stat().st_mtime - 10000
        os.utime(self.save, (past, past))
        data = self.json_out(
            self.run_cli("restore", "--snapshot", "latest", "--execute"))
        self.assertEqual(self.save.read_bytes(), b"SAVE-DATA-v1",
                         "older local file was not replaced by backup copy")
        self.assertGreaterEqual(data["planned"]["replace_older"], 1)

    def test_dry_run_default_touches_nothing(self):
        self.save.unlink()
        data = self.json_out(self.run_cli("restore", "--snapshot", "latest"))
        self.assertTrue(data["dry_run"])
        self.assertFalse(self.save.exists(),
                         "dry-run restore modified the filesystem")
        self.assertGreaterEqual(data["planned"]["copy"], 1)

    def test_selective_include(self):
        other = self.save.parent / "settings.ini"
        self.save.unlink()
        other.unlink()
        self.run_cli("restore", "--snapshot", "latest",
                     "--include", str(self.save), "--execute")
        self.assertTrue(self.save.exists(), "included file was not restored")
        self.assertFalse(other.exists(),
                         "non-included file was restored — not selective")


class TestDestinations(VaultTestBase):
    def test_destinations_list_and_test(self):
        self.run_cli("init", "microsd")
        data = self.json_out(self.run_cli("destinations", "list"))
        self.assertIn("microsd", data["destinations"])
        self.assertTrue(data["destinations"]["microsd"]["repo_initialized"])
        data = self.json_out(self.run_cli("destinations", "test", "microsd"))
        self.assertTrue(data["checks"]["present"])
        self.assertTrue(data["checks"]["writable"])
        self.assertTrue(data["checks"]["repo_initialized"])
        self.assertTrue(data["schedulable"])


if __name__ == "__main__":
    print("test-nord-vault — label: unit, stubbed engine "
          "(STUB restic on PATH, offline)")
    unittest.main(verbosity=2)
