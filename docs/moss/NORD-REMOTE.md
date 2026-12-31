# NØRD REMOTE — the Deck as a universal gaming terminal (Project MOSS, Phase 6)

> **Module identity:** **NØRD REMOTE** (`nord-remote`) — part of **NØRD DECK OS**.
> Status: v0.5.0-alpha.1 backend. QML/Aurora UI lands in a later Phase-6
> deliverable; this document is its contract.

NØRD Remote **unifies** the streaming clients that already exist —
[Moonlight](https://moonlight-stream.org) (NVIDIA GameStream / Sunshine
hosts), [Chiaki](https://git.sr.ht/~thestr4ng3r/chiaki) (PlayStation
Remote Play) and Sunshine-aware workflows. It **never reimplements a
streaming protocol**. Every launch delegates to the installed client
binary; NØRD Remote is the registry, profile, and gamepad-friendly
launcher layer on top.

## Scope

1. **Host registry** — named hosts (`~/.config/nord/remote.json`) with
   address, client type (`moonlight` / `chiaki`), port, quality profile
   and favorite flag. JSON on disk, atomic enough for a Deck (write via
   truncate of a single small file; no database).
2. **Client detection** — honest reporting of which clients are
   installed: native binaries on `PATH` (`moonlight`, `chiaki-cli`,
   `chiaki`, `sunshine`) and Flatpaks
   (`com.moonlight_stream.Moonlight`, `io.github.streetpea.Chiaki4deck`,
   `com.chiaki.Chiaki`). A client that is not found is reported
   `installed: false` — never hidden, never faked. Sunshine is detected
   and labelled `host-server` so the UI can distinguish "stream FROM a
   Sunshine PC" (client needed) from "this machine IS a Sunshine host".
3. **Launch integration** — `nord-remote launch <name>` builds the exact
   client command (Moonlight: `moonlight stream --resolution WxH
   --bitrate K <address>`; Chiaki: `chiaki-cli stream <address>`).
   **Dry-run by default**: the command is printed as JSON and nothing is
   executed. `--execute` is required to actually spawn the client.
4. **Latency / network info** —
   - `ping <name>`: latency measured as **TCP connect time** to the
     host's streaming port (GameStream HTTPS `47984/tcp` for Moonlight,
     `9295/tcp` for Chiaki by default). This needs **no ICMP echo and
     no raw-socket privileges**, and measures the path the stream will
     actually use (TCP handshake to the service port ≈ worst-case
     one-way setup latency; round-trip = full handshake). Documented
     limitation: it is a reachability + RTT probe, not an in-game
     frame-latency measurement.
   - `netinfo`: local link state from `/sys/class/net` (operstate,
     speed, MTU, wireless detection via the `wireless` symlink) plus
     `iw dev <if> link` (SSID/signal) when `iw` is present. Everything
     degrades gracefully: missing sysfs entries, absent `iw`, or no
     interfaces yield empty/`null` fields — never fabricated values.
5. **Quality profiles** — per-host stored profile: resolution
   (`720p` = 1280×720, `800p` = 1280×800 Deck-native, `1080p` =
   1920×1080) and bitrate in kbps, passed to Moonlight at launch.
   (Chiaki CLI in v1 receives the host only; profile pass-through for
   Chiaki is a v2 item.)
6. **Favorites** — per-host flag; `hosts list` sorts favorites first so
   a gamepad UI can put them at the top of the grid.
7. **Optional Steam shortcut helper** — `nord-remote shortcut <name>`
   writes a helper `.desktop` file
   (`~/.local/share/applications/nord-remote-<name>.desktop`) whose
   `Exec` line is `nord-remote launch <name> --execute`, and prints
   instructions for adding it as a non-Steam game in Gaming Mode.
   **It never touches `shortcuts.vdf` in v1** — see "Why not
   shortcuts.vdf" below.
8. **Gamepad-friendly UI contract (for the later QML/Aurora app)** —
   the backend is the single source of truth:
   - Every command prints **JSON on stdout**, errors as
     `{"error": "..."}` with non-zero exit. No prompts, no pager, no
     TTY-only output.
   - All state the UI needs comes from `hosts list`, `detect`,
     `ping <name>`, and `netinfo` — the UI never parses client output.
   - Honest states everywhere: `installed: false`, `ok: false`,
     `latency_ms: null` are first-class UI states ("install Moonlight",
     "host offline", "latency unknown"), not error dialogs.
   - Navigation model for the QML grid: favorites first, then
     alphabetical; one D-pad row per host; primary action = dry-run
     preview (shows the exact command), confirm = `--execute`.

## Non-goals (hard boundaries)

- **No tunnel creation.** NØRD Remote never sets up VPNs, WireGuard,
  Tailscale, ZeroTier, SSH tunnels, port forwarding or NAT traversal.
  If a host is unreachable, `ping` says so honestly; fixing the network
  is the owner's decision and happens outside this tool.
- **No remote-server enablement without consent.** The tool never
  installs, starts, enables or configures Sunshine/GameStream/Remote
  Play on any machine. Setting up the host side is an explicit act the
  owner performs on their own hardware.
- **No protocol reimplementation.** No GameStream, Remote Play, RTSP,
  ENet or video pipeline code lives here. Launch = delegate to the
  installed client binary.
- **No account access.** NØRD Remote never logs into, reads, or tests
  against personal accounts (Epic, PlayStation Network, NVIDIA, Steam
  credentials). All development tests use **fictitious hosts only**
  (`*.test`, `192.0.2.0/24` TEST-NET-1, local loopback listeners).

## Legal note — streaming your own machines

Game streaming with Moonlight/Chiaki streams **from hardware the owner
possesses, over the owner's own network, to the owner's Deck** — a
long-established, lawful personal-use scenario (same legal footing as
Steam Remote Play / PS Remote Play, which ship on the Deck itself).

**Fortnite:** streaming Fortnite from the owner's own gaming PC via
Moonlight **does not touch Easy Anti-Cheat at all on the Deck side**.
EAC runs on the host PC where the game executes; the Deck receives a
video stream and sends back controller input — there is no game code,
no EAC bootstrapper and no attestation path on the streaming client.
This is the supported workaround for the stock-firmware IOMMU block
documented in `docs/fortnite-report.md` (EAC error `206` on stock BIOS
`F7A0133`, no IVRS table) and the Secure Boot work in
`docs/fortnite-eac-preflight.md`: while native EAC play requires the
firmware/Secure Boot path described there, **Moonlight streaming from
the owner's own PC bypasses nothing** — anti-cheat still runs in full
on the host. NØRD Remote will never ship anything that evades,
disables, or spoofs anti-cheat.

## Why not `shortcuts.vdf` (v1)

`shortcuts.vdf` is a **binary KeyValues file owned by a running Steam
client**: Steam rewrites it on exit, so out-of-band edits are silently
discarded or, worse, a malformed write corrupts the user's entire
non-Steam library. Per the Phoenix safety model (ABORT. PRESERVE.
REPORT.) v1 writes a plain `.desktop` helper and prints instructions.
A future v2 may integrate via Steam's own mechanisms if and only if
Steam is not running and a verified backup exists.

## Registry format (`~/.config/nord/remote.json`)

```json
{
  "version": 1,
  "hosts": {
    "living-room-pc": {
      "address": "living-room-pc.test",
      "type": "moonlight",
      "port": 47984,
      "profile": { "resolution": "800p", "bitrate_kbps": 10000 },
      "favorite": true
    }
  }
}
```

Override for tests: `NORD_REMOTE_FAKE_HOME` replaces `$HOME`
(the registry then lives at `$NORD_REMOTE_FAKE_HOME/.config/nord/remote.json`).
`NORD_REMOTE_SYSFS` overrides the sysfs net root; `NORD_REMOTE_NO_FLATPAK=1`
skips Flatpak probing. The tool writes **exactly one state file** — the
registry — plus the explicitly requested `.desktop` helper from
`shortcut <name>`. Nothing else on the filesystem is ever mutated.
