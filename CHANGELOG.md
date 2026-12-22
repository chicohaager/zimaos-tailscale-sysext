# Changelog

## Unreleased

- **`curl … install.sh | sudo bash` builds again:** since v1.0.5 the build needs `sysext/appdata-guard.sh`, but
  `install.sh` without a checkout did not fetch it and stopped at the build, before anything was installed. The
  release images and `sudo ./install.sh` from a checkout were not affected. `tools/test-piped-install.sh` compares
  the fetched files with those `build.sh` uses.

## v1.0.7 — 2026-12-22

- **`/DATA` of another user no longer stops tailscaled:** on a ZimaOS 1.8 box `/DATA` belonged to
  the login user (uid 999, also its home) instead of root; that user could rename
  `/DATA/AppData`, so the folder check refused `/DATA/AppData/tailscale` and tailscaled did not
  start (seen with Cron). The check (lintux-modkit `appdata-guard.sh`) now gives `/DATA` back to
  root and says so with the way back (`chown <uid>:<gid> /DATA`); its mode stays.
- **A symlinked `/DATA/AppData` is followed instead of refused** (forum thread 9566: tailscaled
  stayed in `activating (auto-restart)` with `appdata-guard: /DATA/AppData ist kein echter Ordner`).
  The check (lintux-modkit `v0.1.6`) follows a symlink of root on the way one step to a real folder and
  checks that folder and everything above it up to `/`; a chain of symlinks, `.`/`..` in the target and a
  symlink of another user stay refused (its owner could point it elsewhere after the check). Before, the folder
  behind a symlinked ancestor was not checked at all. A missing folder now says `fehlt`, a file
  `ist kein Ordner`. Do not strip the `! -L` test by hand: the folder the link points to then goes unchecked.
- **`/run/tailscale` stays the same directory when tailscaled restarts** (`RuntimeDirectoryPreserve=yes`): systemd
  removed and recreated it, so a container with a bind mount of `/run/tailscale` kept the deleted directory. Seen on
  ZimaOS 1.8.1 with Caddy (`get_certificate tailscale`): TLS on the tailnet name failed with `internal error` until the
  container was restarted. `tools/test-runtime-dir.sh` checks it with a throwaway unit.
- Built with Tailscale 1.106.6 (v1.0.6: 1.104.2).
- `tools/test-appdata-guard.sh` compares the copy with `$LINTUX_MODKIT` (default `../lintux-modkit`), as `build.sh`.

## v1.0.6 — 2026-10-26

- **Reproducible image:** `build.sh` sets directories and programs to 755 and everything else to 644,
  and sets every mtime to the last commit (`SOURCE_DATE_EPOCH`). Before, directories and
  `extension-release` followed the umask (775/664 under umask 002, 700/600 under umask 077), and every
  build carried its own time, so one commit gave a new image per build.
  `tools/check-reproducible.sh` builds three times (umask 022, 002 and 077) and fails when the bytes
  differ. Built on ZimaOS 1.8.0 too: two builds, same bytes (mksquashfs 4.6.1).

## v1.0.5 — 2026-10-26

- **Folder check before tailscaled starts:** `/DATA/AppData` is writable by everyone on ZimaOS 1.8
  (mode 0777 without the sticky bit; the share of `/DATA` is writable over SMB), and tailscaled keeps
  the node's identity in `/DATA/AppData/tailscale` as root — another user could have replaced the
  folder with one of their own. The unit now runs lintux-modkit's `appdata-guard.sh` first: it sets the
  sticky bit on `/DATA/AppData` (then only a folder's owner can rename it), creates the folder 0700 when
  missing and refuses one that is a symlink, not root's, or writable by others.

## v1.0.4 — 2026-10-17

Prebuilt release images and a version the host can report.

- **Release assets:** `tailscale-amd64.raw` and `tailscale-arm64.raw` with `.sha256`
  (`sha256sum -c` format), built by `tools/release-assets.sh` — one Tailscale version for
  both (1.104.1 in this release).
- **`install.sh`:** `TAILSCALE_RAW=<image>` installs a prebuilt image instead of building;
  `mksquashfs`, `curl` and `tar` are then not required. `ARCH` follows `uname -m` (was
  fixed to `amd64`, so an arm64 box warned about a mismatch and built the wrong image).
- **`install.sh`:** no prompt when the running `tailscaled` is the MainPID of our own
  `tailscaled.service` — that is an update. Any other `tailscaled` still asks.
- **`build.sh`:** writes `SYSEXT_VERSION_ID` (from `./VERSION`, os-release(5)) and
  `TAILSCALE_VERSION` into `extension-release.tailscale`; `OUT=` picks the output path.
- Verified on ZimaOS v1.8.0 (amd64): update over a running build from 2026-10-02 (no version marker) with
  `TAILSCALE_RAW`, no prompt, login state kept (`BackendState` `Running`), extension-release
  shows `SYSEXT_VERSION_ID=1.0.4`, watchdog timer enabled.

## v1.0.3 — 2026-08-01

Fix: on some hosts `tailscaled` crashed five times at boot and stayed `failed`.

Reported by a user who saw the opposite of the v1.0.1 symptom: not a daemon that was never
scheduled, but one that *was* scheduled, crashed rapidly, hit systemd's start rate limit
(`Start request repeated too quickly`) and stayed `failed (Result: exit-code)` — while a
manual `sudo systemctl start tailscaled` minutes later worked every time.

- **Root cause — a second boot race, this one over `/DATA`.** The state directory is
  `/DATA/AppData/tailscale`, and on ZimaOS `/DATA` is a bind mount of `/var/lib/casaos_data`
  provided by `DATA.mount`, which is pulled in by `casaos-bind.target` — *not* by
  `local-fs.target`. `casaos-bind.target` is `Before=multi-user.target`, which orders it
  before the **target** but not before the target's other `Wants=`, so `tailscaled.service`
  and `DATA.mount` ran concurrently. The root filesystem is read-only squashfs, so when
  `tailscaled` won the race `ExecStartPre=/bin/mkdir -p /DATA/AppData/tailscale` could not
  fall back to the root — it failed with `Read-only file system` and the unit died before
  the daemon was exec'd. Measured on ZimaOS v1.7.0: `/` is `/dev/nvme0n1p5 squashfs ro`
  (positive control: `mkdir -p /zz-ro-probe` → `Read-only file system`), and
  `systemctl show tailscaled.service -p RequiresMountsFor` returned only `/run/tailscale`
  — the unit declared no dependency on `/DATA` at all.
- **Why it latched instead of recovering.** `Restart=on-failure` with the default
  `RestartSec=100ms` against the default start limit of 5 starts per 10 s (measured on the
  host: `DefaultStartLimitIntervalUSec=10s`, `DefaultStartLimitBurst=5`) means five instant
  failures exhaust the whole allowance in ~0.5 s. systemd then refuses to try again for the
  rest of the boot — which is exactly why a manual start later succeeds: by then `/DATA` is
  mounted *and* the rate-limit interval has passed (`systemd.unit(5)`, `StartLimitIntervalSec=`).
- **`tailscaled.service`:** added `RequiresMountsFor=/DATA/AppData`, which adds `Requires=`
  and `After=` for the mount unit covering that path. Verified on the host that this
  resolves as intended — `systemd-journal-flush.service` declares
  `RequiresMountsFor=/var/log/journal` and shows `var-log.mount` in its resolved `After=`.
- **`tailscaled.service`:** added `StartLimitIntervalSec=0` and `RestartSec=5`, so a
  transient early-boot failure can never latch permanently again; the unit retries every
  5 s until the cause clears, and logs loudly while it does.
- **`tailscaled-watchdog.service`:** now runs `systemctl reset-failed tailscaled.service`
  before `systemctl start`. Without it the watchdog was powerless against precisely this
  bug — a `start` against a unit with a spent rate counter is refused, so the watchdog
  reported success while doing nothing. No-op on a healthy unit.
- **`install.sh`:** `reset-failed` before the `systemctl restart`, so installing *onto* an
  already-affected host cannot abort under `set -e` with `Start request repeated too quickly`.
- README: new troubleshooting row for the exact symptom (including how to confirm it from
  the journal and how to recover the current boot without rebooting), and a
  "second failure mode" section under Boot-order workaround.

Not verified: this was diagnosed from the shipped units plus measurements on a ZimaOS v1.7.0
host, **not** reproduced on the reporter's machine — their journal is the only thing that can
confirm `mkdir`/`Read-only file system` was their specific trigger. The two defects fixed here
(no mount ordering, and a start limit that latches with no way back) are real and measurable
regardless of which of them fired first on that host.

## v1.0.2 — 2026-07-30

IPv6 inside the tailnet now works — the ZimaOS kernel caught up.

- **Kernel 6.18.9** (ZimaOS v1.6.2-beta2 and later, including stable **v1.7.0**) enables `CONFIG_IPV6_MULTIPLE_TABLES=y`, `CONFIG_IPV6_SUBTREES=y` and `CONFIG_NETFILTER_XT_TARGET_MARK=m` — the flags that were missing on v1.6.1 / kernel 6.12.25. `tailscaled` no longer logs `router: disabling tunneled IPv6 …`; it reports `netfilter running in iptables mode v6 = true, v6filter = true, v6nat = true` and the node gets its `fd7a:115c:a1e0::…` address. Verified with real traffic (`curl -6` → HTTP 200 from two tailnet peers, SSH banner over a raw IPv6 TCP connection) on a ZimaCube with Tailscale 1.98.10.
- **IPv6 masquerading verified functionally** (2026-07-30, as root on the same host): adding `ip6tables -t nat -A POSTROUTING … -j MASQUERADE` succeeds on all three front-ends (`ip6tables` — nft-backed by default here —, `ip6tables-legacy`, `ip6tables-nft`), confirmed with `-C` and removed afterwards, while a bogus target is rejected (rc=2) — so the success is a real verdict. `tailscaled` itself already carries `-A ts-postrouting -m mark --mark 0x40000/0xff0000 -j MASQUERADE` in the live ip6tables `nat` table. `lsmod` is empty of `xt_MASQUERADE` because the target is built in (`=y`), not a module.
- `install.sh`: the IPv6 capability audit no longer raises a false alarm for `CONFIG_IP6_NF_TARGET_MASQUERADE`. Since Linux 5.2 that symbol is a pure backwards-compat alias that selects `CONFIG_NETFILTER_XT_TARGET_MASQUERADE` (`net/ipv6/netfilter/Kconfig`); the audit now accepts either name. It also prints a positive line when the kernel is complete, and points at a ZimaOS upgrade instead of asking users to file the (now resolved) kernel feature request.
- README / HOWTO: the "Known IPv6 limitation" warning became a "works as of v1.7.0" section with the per-version config audit, plus two troubleshooting rows — one for the old `disabling tunneled IPv6` log line, one for `tailscale netcheck` reporting `IPv6: no, but OS has support`, which is about the ISP/LAN having no global IPv6 and *not* about the kernel.
- `mod-store/ICEWHALE_KERNEL_REQUEST.md` marked resolved (kept for the record).

Installer fixes found while running the documented install end-to-end on a v1.7.0 host:

- **The conflict prompt broke the piped install.** `read -r -p … ans` read from stdin, but in `curl … | sudo bash` stdin *is* the script — the line after the `read` got swallowed as the answer and never ran (that line was the abort check itself). Now it prompts on stdin when that is a terminal, else on `/dev/tty`, and if there is no terminal at all it says so and continues.
- **A successful install exited 141.** `tailscale status | head -5` under `set -o pipefail`: head exits after five lines, `tailscale status` dies of SIGPIPE, and the installer aborted right before its final message — only on the "already connected" path, i.e. exactly when re-installing to update. Same race fixed in three more places where it could only ever fail silently: the docker-conflict check (would have left a conflicting container running), the `NeedsLogin` check (would have claimed "up and connected"), the `CONFIG_SQUASHFS_ZLIB` check (would have warned about a flag that is present), and `build.sh`'s version resolver (`| head -1` mid-pipeline could abort the build with no message).
- **A re-install did not activate the new binary.** `systemctl enable --now tailscaled` does nothing to an already-running unit, so the old daemon process kept running and a Tailscale upgrade would only have taken effect at the next reboot. Now `systemctl restart` (starts it when inactive, swaps it when running, ~2 s tailnet interruption).
- **Boot persistence re-verified on v1.7.0** with an actual reboot: sysext merged at 08:19:24, the watchdog fired at 08:19:32 and started `tailscaled` (active 08:19:34) — systemd never scheduled the in-sysext unit itself, so the watchdog is still required. Tailnet IPv6 carried real traffic again immediately after, and all 27 containers on the host came back.
- Note: ZimaOS v1.7.0 also ships `CONFIG_SQUASHFS_ZSTD=y`, but `build.sh` stays on gzip so one `.raw` keeps working on v1.6.x too.

## v1.0.1 — 2026-05-20

Fix: `tailscaled` did not start after a reboot.

- **Root cause:** ZimaOS resolves `multi-user.target`'s `WantedBy=` symlinks before `systemd-sysext.service` finishes merging the overlay, so `tailscaled.service` — which lives inside `tailscale.raw` — is invisible at that moment and is never scheduled. The daemon stayed `inactive (dead)` after every boot, with no log line and no error.
- **Fix:** added `tailscaled-watchdog.service` + `tailscaled-watchdog.timer`, installed into `/etc/systemd/system/` (persistent root, present from early boot). The timer fires ~15 s into boot and starts `tailscaled` once the overlay is merged. Modeled on the `cron.raw` workaround (`chicohaager/cron`).
- `install.sh` now deploys and enables the watchdog; `uninstall.sh` removes it.
- README: corrected the "starts automatically after reboot" claim, added a "Boot-order workaround" section and a troubleshooting row.

Also in this release:

- `install.sh`: fixed a dead conflict check — `pgrep -f '…\|…'` never matched a running daemon (`\|` is a literal pipe in `pgrep`'s ERE, not alternation); now `pgrep -x tailscaled`.
- `build.sh`: resolve the Tailscale version from the `pkgs.tailscale.com/stable` manifest (the actual download source) instead of the GitHub releases API — removes channel skew, the 60 req/h API rate limit, and a `grep '\s'` GNU-ism busybox grep may not support.
- `tailscaled.service`: added `ExecStartPre=-/usr/sbin/tailscaled --cleanup` to clear stale interface/firewall state left by an unclean shutdown (matches the upstream unit).

## v1.0.0 — 2026-05-08

Initial release.

- Builds `tailscale.raw` from upstream Tailscale static tarball (no cross-compile required)
- Install layout matches Buildroot `package/tailscale/tailscale.mk` 1:1 (binary in `/usr/bin/tailscaled`, symlink in `/usr/sbin`, unit in `/usr/lib/systemd/system/`)
- Adapted systemd unit: state at `/DATA/AppData/tailscale/` (ZimaOS `/var/` is tmpfs), `EnvironmentFile` made optional
- gzip squashfs (ZimaOS kernel has no `SQUASHFS_ZSTD`)
- Verified on ZimaOS v1.6.1 / kernel 6.12.25 / ZimaCube
- Includes `install.sh`, `uninstall.sh`, Mod-Store submission template
