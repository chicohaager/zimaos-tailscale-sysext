#!/bin/sh
# /run/tailscale has to stay the same directory over a stop and start of tailscaled: a container that
# binds it (Caddy: get_certificate tailscale) otherwise keeps the deleted directory and loses the socket.
# Runs a throwaway unit of the user manager with the RuntimeDirectoryPreserve= of our unit file.
#   sh tools/test-runtime-dir.sh      exit 0 = passed
set -u
cd "$(dirname "$0")/.." || exit 2
P=$(sed -n 's/^RuntimeDirectoryPreserve=//p' systemd/tailscaled.service)
N="ts-rt-test-$$"
D="${XDG_RUNTIME_DIR:?no user manager}/$N"
start() { systemd-run --user -q --unit="$N" -p RuntimeDirectory="$N" -p RuntimeDirectoryPreserve="${P:-no}" -p Type=exec sleep 60; }
trap 'systemctl --user stop "$N" 2>/dev/null; rm -f "$D/mark"; [ ! -d "$D" ] || rmdir "$D"' EXIT
start || exit 2
[ -d "$D" ] || { echo "FAIL the test unit has no runtime directory"; exit 2; }
: > "$D/mark"
systemctl --user stop "$N"
start || exit 2
if [ -e "$D/mark" ]; then echo "ok   the runtime directory survives stop and start (RuntimeDirectoryPreserve=$P)"
else echo "FAIL the runtime directory is a new one after stop and start (RuntimeDirectoryPreserve=${P:-not set})"; exit 1; fi
