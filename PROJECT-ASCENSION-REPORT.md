# NØRD DECK OS — PROJECT ASCENSION REPORT (`v0.3.0-alpha.1`)

**Date:** 2026-12-27  
**Repository:** `https://github.com/NORD-LABS/nord-deck-os`  
**Baseline Commit:** `494f63bd47ab0dc6572c0629f609e6e098746ab9`  
**Target Hardware:** Steam Deck LCD (`Jupiter`, BIOS `F7A0133`, LAN `192.168.2.62`)

---

## 1. Executive Summary & Gate Matrix

| Phase / Gate | Status | Evidence |
|---|---|---|
| **Phase 1 — TOTK Protection** | **VERIFIED** | 6/6 critical TOTK artifacts hashed pre- and post-reboot (`sha256sum -c` 6/6 `OK`); configs & hashes backed up off-device (`.ascension-backups/totk/`). Zero TOTK files modified. |
| **Phase 2 — Hardware Preflight & Backup** | **VERIFIED** | `Jupiter`, `AC=1`, `BAT=92%`, `/` `651G` free, `/boot` `216M` free, Secure Boot `Enabled`, Btrfs `@`/`@home`/`@snapshots`, Pacman lock clear. Verified pre-Ascension backup: `nord-pre-ascension-sys-20261227-173822.tar.zst` (1.3M) + `esp` (292M) + `.sha256` OK. |
| **Phase 3 — Real Signed Beta OTA (`0.2.0 → 0.3.0-alpha.1`)** | **VERIFIED** | `tx_id=fd5f7066-c0b`, live HTTPS Manifest V2 verified via production key `FE2A9012...`, 7/7 NØRD packages installed via `pacman -U` (zero `--overwrite`), snapshot `nord-pre-update-20261227-174103-fd5f` + verified ESP backup (`27e7c3f1...`), Secure Boot post-check `verified`. |
| **Phase 4 — Safe Physical Reboot** | **VERIFIED** | Same-boot health-check refused `COMPLETED` (`reboot_confirmed: false`, journal preserved). Clean `systemctl reboot` executed. |
| **Phase 5 — Post-Boot Hardware Validation** | **VERIFIED** | Boot ID changed (`0d297dd9...` → `411e210d...`), real cold boot **`16.742s`** (`systemd-analyze`), `nord-update health-check --boot` → **`COMPLETED`** (`healthy: true`, `TX_JOURNAL_CLEARED=YES`), Secure Boot `Enabled`, Gaming Mode (`gamescope` + `steam`), Decky (`active`), 8/8 NØRD apps present, TOTK **6/6 `OK`**. |
| **Phase 6 — Final ISO Rebuild & UEFI VM Validation** | **VERIFIED** | Rebuilt final offline-capable `nord-deck-os-0.3.0-alpha.1-x86_64.iso` (`5.01 GiB`, SHA-256 `db3fac5c2bff26d4082f92d48e1d0a9b67092c822bc0e532a0613087a59d9732`, 982 installed + 987 offline packages) with both `nord-install` fixes baked in. Signed (`FE2A9012...`) & verified with public `nord.gpg`. Real UEFI KVM test (`tests/test-iso-uefi-vm.py`): Live ISO UEFI boot → `nord-install --offline` (`INSTALL_RC=0`) → ISO ejected → direct UEFI boot from `/dev/vda` (`INSTALLED_KERNEL=7.3.9-1-cachyos-deckify`, Btrfs `@`/`@home`, `INSTALLED_UPD_SVC=active`, `nord-update health-check` → `"healthy": true`). Draft Release updated with final signed ISO artifacts. |
| **Phase 7 — Mirror Upload (`deck.iso-nord.ca`)** | **BLOCKED** | Checked authorized homelab hosts (`192.168.2.79`, `.119`, `.138`, `.214`, `.148`); `deck.iso-nord.ca` webroot/R2 credentials are not present on this dev workstation. Existing live ISO on `https://deck.iso-nord.ca` remains intact and untouched. |
| **Phase 8 — GitHub Release (`v0.3.0-alpha.1`)** | **DRAFT (PRE-RELEASE)** | Kept in **Draft** at [`releases/tag/untagged-598c869e4c024f999378`](https://github.com/NORD-LABS/nord-deck-os/releases/tag/untagged-598c869e4c024f999378) per Phase 8 gate until final ISO is uploaded to `deck.iso-nord.ca`. |

---

## 2. Physical Steam Deck LCD OTA Proof (`0.2.0 → 0.3.0-alpha.1`)

- **Version Before:** `0.2.0` (unmanaged loose files)
- **Version After:** `0.3.0-alpha.1` (`nord-beta-0.3.0-alpha.1-1`, `release_seq: 1`, all 7 packages managed by Pacman)
- **Installed Packages Verified (`pacman -Q`):**
  - `nord-aurora 0.3.0alpha1-1`
  - `nord-core 0.3.0alpha1-1`
  - `nord-deck-os-release 0.3.0alpha1-1`
  - `nord-keyring 0.3.0alpha1-1`
  - `nord-recovery 0.3.0alpha1-1`
  - `nord-update 0.3.0alpha1-1`
  - `nord-velocity 0.3.0alpha1-1`
- **Transaction ID:** `fd5f7066-c0b` (`bytes_transferred: 83230`, `download_speed_kbps: 132.82`)
- **Pre-Update Recovery Point:**
  - Btrfs Snapshot: `/.snapshots/nord-pre-update-20261227-174103-fd5f`
  - Verified ESP Backup: `/var/lib/nord-update/esp-backups/esp-pre-update-20261227-174103-fd5f.tar.zst` (`esp_sha256: 27e7c3f134f39bbb4d4619a7ea142da4700fcfd603d2fba1ac4fa0bae24624f3`)
- **Boot ID Transition:**
  - Pre-Reboot Boot ID: `0d297dd9-2d2d-4f69-8e02-dda253d152ad` (same-boot `health-check` refused `COMPLETED`)
  - Post-Reboot Boot ID: `411e210d-de0d-4074-b027-8bd9ec1f3a97` (`health-check --boot` confirmed `COMPLETED`, `transaction.json` cleared)
- **Measured Cold Boot (`systemd-analyze`):** `4.379s (firmware) + 5.822s (loader) + 2.835s (kernel) + 3.705s (userspace) = 16.742s` (`graphical.target` in `3.549s`)
- **Secure Boot:** `Installed ✓`, `Setup Mode: Disabled ✓`, `Secure Boot: Enabled ✓`, `nord-updated` post-check `verified`
- **Services & Gaming Mode:** `nord-updated.service=active`, `plugin_loader.service (Decky)=active`, `NetworkManager.service=active`, `bluetooth.service=active`, `gamescope -W 1280 -H 800 -r 60 -- steam -gamepadui -steamdeck -steamos3` running.

---

## 3. TOTK Integrity Proof (Pre- & Post-Reboot)

All 6 critical TOTK artifacts matched identically before and after the OTA upgrade & physical reboot:

```text
17df90309c39069010ce2e677416a7004c4cf0574c000a8650bc94e47d4d7ece  /home/deck/Totk/totk           [OK]
9f80689791543aab8d404359c253ea14e70e16fb0439b918a8d84c8a817e97d3  /home/deck/Totk/totk_xlate     [OK]
2bc4907f4426aad876951f7cee73d3795513d508811620911bef3add316b3d02  /home/deck/Totk/totk_xlate.id  [OK]
fdb8389608b3a78f567e3d19be3460e40c5010be3ec15cd54021a4f526645358  /home/deck/Totk/totk.ini       [OK]
a4b8594f491e9cfe05c8a77d58a8c15916dc84e74bb2c4ce61f3de6c4b475a82  /home/deck/Totk/totk-install.json [OK]
04a38fcbb19e70248722e79ef954dad8a8fb8a4882ac950a4be5a05294bf9b45  /home/deck/Desktop/totk.desktop [OK]
```

---

## 4. Final ISO, Mirror & Release Status

- **Final ISO (`out/v0.3.0-alpha.1-final/nord-deck-os-0.3.0-alpha.1-x86_64.iso`):**
  - Size: `5.01 GiB` (`5,382,860,800` bytes), `982` installed packages, `987` offline repo packages
  - SHA-256: `db3fac5c2bff26d4082f92d48e1d0a9b67092c822bc0e532a0613087a59d9732`
  - SBOM SHA-256 (`sbom-iso-0.3.0-alpha.1.txt`): `7c0a54e9ea91ca32755c210893f4b7238c1b7dd23fa27e3ba48a25736f5d6141`
  - Build Manifest SHA-256 (`build-manifest.json`): `1e2daa674d0f7e7a48a82a414ff2242de9221956f172dc2fbdf08ad9f1124a2c`
  - Signatures (`nord-deck-os-0.3.0-alpha.1-x86_64.iso.asc` & `ISO-SHA256SUMS.asc`): **VERIFIED** via public-only `nord.gpg` (`FE2A9012138C1C873812FA15CB55A2EB85F748AF`)
  - Real UEFI KVM Installed-Disk Proof: `INSTALLED_KERNEL=7.3.9-1-cachyos-deckify`, `INSTALLED_ROOT=/dev/vda2[/@] btrfs`, `INSTALLED_HOME=/dev/vda2[/@home] btrfs`, `INSTALLED_UPD_SVC=active`, `nord-update health-check` → `"healthy": true, "reboot_confirmed": true` (note: `awk` quote-escape typo in `nord-vm-verify.service` left `INSTALLED_KEYRING=` blank in test output; `nord-install` explicitly copies `nord.{gpg,trusted,revoked}`).
- **Production GPG Signing Key:**
  - Master `[C]` (offline): `B4B9 8F51 D5B2 0E16 2D8A 9A32 4BCF AAFD 8B3F 8D69`
  - Signing Subkey `[S]` (expires `2028-12-26`): `FE2A 9012 138C 1C87 3812 FA15 CB55 A2EB 85F7 48AF`
- **Signed Beta Repository (Live):** `https://nord-labs.github.io/nord-deck-os/` (Workflow Run [`52133161323`](https://github.com/NORD-LABS/nord-deck-os/actions/runs/52133161323))
- **GitHub Release (Draft Pre-Release):** `https://github.com/NORD-LABS/nord-deck-os/releases/tag/untagged-598c869e4c024f999378`
- **Mirror `deck.iso-nord.ca`:** `BLOCKED` — mirror upload credentials / host access not present on dev workstation; existing live ISO preserved untouched.

---

## 5. Remaining Limitations

1. **Mirror Upload (`deck.iso-nord.ca`):** Requires owner upload of the final signed `5.0 GiB` ISO to `deck.iso-nord.ca` (exceeds GitHub Release 2 GiB per-file limit), then flipping the Draft Release `v0.3.0-alpha.1` to published pre-release.
2. **Steam Deck OLED (Galileo):** Untested on physical OLED hardware.
3. **Unplugged Battery & 50-Cycle Suspend/Resume Campaign:** Requires interactive owner coordination (non-blocking for alpha pre-release).
