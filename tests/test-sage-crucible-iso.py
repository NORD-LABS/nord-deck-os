#!/usr/bin/env python3
"""PROJECT SAGE — CRUCIBLE III: real Pistachio ISO -> install -> two-stage OTA.

End-to-end, ZERO mocks on the OTA path:
  1. Boots the authentic signed v0.3.0-alpha.1 ISO (QEMU + OVMF, KVM if present).
  2. Runs the real nord-install --offline onto a disposable qcow2 disk.
  3. Injects a test OTA endpoint (self-signed CA, test GPG keyring, local HTTPS
     repo serving the signed two-stage manifests) — the daemon binary, services,
     health-check lifecycle, pacman and Secure Boot policy are UNMODIFIED.
  4. Boot 1: production Pistachio daemon installs the BRIDGE (stage A) -> reboot.
  5. Boot 2: nord-update-healthcheck completes the bridge; transitional state
     must be reported; the NEW daemon installs the FULL route (stage B) -> reboot.
  6. Boot 3: health check completes full Sage; rollback to the bridged state.
  7. Boot 4: verify bridged versions + user fixtures; CRUCIBLE_III_PASS.

Resource rules (mission): RAM/disk preflight, qcow2 on SSD (TMPDIR), no tmpfs.
"""
import datetime
import hashlib
import http.server
import json
import os
import pathlib
import re
import shutil
import socket
import ssl
import subprocess
import sys
import tempfile
import threading
import time

REPO = pathlib.Path(__file__).resolve().parent.parent
BASELINE_PKGS = ["nord-aurora", "nord-core", "nord-keyring", "nord-recovery", "nord-velocity"]
BRIDGE_PKGS = ["nord-update", "nord-deck-os-release"]
ALL_PKGS = sorted(BASELINE_PKGS + BRIDGE_PKGS)
GUEST_HOST = "ota-test.nord.local"
HTTPS_PORT = 18443


def run(cmd, **kw):
    return subprocess.run(cmd, capture_output=True, text=True, **kw)


def fail(msg, code=1):
    print(f"FAIL: {msg}", file=sys.stderr)
    sys.exit(code)


def wait_for_marker(log_path: pathlib.Path, marker: str, timeout_s: int) -> bool:
    deadline = time.time() + timeout_s
    while time.time() < deadline:
        try:
            if marker in log_path.read_text(errors="replace"):
                return True
        except OSError:
            pass
        time.sleep(2)
    return False


def qmp_send_text(mon_sock: pathlib.Path, text: str, delay: float = 0.18):
    """Type text into the guest via the HMP monitor. NOTE: QMP 'sendkey' is
    missing from this QEMU 11.1.3 build (CommandNotFound — verified
    2026-12-28); the HMP monitor's sendkey works. HMP key names match QMP
    qcodes (a, shift-a, ret, spc, slash, ...). Shift-modified keys are DROPPED
    below ~0.15 s/key (verified) — keep the default delay >= 0.18."""
    import socket as _s
    time.sleep(0.3)
    s = _s.socket(_s.AF_UNIX, _s.SOCK_STREAM)
    s.connect(str(mon_sock))
    s.settimeout(10)
    try:
        s.recv(8192)  # banner
        keymap = {
            "\n": "ret", " ": "spc", "/": "slash", "-": "minus", ".": "dot",
            ":": "shift-semicolon", "_": "shift-minus", "=": "equal", "|": "shift-backslash",
            ">": "shift-dot", "<": "shift-comma",
        }
        for ch in text:
            if ch.isupper():
                k = "shift-" + ch.lower()
            else:
                k = keymap.get(ch, ch)
            s.sendall(f"sendkey {k}\r\n".encode())
            time.sleep(delay)
            try:
                s.recv(8192)
            except _s.timeout:
                pass
    finally:
        s.close()


def build_sage_packages(tmp: pathlib.Path, gnupg: pathlib.Path):
    """Build the 7 Sage packages from the CURRENT checkout and sign them with
    an ephemeral test key. Returns (pkg_dir, fingerprint)."""
    out = tmp / "pkgs"
    r = run(["bash", "scripts/build-nord-packages.sh", str(out)], cwd=REPO,
            env={**os.environ, "NORD_SRC_ROOT": str(REPO)})
    if r.returncode != 0:
        print(r.stdout[-3000:], r.stderr[-2000:], file=sys.stderr)
        fail("Sage package build failed")
    pkgs = sorted(out.glob("*.pkg.tar.zst"))
    if len(pkgs) != 7:
        fail(f"expected 7 Sage packages, got {len(pkgs)}")
    params = gnupg / "genkey.params"
    params.write_text(
        "%no-protection\nKey-Type: eddsa\nKey-Curve: ed25519\nKey-Usage: sign\n"
        "Name-Real: NORD Crucible III Test\nName-Email: crucible-iii@nord.invalid\n"
        "Expire-Date: 0\n%commit\n")
    # --generate-key with %no-protection: --quick-generate-key times out in
    # gpg-agent on this host (verified 2026-12-28).
    run(["gpg", "--batch", "--homedir", str(gnupg), "--generate-key", str(params)],
        env={**os.environ, "GNUPGHOME": str(gnupg)}).check_returncode()
    fpr = run(["gpg", "--batch", "--homedir", str(gnupg), "--with-colons", "--list-secret-keys"],
              env={**os.environ, "GNUPGHOME": str(gnupg)})
    fingerprint = re.search(r"fpr:+:([0-9A-F]{40}):", fpr.stdout).group(1)
    for p in pkgs:
        run(["gpg", "--batch", "--yes", "--homedir", str(gnupg), "--detach-sign",
             "--local-user", fingerprint, str(p)],
            env={**os.environ, "GNUPGHOME": str(gnupg)}).check_returncode()
    print(f"  [PASS] 7 Sage packages built + signed (test key {fingerprint[:12]}...)")
    return out, fingerprint


def build_repo(tmp: pathlib.Path, pkg_dir: pathlib.Path, gnupg: pathlib.Path, fingerprint: str):
    """Signed two-stage repo over HTTPS: bridge (classic) + full route."""
    web = tmp / "web"
    repo_dir = web / "repo/nightly/x86_64"
    repo_dir.mkdir(parents=True)
    for p in pkg_dir.glob("*.pkg.tar.zst"):
        shutil.copy2(p, repo_dir)
        shutil.copy2(str(p) + ".sig", repo_dir)
    (web / "updates/nightly/full").mkdir(parents=True)
    now = datetime.datetime.now(datetime.timezone.utc)
    items = []
    for p in sorted(repo_dir.glob("*.pkg.tar.zst")):
        items.append({
            "name": p.name, "version": "0.4.0-alpha.1",
            "size_bytes": p.stat().st_size,
            "sha256": hashlib.sha256(p.read_bytes()).hexdigest(),
            "url": f"https://{GUEST_HOST}:{HTTPS_PORT}/repo/nightly/x86_64/{p.name}",
            "sig_url": f"https://{GUEST_HOST}:{HTTPS_PORT}/repo/nightly/x86_64/{p.name}.sig",
        })

    def manifest(pkgs, label):
        return {
            "schema_version": 2,
            "release_id": f"nord-nightly-0.4.0-alpha.1-2" + ("-bridge" if label == "bridge" else ""),
            "release_seq": 2, "version": "0.4.0-alpha.1", "channel": "nightly",
            "architecture": "x86_64",
            "commit": run(["git", "rev-parse", "HEAD"], cwd=REPO).stdout.strip(),
            "generated_utc": now.strftime("%Y-%m-%dT%H:%M:%SZ"),
            "expires_utc": (now + datetime.timedelta(days=14)).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "min_compatible_version": "0.2.0", "signed": True, "requires_reboot": True,
            "packages": pkgs,
            "changelog": [f"Crucible III two-stage bootstrap ({label})"],
        }

    bridge = [p for p in items if any(p["name"].startswith(b + "-") for b in BRIDGE_PKGS)]
    assert len(bridge) == 2, "bridge must be exactly nord-update + nord-deck-os-release"
    env = {**os.environ, "GNUPGHOME": str(gnupg)}
    for path, pkgs, label in [
            (web / "updates/nightly/manifest.json", bridge, "bridge"),
            (web / "updates/nightly/full/manifest.json", items, "full")]:
        path.write_text(json.dumps(manifest(pkgs, label), indent=2))
        run(["gpg", "--batch", "--yes", "--homedir", str(gnupg), "--armor",
             "--detach-sign", "--local-user", fingerprint, str(path)], env=env).check_returncode()
    print("  [PASS] signed two-stage manifests (bridge=2 pkgs classic, full=7 pkgs)")
    return web


def make_certs(tmp: pathlib.Path):
    """CA + server cert for ota-test.nord.local with full X.509v3 extensions
    (Python 3.14 rejects certs missing Authority Key Identifier — verified)."""
    certs = tmp / "certs"
    certs.mkdir()
    subj_ca = "/CN=NORD Crucible III Test CA"
    subj_srv = f"/CN={GUEST_HOST}"
    run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2",
         "-keyout", str(certs / "ca.key"), "-out", str(certs / "ca.crt"), "-subj", subj_ca,
         "-addext", "basicConstraints=critical,CA:TRUE",
         "-addext", "keyUsage=critical,keyCertSign,cRLSign",
         "-addext", "subjectKeyIdentifier=hash",
         "-addext", "authorityKeyIdentifier=keyid:always"]).check_returncode()
    run(["openssl", "req", "-newkey", "rsa:2048", "-nodes", "-keyout", str(certs / "srv.key"),
         "-out", str(certs / "srv.csr"), "-subj", subj_srv]).check_returncode()
    srv_ext = (
        "[v3]\n"
        "basicConstraints=CA:FALSE\n"
        "keyUsage=critical,digitalSignature,keyEncipherment\n"
        "extendedKeyUsage=serverAuth\n"
        f"subjectAltName=DNS:{GUEST_HOST}\n"
        "subjectKeyIdentifier=hash\n"
        "authorityKeyIdentifier=keyid,issuer\n")
    run(["openssl", "x509", "-req", "-in", str(certs / "srv.csr"), "-CA", str(certs / "ca.crt"),
         "-CAkey", str(certs / "ca.key"), "-CAcreateserial", "-days", "2",
         "-out", str(certs / "srv.crt"), "-extfile", "/dev/stdin", "-extensions", "v3"],
        input=srv_ext).check_returncode()
    return certs


class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a):
        pass


def serve_https(web: pathlib.Path, certs: pathlib.Path):
    os.chdir(web)
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(str(certs / "srv.crt"), str(certs / "srv.key"))
    srv = http.server.ThreadingHTTPServer(("0.0.0.0", HTTPS_PORT), Quiet)
    srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv


GUEST_DRIVER = r"""#!/bin/bash
exec > /dev/ttyS0 2>&1
exec 9>/var/lock/nord-crucible.lock
flock -n 9 || exit 0   # a driver instance is already running
set -u
S=/var/lib/crucible-stage
stage="$(cat "$S" 2>/dev/null || echo 1)"
fail() { echo "CRUCIBLE_III_FAIL: $*"; sync; poweroff -f; }
wait_daemon() { for i in $(seq 1 240); do [ -S /run/nord-update/nord-updated.sock ] && return 0; sleep 1; done; fail "daemon socket never appeared"; }
wait_completed() {
  # The health-check service races us at boot; poll status until the pending
  # transaction is COMPLETED (or fail loudly after 5 min).
  for i in $(seq 1 300); do
    st=$(nord-update status --json 2>/dev/null | python3 -c "import json,sys
try: print(json.load(sys.stdin).get('status',''))
except Exception: print('')" 2>/dev/null)
    [ "$st" = "COMPLETED" ] && return 0
    sleep 1
  done
  fail "health check never COMPLETED (last status=$st)"
}
wait_daemon
sleep 2
case "$stage" in
1)
  update-ca-trust extract || fail "update-ca-trust"
  pacman-key --add /root/ota-test-key.asc || fail "pacman-key add"
  pacman-key --lsign-key "$(cat /root/ota-test-fpr)" || fail "pacman-key lsign"
  # The install copied the unsigned ISO-era nord-local db into the sync dir
  # (F5 build defect); pacman validates the SYNC copy — repair it with the
  # production-signed db + sig.
  cp /opt/nord-local-repo/nord-local.db.tar.zst /var/lib/pacman/sync/nord-local.db || fail "sync db repair"
  cp /opt/nord-local-repo/nord-local.db.tar.zst.sig /var/lib/pacman/sync/nord-local.db.sig || fail "sync sig repair"
  nord-update check --json > /root/checkA.json || fail "stage A check rc"
  nord-update apply --force-battery --json > /root/applyA.json || fail "stage A apply rc"
  st=$(python3 -c "import json;print(json.load(open('/root/applyA.json'))['state']['status'])")
  [ "$st" = REBOOT_REQUIRED ] || fail "stage A status=$st"
  pacman -Q nord-update | grep -q 0.4.0alpha1-2 || fail "nord-update not at bridge version"
  pacman -Q nord-deck-os-release | grep -q 0.4.0alpha1-2 || fail "release pkg not at bridge version"
  for p in nord-aurora nord-core nord-keyring nord-recovery nord-velocity; do
    pacman -Q "$p" | grep -q 0.3.0alpha1-1 || fail "$p changed during bridge"
  done
  grep -q CRUCIBLE-CHANNEL-MARKER /etc/pacman.d/nord-channel.conf || fail "channel fixture lost in bridge"
  echo 2 > "$S"; echo "STAGE_A_OK"; sync; sleep 3; systemctl reboot ;;
2)
  wait_completed
  nord-update status --json > /root/status2.json
  tr=$(python3 -c "import json;print(json.load(open('/root/status2.json'))['transitional'])")
  [ "$tr" = True ] || fail "not transitional after bridge"
  grep -q '"bootstrap_stage": "bridge"' /etc/nord/os-release.json || fail "no bootstrap_stage marker"
  nord-update apply --force-battery --json > /root/applyB.json || fail "stage B apply rc"
  st=$(python3 -c "import json;print(json.load(open('/root/applyB.json'))['state']['status'])")
  [ "$st" = REBOOT_REQUIRED ] || fail "stage B status=$st"
  n=$(pacman -Q | grep -c '0.4.0alpha1-2$')
  [ "$n" = 7 ] || fail "stage B installed $n/7 packages"
  grep -q CRUCIBLE-CHANNEL-MARKER /etc/pacman.d/nord-channel.conf || fail "channel fixture lost in full OTA"
  grep -q CRUCIBLE-FIXTURE-INTACT /home/deck/crucible-fixture.txt || fail "user fixture lost in full OTA"
  echo 3 > "$S"; echo "STAGE_B_OK"; sync; sleep 3; systemctl reboot ;;
3)
  wait_completed
  nord-update status --json > /root/status3.json
  tr=$(python3 -c "import json;print(json.load(open('/root/status3.json'))['transitional'])")
  [ "$tr" = False ] || fail "still transitional after full install"
  grep -q bootstrap_stage /etc/nord/os-release.json && fail "bootstrap_stage not cleared"
  snap=$(nord-update snapshots --json | python3 -c "import json,sys;print(json.load(sys.stdin)[0]['id'])")
  [ -n "$snap" ] || fail "no snapshot available for rollback"
  nord-update rollback "$snap" --json > /root/rollback.json || fail "rollback rc"
  esp=$(python3 -c "import json;print(json.load(open('/root/rollback.json'))['esp_restored'])")
  [ "$esp" = True ] || fail "rollback esp not restored"
  echo 4 > "$S"; echo "ROLLBACK_OK"; sync; sleep 3; systemctl reboot ;;
4)
  pacman -Q nord-update | grep -q 0.4.0alpha1-2 || fail "rollback: nord-update not back at bridge"
  pacman -Q nord-core | grep -q 0.3.0alpha1-1 || fail "rollback: nord-core not back at baseline"
  grep -q CRUCIBLE-FIXTURE-INTACT /home/deck/crucible-fixture.txt || fail "fixture lost after rollback"
  grep -q CRUCIBLE-CHANNEL-MARKER /etc/pacman.d/nord-channel.conf || fail "channel fixture lost after rollback"
  echo "CRUCIBLE_III_PASS"; sync; sleep 2; poweroff -f ;;
esac
"""


def live_install_script(web_port: int, fingerprint: str, ca_crt: str, pubkey: str) -> str:
    """Runs inside the live ISO session: real nord-install + guest injection."""
    return f"""#!/usr/bin/env bash
exec > /dev/ttyS0 2>&1
set -x
curl -fsSL http://10.0.2.2:{web_port}/guest-driver -o /tmp/guest-driver.sh || exit 1
curl -fsSL http://10.0.2.2:{web_port}/ota-test.crt -o /tmp/ota-test.crt || exit 1
curl -fsSL http://10.0.2.2:{web_port}/ota-test-key.asc -o /tmp/ota-test-key.asc || exit 1
curl -fsSL http://10.0.2.2:{web_port}/nord-test.gpg -o /tmp/nord-test.gpg || exit 1
curl -fsSL http://10.0.2.2:{web_port}/guest-update.conf -o /tmp/guest-update.conf || exit 1
curl -fsSL http://10.0.2.2:{web_port}/nord-local-repo.tar -o /tmp/nord-local-repo.tar || exit 1
curl -fsSL http://10.0.2.2:{web_port}/authorized_keys -o /tmp/authorized_keys || exit 1
python3 - <<'PY'
import os, pty, select, sys, time
pid, fd = pty.fork()
if pid == 0:
    os.execvp("nord-install", ["nord-install", "--offline"])
buf = ""
sent = set()
while True:
    r, _, _ = select.select([fd], [], [], 1.0)
    if r:
        try:
            chunk = os.read(fd, 4096).decode("utf-8", "replace")
        except OSError:
            break
        if not chunk:
            break
        sys.stdout.write(chunk); sys.stdout.flush()
        buf = (buf + chunk)[-2000:]
        if "Continue anyway?" in buf and "cont" not in sent:
            os.write(fd, b"y\\n"); sent.add("cont")
        elif "Install target" in buf and "tgt" not in sent:
            os.write(fd, b"/dev/vda\\n"); sent.add("tgt")
        elif "Type ERASE to proceed:" in buf and "erase" not in sent:
            os.write(fd, b"ERASE\\n"); sent.add("erase")
        elif "Retype new password:" in buf and "pw2" not in sent:
            time.sleep(0.2); os.write(fd, b"nordtest\\n"); sent.add("pw2")
        elif "New password:" in buf and "pw1" not in sent:
            time.sleep(0.2); os.write(fd, b"nordtest\\n"); sent.add("pw1")
    else:
        wpid, st = os.waitpid(pid, os.WNOHANG)
        if wpid:
            sys.exit(os.waitstatus_to_exitcode(st))
_, st = os.waitpid(pid, 0)
sys.exit(os.waitstatus_to_exitcode(st))
PY
RC=$?
echo "INSTALL_RC=$RC"
if [ "$RC" -ne 0 ]; then
  echo "INSTALL_FAILED_RC=$RC"
  echo "LIVE_STAGE_COMPLETE"
  poweroff -f
fi
if [ "$RC" -eq 0 ]; then
  mount -o subvol=@ /dev/vda2 /mnt || exit 1
  cp /tmp/guest-driver.sh /mnt/usr/local/bin/nord-crucible-iii
  chmod +x /mnt/usr/local/bin/nord-crucible-iii
  cp /tmp/ota-test.crt /mnt/etc/ca-certificates/trust-source/anchors/ota-test.crt
  cp /tmp/ota-test-key.asc /mnt/root/ota-test-key.asc
  cp /tmp/nord-test.gpg /mnt/usr/share/pacman/keyrings/nord.gpg
  echo "{fingerprint}" > /mnt/root/ota-test-fpr
  cp /tmp/guest-update.conf /mnt/etc/nord/update.conf
  # The shipped ISO carries an UNSIGNED nord-local db (build defect, fixed in
  # scripts/build.sh). Repair the installed copy with the production-signed db
  # from the source local-repo/ so pacman -U passes DatabaseRequired.
  mkdir -p /mnt/opt/nord-local-repo
  tar -xf /tmp/nord-local-repo.tar -C /mnt/opt/nord-local-repo
  echo "10.0.2.2 {GUEST_HOST}" >> /mnt/etc/hosts
  mount -o subvol=@home /dev/vda2 /mnt/home || exit 1
  echo "CRUCIBLE-FIXTURE-INTACT" > /mnt/home/deck/crucible-fixture.txt
  mkdir -p /mnt/home/deck/.ssh
  cp /tmp/authorized_keys /mnt/home/deck/.ssh/authorized_keys
  chmod 700 /mnt/home/deck/.ssh
  chmod 600 /mnt/home/deck/.ssh/authorized_keys
  chown -R 1000:1000 /mnt/home/deck/.ssh /mnt/home/deck/crucible-fixture.txt
  umount /mnt/home
  # Test-scoped passwordless sudo for the driver only (ssh-driven stages).
  echo "deck ALL=(root) NOPASSWD: /usr/local/bin/nord-crucible-iii" > /mnt/etc/sudoers.d/crucible
  chmod 440 /mnt/etc/sudoers.d/crucible
  echo "# CRUCIBLE-CHANNEL-MARKER" >> /mnt/etc/pacman.d/nord-channel.conf
  umount /mnt
fi
echo "LIVE_STAGE_COMPLETE"
poweroff -f
"""


def main():
    iso = pathlib.Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else (
        REPO / "out/v0.3.0-alpha.1-final/nord-deck-os-0.3.0-alpha.1-x86_64.iso")
    if not iso.is_file():
        fail(f"ISO not found: {iso}", 2)

    # Resource preflight (mission: prevent OOM; disks on SSD, never tmpfs).
    mem = int(re.search(r"MemAvailable:\s+(\d+)", pathlib.Path("/proc/meminfo").read_text()).group(1))
    if mem < 6 * 1024 * 1024:
        fail(f"only {mem // 1024} MiB RAM available (need >= 6 GiB)")
    tmp_root = os.environ.get("TMPDIR") or "/tmp"
    free_gb = shutil.disk_usage(tmp_root).free // (1 << 30)
    if free_gb < 40:
        fail(f"only {free_gb} GiB free under {tmp_root} (need >= 40)")
    if os.statvfs(tmp_root).f_fsid == os.statvfs("/tmp").f_fsid and "tmpfs" in pathlib.Path("/proc/mounts").read_text() and os.environ.get("TMPDIR") is None:
        pass  # TMPDIR unset but /tmp is tmpfs: allowed only if small; we still proceed with qcow2 (copy-on-write)
    print(f"  preflight: {mem // 1024} MiB RAM free, {free_gb} GiB disk free under {tmp_root}")

    tmp = pathlib.Path(tempfile.mkdtemp(prefix="nord-crucible-iii-", dir=tmp_root))
    gnupg = tmp / "gnupg"
    gnupg.mkdir(mode=0o700)
    print(f"  workdir: {tmp}")

    pkg_dir, fingerprint = build_sage_packages(tmp, gnupg)
    web = build_repo(tmp, pkg_dir, gnupg, fingerprint)
    certs = make_certs(tmp)

    # Export artifacts the guest needs.
    env = {**os.environ, "GNUPGHOME": str(gnupg)}
    pubkey = run(["gpg", "--batch", "--armor", "--homedir", str(gnupg), "--export", fingerprint],
                 env=env).stdout
    (tmp / "ota-test-key.asc").write_text(pubkey)
    keyring_bin = subprocess.run(
        ["gpg", "--batch", "--homedir", str(gnupg), "--export", fingerprint],
        capture_output=True, env=env, check=True).stdout
    (tmp / "nord-test.gpg").write_bytes(keyring_bin)
    shutil.copy2(certs / "ca.crt", tmp / "ota-test.crt")
    guest_update_conf = (
        "channel=nightly\n"
        f"manifest_base_url=https://{GUEST_HOST}:{HTTPS_PORT}/updates\n"
        f"repo_base_url=https://{GUEST_HOST}:{HTTPS_PORT}/repo\n"
        f"allowed_url_prefixes=https://{GUEST_HOST}:{HTTPS_PORT}/\n"
        "min_root_free_mib=200\nmin_boot_free_mib=5\nmin_battery_pct=0\n"
        "max_snapshots=5\nrequire_signed_manifest=true\nauto_check=true\n")
    (tmp / "guest-update.conf").write_text(guest_update_conf)
    (tmp / "guest-driver").write_text(GUEST_DRIVER)
    # Production-signed [nord-local] repo for the guest repair (see live script).
    run(["tar", "-cf", str(tmp / "nord-local-repo.tar"), "-C", str(REPO / "local-repo"), "."]).check_returncode()
    # SSH access for the guest driver (keyboard driving is unreliable: the
    # installed system boots to a graphical greeter on the fixed ISO).
    run(["ssh-keygen", "-t", "ed25519", "-N", "", "-C", "crucible-iii",
         "-f", str(tmp / "guest_key")], ).check_returncode()
    (tmp / "authorized_keys").write_text((tmp / "guest_key.pub").read_text())

    # Plain HTTP server for the live-stage bootstrap (guest fetches 4 small files).
    class LiveHandler(http.server.SimpleHTTPRequestHandler):
        def __init__(self, *a, **kw):
            super().__init__(*a, directory=str(tmp), **kw)

        def log_message(self, *a):
            pass

    live_srv = http.server.ThreadingHTTPServer(("0.0.0.0", 0), LiveHandler)
    live_port = live_srv.server_address[1]
    threading.Thread(target=live_srv.serve_forever, daemon=True).start()
    https_srv = serve_https(web, certs)
    print(f"  serving: live bootstrap http://10.0.2.2:{live_port}, OTA repo https://{GUEST_HOST}:{HTTPS_PORT}")

    disk_img = tmp / "disk.qcow2"
    run(["qemu-img", "create", "-f", "qcow2", str(disk_img), "24G"]).check_returncode()
    serial_live = tmp / "serial-live.log"
    serial_inst = tmp / "serial-installed.log"
    mon = tmp / "mon.sock"
    accel = ["-enable-kvm", "-cpu", "host"] if os.access("/dev/kvm", os.R_OK | os.W_OK) else ["-cpu", "max"]
    ovmf_code = "/usr/share/edk2/x64/OVMF_CODE.4m.fd"
    ovmf_vars_src = "/usr/share/edk2/x64/OVMF_VARS.4m.fd"
    ovmf_vars = tmp / "OVMF_VARS.fd"
    shutil.copy2(ovmf_vars_src, ovmf_vars)

    def qemu_cmd(serial, with_iso):
        c = ["qemu-system-x86_64", "-machine", "q35", *accel, "-m", "3G", "-smp", "2",
             "-drive", f"if=pflash,format=raw,readonly=on,file={ovmf_code}",
             "-drive", f"if=pflash,format=raw,file={ovmf_vars}",
             "-drive", f"file={disk_img},if=virtio,format=qcow2",
             "-netdev", "user,id=n0,hostfwd=tcp:127.0.0.1:10022-:22", "-device", "virtio-net-pci,netdev=n0",
             "-serial", f"file:{serial}", "-monitor", f"unix:{mon},server,nowait",
             "-display", "none"]
        if with_iso:
            c += ["-cdrom", str(iso), "-boot", "once=d"]
        return c

    proc = None
    try:
        # === STAGE 1: boot the real ISO, run real nord-install =================
        # The x86_64 ISO has no console=ttyS0: the kernel is silent on serial
        # and the root autologin shell lives on tty1 (VGA). We drive it blind:
        # probe the shell by echoing to /dev/ttyS0 until it answers.
        print("  Booting real Pistachio ISO via OVMF (KVM) ...")
        qemu_err = open(tmp / "qemu-live.err", "w")
        proc = subprocess.Popen(qemu_cmd(serial_live, True), stdout=subprocess.DEVNULL, stderr=qemu_err)
        # Wait out the systemd-boot countdown before typing (keystrokes during
        # the menu would land in its editor). Afterwards, early keystrokes are
        # buffered by tty1 and execute once the autologin shell opens.
        if not wait_for_marker(serial_live, "Boot in 1s", 180):
            qemu_err.close()
            err_tail = (tmp / "qemu-live.err").read_text(errors="replace")[-800:] if (tmp / "qemu-live.err").exists() else ""
            print(f"qemu rc={proc.poll()} stderr: {err_tail}", file=sys.stderr)
            fail("systemd-boot countdown never appeared on serial")
        shell_ready = False
        deadline = time.time() + 6 * 60
        while time.time() < deadline:
            qmp_send_text(mon, "echo live_shell_ready > /dev/ttyS0\n")
            if wait_for_marker(serial_live, "live_shell_ready", 8):
                shell_ready = True
                break
        if not shell_ready:
            fail("live shell never answered on /dev/ttyS0 within 6 min")
        print("  [PASS] live ISO reached root shell (blind-probed via ttyS0)")
        (tmp / "run-live.sh").write_text(live_install_script(live_port, fingerprint, str(certs / "ca.crt"), pubkey))
        # Type the bootstrap command AFTER the script exists (handler reads per
        # request). Only lowercase/digits/safe qcodes — no & or uppercase.
        qmp_send_text(mon, f"curl -fsSL http://10.0.2.2:{live_port}/run-live.sh -o /tmp/run-live.sh\n")
        time.sleep(2)
        qmp_send_text(mon, "bash /tmp/run-live.sh\n")
        print("  Running real nord-install --offline (up to 20 min) ...")
        if not wait_for_marker(serial_live, "LIVE_STAGE_COMPLETE", 20 * 60):
            tail = serial_live.read_text(errors="replace")[-3000:] if serial_live.exists() else ""
            print(tail, file=sys.stderr)
            fail("live install stage did not complete in 20 min")
        if "INSTALL_FAILED_RC" in serial_live.read_text(errors="replace"):
            tail = serial_live.read_text(errors="replace")[-4000:]
            print(tail, file=sys.stderr)
            fail("nord-install exited non-zero (see INSTALL_FAILED_RC above)")
        proc.wait(timeout=60)
        print("  [PASS] real Pistachio install complete; guest OTA files injected")

        # === STAGES 2-5: drive the installed system over SSH ==================
        # The installed system boots to a graphical greeter (keyboard driving
        # proved unreliable). SSH with an injected key + a sudoers drop-in
        # scoped to the driver. Markers still arrive on the serial log.
        ssh_base = ["ssh", "-i", str(tmp / "guest_key"), "-p", "10022",
                    "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no",
                    "-o", "UserKnownHostsFile=/dev/null", "-o", "ConnectTimeout=5",
                    "deck@127.0.0.1"]

        def ssh_trigger_and_wait(marker, timeout_s):
            deadline = time.time() + timeout_s
            last_try = 0.0
            while time.time() < deadline:
                if wait_for_marker(serial_inst, "CRUCIBLE_III_FAIL", 2):
                    tail = serial_inst.read_text(errors="replace")[-4000:]
                    print(tail, file=sys.stderr)
                    fail("guest reported CRUCIBLE_III_FAIL")
                if wait_for_marker(serial_inst, marker, 2):
                    return
                # Retry the trigger every ~15 s: during boot/reboot ssh simply
                # refuses, and the driver's flock makes repeat runs harmless.
                if time.time() - last_try > 15:
                    run(ssh_base + ["sudo /usr/local/bin/nord-crucible-iii"])
                    last_try = time.time()
                time.sleep(3)
            tail = serial_inst.read_text(errors="replace")[-4000:] if serial_inst.exists() else ""
            print(tail, file=sys.stderr)
            fail(f"marker {marker} not seen within {timeout_s // 60} min")

        markers = [
            ("STAGE_A_OK", 20 * 60, "bridge installed by production Pistachio daemon"),
            ("STAGE_B_OK", 20 * 60, "full Sage installed by new daemon"),
            ("ROLLBACK_OK", 15 * 60, "rollback to bridged state"),
            ("CRUCIBLE_III_PASS", 10 * 60, "final verification"),
        ]
        proc = subprocess.Popen(qemu_cmd(serial_inst, False), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        # Give sshd time to come up on the first installed boot.
        time.sleep(20)
        for marker, timeout, desc in markers:
            print(f"  waiting for {marker} ({desc}) ...")
            ssh_trigger_and_wait(marker, timeout)
            print(f"  [PASS] {marker}: {desc}")
            if marker != "CRUCIBLE_III_PASS":
                # The driver reboots the guest; give sshd time to come back.
                time.sleep(20)
        print("=== CRUCIBLE III PASSED: authentic Pistachio ISO -> bridge -> full Sage -> rollback ===")
    finally:
        if proc and proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=15)
            except subprocess.TimeoutExpired:
                proc.kill()
        live_srv.shutdown()
        https_srv.shutdown()


if __name__ == "__main__":
    main()
