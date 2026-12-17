#!/usr/bin/env bash
#
# Waits until the live site serves the version.txt and the SHA256SUMS lines of
# the build in DIR, i.e. until bare-metal nodes can see the update. The site
# deploys from its repo after update-site.sh pushes, which takes a few minutes.
#
# Usage: scripts/fnet/wait-live.sh DIR [TIMEOUT_SECONDS]   (default 900)

set -euo pipefail

cd "$(dirname "$(realpath "$0")")/../.."
source scripts/fnet/common.sh

{ [ $# -ge 1 ] && [ $# -le 2 ]; } || fnet_die "usage: $0 DIR [TIMEOUT_SECONDS]"
DIR="$1"
TIMEOUT="${2:-900}"
fnet_load_version "$DIR"

live_matches() {
    local sums version
    sums=$(curl -fsSL -H 'Cache-Control: no-cache' "$FNET_SITE_URL/static/SHA256SUMS?t=$(date +%s)") || return 1
    version=$(curl -fsSL -H 'Cache-Control: no-cache' "$FNET_SITE_URL/static/version.txt?t=$(date +%s)") || return 1
    [ "$version" = "$(cat "$DIR/version.txt")" ] || return 1
    while read -r line; do
        grep -qxF "$line" <<<"$sums" || return 1
    done <"$DIR/SHA256SUMS"
}

deadline=$((SECONDS + TIMEOUT))
until live_matches; do
    [ $SECONDS -lt $deadline ] || fnet_die "$FNET_SITE_URL/static does not list $FNET_VERSION ($FNET_COMMIT) after ${TIMEOUT}s; check the site's deploy"
    sleep 20
done
fnet_log "$FNET_SITE_URL/static lists $FNET_VERSION ($FNET_COMMIT)"
