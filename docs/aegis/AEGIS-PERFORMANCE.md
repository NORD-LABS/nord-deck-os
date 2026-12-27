# Project Aegis — Performance Benchmarks (`AEGIS-PERFORMANCE.md`)

All values below are **real, unfabricated measurements** captured on the physical Steam Deck LCD (`Jupiter`, `F7A0133`, `7.3.9-1-cachyos-deckify`).

| Metric | Measured Value | Target | Status |
| :--- | :---: | :---: | :---: |
| Boot (`systemd-analyze`, pre-mask) | `19.951 s` (`4.700 s` `NetworkManager-wait-online`) | `< 20 s` | ✅ (wait-online now masked; cold reboot not yet forced) |
| Gaming → Desktop transition | `4.48 s` (`4 482 ms`) | `< 10 s` | ✅ PASS |
| Desktop → Gaming transition | `1.73 s` (`1 727 ms`) | `< 10 s` | ✅ PASS |
| Desktop Shell RSS (`Hyprland` + `quickshell` + `Xwayland`) | `575 MiB` (`189 + 305 + 81 MiB`) | — | ✅ Measured |
| Total System RAM (Desktop w/ Decky + Unifideck + Vesktop) | `4 374 MiB` (`10 440 MiB` available) | `< 2.5 GiB` bare | ⚠️ Above 2.5 GiB while Vesktop/Decky plugins stay resident |
| Zram (`zstd`) | `7.0 GiB` (`/dev/zram0`, `52.4 MiB` used) | Active | ✅ PASS |
| Thermals (Desktop idle) | `amdgpu 52°C`, `nvme 46°C`, `steamdeck_hwmon 30°C`, `k10temp 77°C` | Safe | ✅ Measured |
| GPU Busy (Desktop idle) | `0%` | — | Note: does not prove 60 FPS pacing |
| Gaming FPS / 1% lows / Battery W / 50x Suspend-Resume | **Not yet measured** | — | ⏸️ Blocked on unplugged physical gaming/battery session |
