# Project Aegis — VM & Adversarial QA Validation (`AEGIS-VM-TESTS.md`)

## 1. Clear Classification of Test Layers

| Suite | Classification | Mocked Components | Result |
| :--- | :--- | :--- | :---: |
| `tests/test-redteam-sentinel.sh` (24 scenarios) | **Integration tests (sandboxed Pacman)** | `--test-sandbox` (`NORD_UPDATE_MOCK_PACMAN=ok`, `NORD_UPDATE_SANDBOX_FS=1`); **real** `nord-updated` daemon, **real** Unix-socket IPC, **real** GPG keys, **real** HTTP streaming, **real** `flock`, **real** Polkit non-root denial | **24 / 24 PASS** |
| `tests/test-redteam-qemu-vm.sh` (Project Crucible) | **Real Bootable VM test (ZERO Pacman mocks)** | **ZERO Pacman mocks**: **real** `makepkg` Version A (`0.3.0-alpha.1`) & B (`0.3.0-alpha.2`), **real** GPG + `pacman-key` signing, **real** `pacman -U`, **real** Btrfs `@`/`@home`/`@snapshots` + FAT32 ESP, **real** QEMU Linux boot of B + rollback + **real** QEMU Linux reboot of A | **PASS** (CI PR #7) |
| `tests/test-eac-qemu-ovmf.sh` (6 phases) | **Real Bootable QEMU/OVMF Secure Boot + swtpm VM** | Real OVMF firmware, real `swtpm` TPM 2.0, real `sbctl` + `sbsigntools`, real `age` AEAD key backup, real Rescue USB boot | **6 / 6 PASS** |
| `tests/test-qml-components.py` + `tests/test-ecosystem-core.sh` + `tests/test-velocity.sh` + `tests/test-foundation.sh` | **Unit & Static Integration** | Local host / Ubuntu CI | **ALL PASS** |
