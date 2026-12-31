#!/usr/bin/env python3
"""Project Moss Phase 6 — NØRD Remote backend tests.

Everything runs offline against a FAKE home, a FAKE PATH with stub
moonlight/chiaki-cli binaries that record their argv, a FAKE sysfs net root,
and a local loopback TCP listener for the latency probe. No real streaming
clients are invoked, no network hosts are contacted (fictitious .test /
loopback addresses only), and no personal accounts are touched.
"""
import json
import os
import pathlib
import socket
import subprocess
import sys
import tempfile
import threading

ROOT = pathlib.Path(__file__).resolve().parent.parent
BACKEND = ROOT / "profile/airootfs/usr/local/bin/nord-remote"
failures = []


def err(msg):
    failures.append(msg)
    print(f"ERROR: {msg}", file=sys.stderr)


def ok(msg):
    print(f"OK: {msg}")


def tree_snapshot(root):
    out = set()
    for dirpath, _, files in os.walk(root):
        for f in files:
            out.add(str(pathlib.Path(dirpath, f).relative_to(root)))
    return out


class Sandbox:
    def __init__(self, clients=("moonlight", "chiaki-cli")):
        self.td = tempfile.TemporaryDirectory()
        root = pathlib.Path(self.td.name)
        self.home = root / "home"
        self.bin = root / "bin"
        self.sysfs = root / "sys-net"
        self.stub_log = root / "stub.log"
        for d in (self.home, self.bin, self.sysfs):
            d.mkdir(parents=True, exist_ok=True)
        for client in clients:
            self._stub(client)

    def _stub(self, name):
        p = self.bin / name
        p.write_text(
            "#!/bin/bash\n"
            'echo "$@" >> "$NORD_STUB_LOG"\n'
            "exit 0\n", encoding="utf-8")
        p.chmod(0o755)

    @property
    def registry(self):
        return self.home / ".config" / "nord" / "remote.json"

    def env(self):
        return {
            # Restricted PATH: only stub binaries are visible. This proves
            # detection is honest and cannot leak host-installed clients.
            "PATH": str(self.bin),
            "NORD_REMOTE_FAKE_HOME": str(self.home),
            "NORD_REMOTE_SYSFS": str(self.sysfs),
            "NORD_REMOTE_NO_FLATPAK": "1",
            "NORD_STUB_LOG": str(self.stub_log),
        }

    def run(self, *args, timeout=30):
        return subprocess.run([sys.executable, str(BACKEND), *args],
                              capture_output=True, text=True, env=self.env(),
                              timeout=timeout)

    def run_json(self, *args, expect_rc=0):
        r = self.run(*args)
        assert r.returncode == expect_rc, (args, r.returncode, r.stdout, r.stderr)
        return json.loads(r.stdout)


# --- 1. Host registry CRUD ---------------------------------------------------
sb = Sandbox()
r = sb.run_json("hosts", "list")
if r["hosts"] != {}:
    err(f"registry must start empty, got {r['hosts']}")
added = sb.run_json("hosts", "add", "living-room-pc",
                    "--address", "living-room-pc.test", "--type", "moonlight")
h = added["host"]
if h["address"] != "living-room-pc.test" or h["type"] != "moonlight":
    err(f"host fields wrong: {h}")
if h["port"] != 47984:
    err(f"moonlight default port must be 47984, got {h['port']}")
if h["profile"] != {"resolution": "800p", "bitrate_kbps": 10000}:
    err(f"default profile wrong: {h['profile']}")
sb.run_json("hosts", "add", "ps5", "--address", "ps5.test",
            "--type", "chiaki", "--port", "9296")
listed = sb.run_json("hosts", "list")["hosts"]
if set(listed) != {"living-room-pc", "ps5"}:
    err(f"list wrong: {set(listed)}")
on_disk = json.loads(sb.registry.read_text())
if on_disk["hosts"]["ps5"]["port"] != 9296:
    err("custom chiaki port not persisted")
removed = sb.run_json("hosts", "remove", "ps5")
if "ps5" in sb.run_json("hosts", "list")["hosts"]:
    err("remove did not remove")
if removed["removed"] != "ps5":
    err("remove report wrong")
r = sb.run("hosts", "remove", "nonexistent")
if r.returncode == 0 or "unknown host" not in json.loads(r.stdout).get("error", ""):
    err("removing unknown host must fail with 'unknown host'")
ok("hosts registry CRUD + defaults + persistence")

# --- 2. Client detection -------------------------------------------------------
sb = Sandbox(clients=("moonlight", "chiaki-cli"))
det = sb.run_json("detect")["clients"]
if not det["moonlight"]["installed"] or det["moonlight"]["source"] != "path":
    err(f"moonlight stub not detected on PATH: {det['moonlight']}")
if not det["chiaki"]["installed"]:
    err(f"chiaki stub not detected: {det['chiaki']}")
if det["sunshine"]["installed"]:
    err(f"sunshine must be honestly not-found: {det['sunshine']}")
if det["sunshine"]["source"] is not None or det["sunshine"]["path"] is not None:
    err("not-found client must have null source/path")
if det["sunshine"]["role"] != "host-server":
    err("sunshine must be labelled host-server")
sb2 = Sandbox(clients=())
det2 = sb2.run_json("detect")["clients"]
for name, c in det2.items():
    if c["installed"]:
        err(f"{name} must be honestly not-found without stubs")
ok("client detection: PATH hits found, absent clients honestly not-found")

# --- 3. Dry-run launch builds the correct moonlight command ---------------------
sb = Sandbox()
sb.run_json("hosts", "add", "living-room-pc",
            "--address", "living-room-pc.test", "--type", "moonlight")
sb.run_json("profile", "set", "living-room-pc", "--res", "1080p", "--bitrate", "20000")
r = sb.run_json("launch", "living-room-pc")
if r["dry_run"] is not True:
    err("launch must be dry-run by default")
expected = ["moonlight", "stream", "--resolution", "1920x1080",
            "--bitrate", "20000", "living-room-pc.test"]
if r["command"] != expected:
    err(f"moonlight command wrong: {r['command']} != {expected}")
if sb.stub_log.exists():
    err("dry-run must NOT invoke the client stub")
# chiaki dry-run
sb.run_json("hosts", "add", "ps5", "--address", "ps5.test", "--type", "chiaki")
r = sb.run_json("launch", "ps5")
if r["command"] != ["chiaki-cli", "stream", "ps5.test"]:
    err(f"chiaki command wrong: {r['command']}")
if sb.stub_log.exists():
    err("dry-run must NOT invoke the chiaki stub")
ok("dry-run launch builds correct moonlight/chiaki commands, nothing executed")

# --- 4. --execute invokes the stub -------------------------------------------------
sb = Sandbox()
sb.run_json("hosts", "add", "living-room-pc",
            "--address", "living-room-pc.test", "--type", "moonlight")
r = sb.run_json("launch", "living-room-pc", "--execute")
if r.get("executed") is not True or r.get("returncode") != 0:
    err(f"--execute report wrong: {r}")
logged = sb.stub_log.read_text()
if "stream --resolution 1280x800 --bitrate 10000 living-room-pc.test" not in logged:
    err(f"stub argv wrong: {logged!r}")
ok("--execute invokes the client with stored profile (800p default)")

# launch of unknown host / missing client
r = sb.run("launch", "ghost")
if r.returncode == 0 or "unknown host" not in json.loads(r.stdout).get("error", ""):
    err("launching unknown host must fail")
sb3 = Sandbox(clients=())  # no moonlight on PATH
sb3.run_json("hosts", "add", "pc", "--address", "pc.test", "--type", "moonlight")
r = sb3.run("launch", "pc")
if r.returncode == 0 or json.loads(r.stdout).get("client_available") is not False:
    err("launch without installed client must fail honestly")
if sb3.stub_log.exists():
    err("client must never be invoked when not installed")
ok("launch refuses unknown hosts and missing clients honestly")

# --- 5. Latency measurement against a local TCP listener -----------------------------
listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
listener.bind(("127.0.0.1", 0))
listener.listen(4)
lport = listener.getsockname()[1]
stop = threading.Event()


def acceptor():
    listener.settimeout(0.2)
    while not stop.is_set():
        try:
            conn, _ = listener.accept()
            conn.close()
        except socket.timeout:
            pass


t = threading.Thread(target=acceptor, daemon=True)
t.start()
sb = Sandbox()
sb.run_json("hosts", "add", "loopback", "--address", "127.0.0.1",
            "--type", "moonlight", "--port", str(lport))
r = sb.run_json("ping", "loopback")
if r["ok"] is not True:
    err(f"ping to local listener must succeed: {r}")
if not isinstance(r["latency_ms"], (int, float)) or r["latency_ms"] < 0:
    err(f"latency_ms must be a non-negative number, got {r['latency_ms']}")
if "tcp-connect-time" not in r["method"]:
    err("ping must document its TCP method")
# unreachable: closed port on loopback
sb.run_json("hosts", "add", "dead", "--address", "127.0.0.1",
            "--type", "moonlight", "--port", "1")
r = sb.run("ping", "dead")
j = json.loads(r.stdout)
if r.returncode == 0 or j["ok"] is not False or j["latency_ms"] is not None:
    err(f"ping to closed port must fail with null latency: {j}")
if "icmp" in j["method"].lower() and "no icmp" not in j["method"].lower():
    err("method string must state no ICMP is used")
stop.set()
listener.close()
ok("ping measures TCP connect time; closed port -> ok:false, latency null")

# --- 6. No-network degradation ---------------------------------------------------------
sb = Sandbox()
ni = sb.run_json("netinfo")  # sysfs root exists but is EMPTY
if ni["interfaces"] != []:
    err(f"empty sysfs must yield empty interfaces, got {ni['interfaces']}")
if "never fabricated" not in ni["note"]:
    err("netinfo must document honest degradation")
# sysfs root missing entirely
sb.env_missing = dict(sb.env())
sb.env_missing["NORD_REMOTE_SYSFS"] = str(pathlib.Path(sb.td.name) / "nope")
r = subprocess.run([sys.executable, str(BACKEND), "netinfo"],
                   capture_output=True, text=True, env=sb.env_missing)
j = json.loads(r.stdout)
if r.returncode != 0 or j["interfaces"] != []:
    err("missing sysfs root must degrade gracefully, not crash")
ok("netinfo degrades gracefully with empty/missing sysfs")

# --- 7. Profiles, favorites, sorting ------------------------------------------------------
sb = Sandbox()
sb.run_json("hosts", "add", "zebra", "--address", "zebra.test", "--type", "moonlight")
sb.run_json("hosts", "add", "alpha", "--address", "alpha.test", "--type", "chiaki")
r = sb.run_json("profile", "set", "zebra", "--res", "720p", "--bitrate", "5000")
if r["profile"] != {"resolution": "720p", "bitrate_kbps": 5000}:
    err(f"profile set wrong: {r}")
g = sb.run_json("profile", "get", "zebra")
if g["profile"]["resolution"] != "720p":
    err("profile get did not round-trip")
r = sb.run("profile", "set", "zebra", "--res", "720p", "--bitrate", "999999999")
if r.returncode == 0:
    err("out-of-range bitrate must be rejected")
f = sb.run_json("favorite", "zebra")
if f["favorite"] is not True:
    err("favorite must set true")
f = sb.run_json("favorite", "zebra", "--unset")
if f["favorite"] is not False:
    err("favorite --unset must set false")
sb.run_json("favorite", "zebra")
order = list(sb.run_json("hosts", "list")["hosts"].keys())
if order[0] != "zebra":
    err(f"favorites must sort first, got {order}")
ok("profiles stored/validated; favorites toggle and sort first")

# --- 8. Write isolation: the tool writes ONLY its registry (+ explicit .desktop) ----------
sb = Sandbox()
before = tree_snapshot(sb.home)
sb.run_json("hosts", "add", "living-room-pc",
            "--address", "living-room-pc.test", "--type", "moonlight")
sb.run_json("profile", "set", "living-room-pc", "--res", "800p", "--bitrate", "10000")
sb.run_json("favorite", "living-room-pc")
sb.run_json("detect")
sb.run_json("launch", "living-room-pc")          # dry-run
sb.run_json("hosts", "list")
sb.run_json("netinfo")
mid = tree_snapshot(sb.home)
created = mid - before
if created != {".config/nord/remote.json"}:
    err(f"tool must write ONLY its registry; created: {sorted(created)}")
# shortcut intentionally writes ONE .desktop helper and nothing else
sc = sb.run_json("shortcut", "living-room-pc")
final = tree_snapshot(sb.home)
new_files = final - mid
expected = {".local/share/applications/nord-remote-living-room-pc.desktop"}
if new_files != expected:
    err(f"shortcut must write exactly one .desktop helper; created: {sorted(new_files)}")
if sc["shortcuts_vdf_touched"] is not False:
    err("shortcut must report shortcuts_vdf_touched=false")
desktop = sb.home / ".local/share/applications/nord-remote-living-room-pc.desktop"
content = desktop.read_text()
if "Exec=/usr/local/bin/nord-remote launch living-room-pc --execute" not in content:
    err(f".desktop Exec line wrong: {content}")
if "shortcuts.vdf" in content:
    err(".desktop helper must not reference shortcuts.vdf")
ok("write isolation: only remote.json, plus the explicit .desktop helper")

if failures:
    print(f"\ntest-nord-remote FAILED ({len(failures)} errors)", file=sys.stderr)
    sys.exit(1)
print("\ntest-nord-remote OK")
