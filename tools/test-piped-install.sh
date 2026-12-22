#!/usr/bin/env bash
# `curl … install.sh | sudo bash` has no checkout: install.sh fetches the files build.sh needs one by one.
# From v1.0.5 to v1.0.7 sysext/appdata-guard.sh was missing from that list and the build stopped. This runs the
# fetch block of install.sh against the files of this repo and looks for every $SCRIPT_DIR file of build.sh.
#   bash tools/test-piped-install.sh      exit 0 = passed
set -euo pipefail
cd "$(dirname "$0")/.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
# shellcheck disable=SC2034  # read by the block below
REPO_RAW="file://$PWD"
BLOCK="$(sed -n '/Fetching build artifacts/,/chmod +x/p' install.sh)"
[[ "$(grep -c 'curl -fsSL' <<<"$BLOCK")" -ge 5 ]] || { echo "FAIL fetch block of install.sh not found"; exit 2; }
eval "$BLOCK" >/dev/null
# shellcheck disable=SC2016  # the literal $SCRIPT_DIR of build.sh
NEED="$(grep -v '^ *#' build.sh | grep -oE '\$SCRIPT_DIR/[A-Za-z0-9._/-]+' | sed 's#^\$SCRIPT_DIR/##' | grep -v '^tailscale\.raw$' | sort -u)"
[[ "$(wc -l <<<"$NEED")" -ge 3 ]] || { echo "FAIL files of build.sh not found: $NEED"; exit 2; }
F=0
for f in $NEED systemd/tailscaled-watchdog.service systemd/tailscaled-watchdog.timer; do
  if cmp -s "$f" "$WORK/$f"; then echo "ok   $f is fetched"
  else echo "FAIL $f is needed by the build, install.sh does not fetch it"; F=1; fi
done
exit "$F"
