#!/usr/bin/env bash
#
# Writes the version.txt and SHA256SUMS of the build in DIR into a checkout of
# the fnet.algorand.tech site repo (public/static/). SHA256SUMS lines for files
# this build doesn't produce (algorand-indexer, conduit) are kept.
#
# Usage: scripts/fnet/update-site.sh DIR SITE_DIR [--push]
#
# Without --push the files are only written, to review and commit by hand.
# With --push they are committed and pushed to the checkout's upstream, which
# deploys the site. Run publish-binaries.sh first (see there for why).

set -euo pipefail

cd "$(dirname "$(realpath "$0")")/../.."
source scripts/fnet/common.sh

[ $# -eq 2 ] || [ $# -eq 3 ] || fnet_die "usage: $0 DIR SITE_DIR [--push]"
DIR="$1"
SITE_DIR="$2"
PUSH=0
case "${3:-}" in
    "") ;;
    --push) PUSH=1 ;;
    *) fnet_die "unknown argument: $3" ;;
esac

fnet_require_publishable "$DIR"

STATIC="$SITE_DIR/public/static"
[ -d "$STATIC" ] || fnet_die "$STATIC not found; is $SITE_DIR the site repo?"

ours=$(IFS='|'; echo "${FNET_BINARIES[*]}")
sums=$(mktemp)
trap 'rm -f "$sums"' EXIT
{
    if [ -f "$STATIC/SHA256SUMS" ]; then
        grep -vE "^[0-9a-f]+ [ *]($ours)\$" "$STATIC/SHA256SUMS" || true
    fi
    cat "$DIR/SHA256SUMS"
} | LC_ALL=C sort -k2,2 >"$sums"

cp "$sums" "$STATIC/SHA256SUMS"
chmod 644 "$STATIC/SHA256SUMS"
cp "$DIR/version.txt" "$STATIC/version.txt"
chmod 644 "$STATIC/version.txt"

git -C "$SITE_DIR" add public/static/SHA256SUMS public/static/version.txt
if git -C "$SITE_DIR" diff --cached --quiet; then
    fnet_log "site already lists $FNET_VERSION ($FNET_COMMIT); nothing to do"
    exit 0
fi
git -C "$SITE_DIR" --no-pager diff --cached

if [ $PUSH -eq 1 ]; then
    git -C "$SITE_DIR" commit -m "chore: fnet binaries $FNET_VERSION ($FNET_COMMIT)"
    # Something else may have pushed to the site since it was checked out.
    for attempt in 1 2 3; do
        if git -C "$SITE_DIR" push; then
            fnet_log "pushed $FNET_VERSION ($FNET_COMMIT) to the site"
            exit 0
        fi
        fnet_log "push rejected (attempt $attempt); rebasing onto the site's latest"
        sleep $((attempt * 5))
        git -C "$SITE_DIR" pull --rebase || break
    done
    fnet_die "could not push to the site. R2 and the Docker image may already serve $FNET_VERSION while SHA256SUMS still lists the old build: fix the site push and re-run this step"
else
    fnet_log "staged in $SITE_DIR; commit and push to publish"
fi
