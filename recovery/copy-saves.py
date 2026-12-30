"""Copy archives intact from a protected microSD image to a separate evidence disk."""
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys


def mount_info(path, field):
    return subprocess.check_output(['findmnt', '-nro', field, '-M', str(path)], text=True).strip()


def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def collect(root, dest):
    manifest = root / 'Manifests/CHECKSUMS.sha256'
    expected = {}
    if manifest.is_file():
        for line in manifest.read_text().splitlines():
            match = re.fullmatch(r'([0-9a-f]{64})  (.+)', line)
            if match:
                expected.setdefault(match[2], set()).add(match[1])
    archives = list(root.rglob('*.tar.zst'))
    if not archives:
        raise SystemExit('No archives found')
    dest.mkdir(mode=0o700)
    priority = ['steam-userdata', 'save-games-backup', 'steam-compatdata',
                'emu-configs', 'localshare-emu', 'flatpak-emus', 'minecraft']
    def rank(p):
        name = p.name.removesuffix('.tar.zst')
        return priority.index(name) if name in priority else len(priority)
    failed = False
    for src in sorted(archives, key=rank):
        rel = str(src.relative_to(root))
        try:
            if not src.is_file() or src.resolve() != src:
                raise ValueError('unsafe archive path')
            target = dest / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            with src.open('rb') as a, target.open('xb') as b:
                shutil.copyfileobj(a, b, 1024 * 1024)
                b.flush()
                os.fsync(b.fileno())
            sha = digest(target)
            matches = sha == digest(src)
            known = expected.get(rel) == {sha}
            intact = subprocess.run(['zstd', '-tq', '--', str(target)]).returncode == 0
            print(rel, sha, 'copy', matches, 'manifest', known, 'zstd', intact, flush=True)
            failed |= not (matches and known and intact)
        except (OSError, ValueError) as err:
            print(rel, err, flush=True)
            failed = True
    missing = set(expected) - {str(p.relative_to(root)) for p in archives}
    for rel in sorted(missing):
        print('MISSING', rel)
    return int(failed or bool(missing))


if __name__ == '__main__':
    _, source, destination = sys.argv
    src, dst = Path(source).resolve(strict=True), Path(destination).resolve(strict=True)
    if 'ro' not in mount_info(src, 'OPTIONS').split(',') or mount_info(src, 'FSTYPE') != 'exfat':
        sys.exit('Expected read-only exFAT image')
    if dst == Path('/') or 'rw' not in mount_info(dst, 'OPTIONS').split(',') or src.stat().st_dev == dst.stat().st_dev:
        sys.exit('Expected a distinct writable destination mount')
    sys.exit(collect(src / 'NORD-DECK-BACKUP', dst / 'P0-archives'))
