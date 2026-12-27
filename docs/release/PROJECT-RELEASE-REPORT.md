# NØRD DECK OS — PROJECT RELEASE REPORT (`v0.3.0-alpha.1`)

**Date:** 2026-12-27  
**Repository:** `https://github.com/NORD-LABS/nord-deck-os`  
**Public Release URL:** `https://github.com/NORD-LABS/nord-deck-os/releases/tag/v0.3.0-alpha.1`  
**Public Mirror URL:** `https://deck.iso-nord.ca/`  
**Direct ISO URL:** `https://deck.iso-nord.ca/nord-deck-os-0.3.0-alpha.1-x86_64.iso`  
**ISO Build Provenance Commit:** `494f63bd47ab0dc6572c0629f609e6e098746ab9`  
**ISO SHA-256:** `db3fac5c2bff26d4082f92d48e1d0a9b67092c822bc0e532a0613087a59d9732`

---

## 1. Final Quality Gate Matrix

| Gate | Status | Evidence |
|---|---|---|
| **GITHUB CI** | **VERIFIED** | PRs #1–#14 all 4/4 CI green (`d0c9452`), including Crucible UEFI OVMF → `systemd-boot` → GPT ESP (Run `52130036047`) & 25/25 Red Team. |
| **ISO PROVENANCE** | **VERIFIED** | Built from commit `494f63bd47ab` (`SOURCE_DATE_EPOCH=1798392842`), `5,382,860,800` bytes (`5.01 GiB`), `982` installed packages, `987` offline packages, validated in real UEFI KVM (`tests/test-iso-uefi-vm.py`). |
| **ISO SIGNATURE** | **VERIFIED** | Detached GPG signatures (`nord-deck-os-0.3.0-alpha.1-x86_64.iso.asc`, `ISO-SHA256SUMS.asc`) signed by subkey `FE2A 9012 138C 1C87 3812 FA15 CB55 A2EB 85F7 48AF` (Master `B4B9 8F51 D5B2 0E16 2D8A 9A32 4BCF AAFD 8B3F 8D69`) and verified using public-only `nord.gpg`. |
| **MIRROR UPLOAD** | **VERIFIED** | Resumable LAN `rsync` to `192.168.2.214:/mnt/ssd-2tb/nord-deck-os-releases/.nord-deck-os-0.3.0-alpha.1-x86_64.iso.staging` (43.6 MB/s, 2m22s), server-side SHA-256 matched `db3fac5c…`, atomic rename promoted, Aurora Pistachio page deployed (`nord-deck-iso-http.service` active). |
| **PUBLIC DOWNLOAD** | **VERIFIED** | `https://deck.iso-nord.ca/nord-deck-os-0.3.0-alpha.1-x86_64.iso` via Cloudflare Tunnel `nord-web-failover` → `HTTP/2 200`, `Content-Length: 5382860800`, 0 redirects. |
| **HTTP RANGE** | **VERIFIED** | `Range: bytes=0-65535` → `HTTP 206 Partial Content`, `65536` bytes exact. |
| **END-TO-END SHA256** | **VERIFIED** | Full 5.01 GiB public HTTPS stream through Cloudflare piped directly into `sha256sum` (2m54s, 0 disk write): `db3fac5c2bff26d4082f92d48e1d0a9b67092c822bc0e532a0613087a59d9732` (bit-for-bit identical). |
| **GITHUB PRE-RELEASE** | **VERIFIED** | Published as **Pre-Release** (`isDraft: false`, `isPrerelease: true`, tag `v0.3.0-alpha.1`, `25` signed assets) at `https://github.com/NORD-LABS/nord-deck-os/releases/tag/v0.3.0-alpha.1`. Stable channel untouched. |
| **EXISTING MIRROR ROLLBACK** | **VERIFIED** | Legacy `nord-deck-os-2026.12.26-x86_64.iso` (`HTTP 200`), legacy `SHA256SUMS`, and `/usr/local/bin/nord-deck-iso-server.py.bak` preserved intact on `192.168.2.214`. |
| **STEAM DECK UNTOUCHED** | **VERIFIED** | Zero SSH connections, zero reboots, zero changes to the Steam Deck during Project Release. |
| **TOTK UNTOUCHED** | **VERIFIED** | Zero access or modification to any TOTK file or configuration. |

---

## 2. Mirror Architecture & Rollback Procedure

- **Public Domain:** `https://deck.iso-nord.ca`
- **Cloudflare Tunnel:** `nord-web-failover` (`bef4931a-f735-40cf-94ee-3ec1748f61ac`) → `http://192.168.2.214:8095`
- **Origin Service:** `nord-deck-iso-http.service` (`/usr/local/bin/nord-deck-iso-server.py`, running as `nobody` with `ProtectSystem=strict` and `ReadOnlyPaths=/mnt/ssd-2tb/nord-deck-os-releases`)
- **Webroot:** `/mnt/ssd-2tb/nord-deck-os-releases` (`1.2 TB` free)
- **Automated Publisher:** [scripts/publish-iso-mirror.sh](../../scripts/publish-iso-mirror.sh)
- **Instant Mirror Rollback:**
  ```bash
  ssh root@192.168.2.214 'cp -f /usr/local/bin/nord-deck-iso-server.py.bak /usr/local/bin/nord-deck-iso-server.py && systemctl restart nord-deck-iso-http.service'
  ```

---

## 3. Known Limitations

1. **Steam Deck OLED (Galileo):** Untested on physical OLED hardware.
2. **Unplugged Battery & 50-Cycle Suspend/Resume Campaign:** Pending interactive owner coordination.
3. **Stable Channel:** Intentionally held empty until Beta feedback and OLED validation are complete.
