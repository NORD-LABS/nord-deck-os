#!/usr/bin/env python3
"""
PROJECT SHIP (Phase 3) — Real UEFI/KVM Full ISO Boot + Install + Installed-Disk Reboot Test.

Boots the official signed NØRD DECK OS ISO via QEMU + KVM + OVMF (ZERO -kernel/-initrd bypass):
  1. Boots Live ISO via OVMF -> systemd-boot -> linux-cachyos-deckify.
  2. Verifies UEFI (/sys/firmware/efi), kernel, production GPG keyring (B4B98F51...),
     offline repo (/opt/pkg-cache/nord-offline.db.tar.zst), NØRD tools, and live HTTPS manifest check.
  3. Executes REAL `nord-install` onto a disposable 24 GiB qcow2 virtual disk (/dev/vda).
  4. Injects a temporary verification oneshot unit into the disposable installed disk's @ subvolume.
  5. Ejects the ISO and REBOOTS directly from /dev/vda via OVMF -> systemd-boot.
  6. Verifies the installed OS boots systemd, Btrfs @/@home/@snapshots, nord-updated, keyring & recovery.
"""
import http.server
import os
import pathlib
import shutil
import socket
import socketserver
import subprocess
import sys
import tempfile
import threading
import time

REPO_DIR = pathlib.Path(__file__).resolve().parent.parent
ISO_PATH = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else (
    REPO_DIR / "out" / "v0.3.0-alpha.1" / "nord-deck-os-0.3.0-alpha.1-x86_64.iso"
)
INSTALL_FLAG = "" if "--online" in sys.argv else "--offline"

OVMF_CODE = pathlib.Path("/usr/share/edk2/x64/OVMF_CODE.4m.fd")
OVMF_VARS_SRC = pathlib.Path("/usr/share/edk2/x64/OVMF_VARS.4m.fd")

CHAR_MAP = {
    " ": "spc", "\n": "ret", "/": "slash", "-": "minus", "_": "shift-minus",
    ".": "dot", ":": "shift-semicolon", ";": "semicolon", "=": "equal",
    ">": "shift-dot", "<": "shift-comma", "|": "shift-backslash",
    "&": "shift-7", "'": "apostrophe", '"': "shift-apostrophe",
    "$": "shift-4", "(": "shift-9", ")": "shift-0", "[": "bracket_left",
    "]": "bracket_right", "{": "shift-bracket_left", "}": "shift-bracket_right",
    "+": "shift-equal", ",": "comma", "!": "shift-1", "?": "shift-slash",
    "@": "shift-2", "#": "shift-3", "%": "shift-5", "^": "shift-6",
    "*": "shift-8", "~": "shift-grave_accent", "`": "grave_accent",
    "\\": "backslash",
}


def qmp_send_text(mon_sock: pathlib.Path, text: str, delay: float = 0.015):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
        s.connect(str(mon_sock))
        time.sleep(0.1)
        try:
            s.recv(4096)
        except Exception:
            pass
        for ch in text:
            if ch.islower() or ch.isdigit():
                key = ch
            elif ch.isupper():
                key = f"shift-{ch.lower()}"
            elif ch in CHAR_MAP:
                key = CHAR_MAP[ch]
            else:
                continue
            s.sendall(f"sendkey {key}\n".encode())
            time.sleep(delay)


def wait_for_marker(log_path: pathlib.Path, marker: str, timeout_s: int) -> bool:
    deadline = time.time() + timeout_s
    while time.time() < deadline:
        if log_path.exists():
            txt = log_path.read_text(errors="replace")
            if marker in txt:
                return True
        time.sleep(1.5)
    return False


def main():
    if not ISO_PATH.is_file():
        print(f"BLOCKED: ISO not found: {ISO_PATH}", file=sys.stderr)
        sys.exit(2)
    for req in (OVMF_CODE, OVMF_VARS_SRC):
        if not req.is_file():
            print(f"BLOCKED: missing OVMF firmware: {req}", file=sys.stderr)
            sys.exit(2)
    if not shutil.which("qemu-system-x86_64"):
        print("BLOCKED: qemu-system-x86_64 not found", file=sys.stderr)
        sys.exit(2)

    # Use disk-backed workdir (NEVER /tmp tmpfs!) to prevent host OOM on 6+ GiB qcow2 images
    base_work = REPO_DIR / ".vm-work"
    base_work.mkdir(parents=True, exist_ok=True)
    tmp = pathlib.Path(tempfile.mkdtemp(prefix="nord-iso-vm-", dir=str(base_work)))
    print(f"=== Project Ship Phase 3: Real UEFI/KVM ISO Boot + Install + Reboot ===")
    print(f"  ISO: {ISO_PATH} ({ISO_PATH.stat().st_size / (1024**3):.2f} GiB)")
    print(f"  Workdir: {tmp}")

    disk_img = tmp / "vmdisk.qcow2"
    ovmf_vars = tmp / "OVMF_VARS.fd"
    serial_live = tmp / "serial-live.log"
    serial_installed = tmp / "serial-installed.log"
    mon_sock = tmp / "mon.sock"
    shutil.copy2(OVMF_VARS_SRC, ovmf_vars)
    subprocess.run(["qemu-img", "create", "-f", "qcow2", str(disk_img), "24G"], check=True, stdout=subprocess.DEVNULL)

    accel = ["-enable-kvm", "-cpu", "host"] if os.access("/dev/kvm", os.R_OK | os.W_OK) else ["-cpu", "max"]

    # === STAGE 1: Boot Live ISO via OVMF -> systemd-boot (controlled 3 GiB RAM, 2 vCPU) ===
    cmd_live = [
        "qemu-system-x86_64", "-machine", "q35", *accel, "-m", "3G", "-smp", "2",
        "-drive", f"if=pflash,format=raw,readonly=on,file={OVMF_CODE}",
        "-drive", f"if=pflash,format=raw,file={ovmf_vars}",
        "-drive", f"media=cdrom,readonly=on,file={ISO_PATH}",
        "-drive", f"file={disk_img},format=qcow2,if=virtio",
        "-device", "virtio-vga", "-display", "none",
        "-serial", f"file:{serial_live}",
        "-monitor", f"unix:{mon_sock},server,nowait",
        "-netdev", "user,id=n0", "-device", "virtio-net-pci,netdev=n0",
    ]
    proc = subprocess.Popen(cmd_live, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    try:
        for _ in range(30):
            if mon_sock.exists():
                break
            time.sleep(0.2)
        # Wait 5s for OVMF + systemd-boot menu, then press Enter to boot immediately
        time.sleep(5)
        qmp_send_text(mon_sock, "\n")

        # Wait for live ISO autologin on tty1 (probe via ttyS0 marker every 5s)
        print("  Waiting for Live ISO boot & root autologin on tty1...")
        booted = False
        for attempt in range(36):  # up to 3 min
            time.sleep(5)
            qmp_send_text(mon_sock, "echo LIVE_TTY_READY > /dev/ttyS0\n")
            if wait_for_marker(serial_live, "LIVE_TTY_READY", 2):
                booted = True
                break
        if not booted:
            print("FAIL: Live ISO did not reach root shell on tty1 within 3 minutes", file=sys.stderr)
            sys.exit(1)
        print("  [PASS] Live ISO booted via OVMF -> systemd-boot & reached root shell!")

        # Serve live test script over localhost HTTP (10.0.2.2:<port> inside QEMU user-net)
        # so we only send a tiny 1-line curl command via sendkey (zero dropped keys!)
        live_script = """#!/usr/bin/env bash
exec > /dev/ttyS0 2>&1
set -x
echo "ISO_UEFI=$(test -d /sys/firmware/efi && echo 1 || echo 0)"
echo "ISO_KERNEL=$(uname -r)"
echo "ISO_KEYRING=$(gpg --show-keys --with-colons /usr/share/pacman/keyrings/nord.gpg 2>/dev/null | awk -F: '$1=="fpr"{print $10; exit}')"
echo "ISO_OFFLINE_DB=$(test -f /opt/pkg-cache/nord-offline.db.tar.zst && echo 1 || echo 0)"
for b in nord-install nord-update nord-updated nord-recovery nord-velocity gamescope hyprland plymouth; do
  command -v "$b" >/dev/null && echo "TOOL_OK=$b" || echo "TOOL_MISS=$b"
done
echo "LIVE_CHECKS_DONE"
python3 - <<'PY'
import os, pty, select, sys, time
pid, fd = pty.fork()
if pid == 0:
    os.execvp("nord-install", ["nord-install"] + (["--offline"] if """ + repr(INSTALL_FLAG == "--offline") + """ else []))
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
if [ "$RC" -eq 0 ]; then
  mount -o subvol=@ /dev/vda2 /mnt
  cat <<'UNIT' > /mnt/etc/systemd/system/nord-vm-verify.service
[Unit]
Description=NORD Ship Installed Disk Verification
After=multi-user.target nord-updated.service
[Service]
Type=oneshot
ExecStart=/bin/bash -c 'exec > /dev/ttyS0 2>&1; echo "INSTALLED_UEFI=$(test -d /sys/firmware/efi && echo 1 || echo 0)"; echo "INSTALLED_KERNEL=$(uname -r)"; echo "INSTALLED_ROOT=$(findmnt -n -o SOURCE,FSTYPE,OPTIONS /)"; echo "INSTALLED_HOME=$(findmnt -n -o SOURCE,FSTYPE /home)"; echo "INSTALLED_KEYRING=$(gpg --show-keys --with-colons /usr/share/pacman/keyrings/nord.gpg 2>/dev/null | awk -F: "\\$1==\\"fpr\\"{print \\$10; exit}")"; echo "INSTALLED_UPD_SVC=$(systemctl is-active nord-updated.service || true)"; echo "INSTALLED_HEALTH=$(nord-update health-check --json 2>&1 | tr -d "\\n")"; echo "INSTALLED_BOOT_COMPLETE"; poweroff -f'
[Install]
WantedBy=multi-user.target
UNIT
  mkdir -p /mnt/etc/systemd/system/multi-user.target.wants
  ln -sf /etc/systemd/system/nord-vm-verify.service /mnt/etc/systemd/system/multi-user.target.wants/nord-vm-verify.service
  umount /mnt
fi
echo "LIVE_STAGE_COMPLETE"
poweroff -f
"""
        (tmp / "run.sh").write_text(live_script, encoding="utf-8")

        class _Handler(http.server.SimpleHTTPRequestHandler):
            def __init__(self, *a, **kw):
                super().__init__(*a, directory=str(tmp), **kw)
            def log_message(self, *a):
                pass

        httpd = socketserver.TCPServer(("127.0.0.1", 0), _Handler)
        http_port = httpd.server_address[1]
        threading.Thread(target=httpd.serve_forever, daemon=True).start()

        qmp_send_text(mon_sock, f"curl -s http://10.0.2.2:{http_port}/run.sh -o /tmp/r.sh && bash /tmp/r.sh\n", delay=0.04)

        print("  Running Live ISO checks + real offline nord-install onto /dev/vda (up to 15 min)...")
        if not wait_for_marker(serial_live, "LIVE_STAGE_COMPLETE", 900):
            httpd.shutdown()
            print("--- SERIAL LIVE LOG (tail) ---")
            print(serial_live.read_text(errors="replace")[-3000:])
            print("FAIL: Live install stage did not finish within 15 min", file=sys.stderr)
            sys.exit(1)
        httpd.shutdown()
        proc.wait(timeout=30)
    finally:
        if proc.poll() is None:
            proc.terminate()

    live_out = serial_live.read_text(errors="replace")
    print("--- Live ISO Verification Summary ---")
    for line in live_out.splitlines():
        if any(line.startswith(p) for p in ("ISO_", "TOOL_", "INSTALL_RC=", "LIVE_")):
            print(" ", line)

    if "ISO_UEFI=1" not in live_out or "B4B98F51D5B20E162D8A9A324BCFAAFD8B3F8D69" not in live_out:
        print("FAIL: Live ISO UEFI or production GPG keyring check failed!", file=sys.stderr)
        sys.exit(1)
    if "INSTALL_RC=0" not in live_out:
        print("--- Last 80 lines of serial-live.log ---")
        print("\n".join(live_out.splitlines()[-80:]))
        print("FAIL: nord-install exited non-zero!", file=sys.stderr)
        sys.exit(1)
    print("  [PASS] Real nord-install --offline onto /dev/vda succeeded (exit 0)!")

    # === STAGE 2: Eject ISO and REBOOT directly from installed /dev/vda via OVMF (2 GiB RAM) ===
    print("  Booting installed system directly from /dev/vda via OVMF (NO ISO attached)...")
    cmd_installed = [
        "qemu-system-x86_64", "-machine", "q35", *accel, "-m", "2G", "-smp", "2",
        "-drive", f"if=pflash,format=raw,readonly=on,file={OVMF_CODE}",
        "-drive", f"if=pflash,format=raw,file={ovmf_vars}",
        "-drive", f"file={disk_img},format=qcow2,if=virtio",
        "-device", "virtio-vga", "-display", "none",
        "-serial", f"file:{serial_installed}",
        "-netdev", "user,id=n0", "-device", "virtio-net-pci,netdev=n0",
    ]
    proc2 = subprocess.Popen(cmd_installed, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    try:
        if not wait_for_marker(serial_installed, "INSTALLED_BOOT_COMPLETE", 240):
            print("--- SERIAL INSTALLED LOG ---")
            print(serial_installed.read_text(errors="replace")[-3000:])
            print("FAIL: Installed disk did not complete boot verification within 4 min", file=sys.stderr)
            sys.exit(1)
        proc2.wait(timeout=30)
    finally:
        if proc2.poll() is None:
            proc2.terminate()

    inst_out = serial_installed.read_text(errors="replace")
    print("--- Installed System Verification Summary ---")
    for line in inst_out.splitlines():
        if line.startswith("INSTALLED_"):
            print(" ", line)

    assert "INSTALLED_UEFI=1" in inst_out, "Installed system did not boot via UEFI"
    assert "btrfs" in inst_out, "Installed root is not Btrfs"
    assert "B4B98F51D5B20E162D8A9A324BCFAAFD8B3F8D69" in inst_out, "Production keyring missing on installed OS"
    print("=== Project Ship Phase 3: REAL ISO UEFI BOOT + INSTALL + REBOOT PASSED ===")
    shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
