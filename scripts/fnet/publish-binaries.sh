#!/usr/bin/env bash
#
# Uploads the binaries staged in DIR to the R2 bucket behind
# static.fnet.algorand.tech, then downloads each one back the way nodes do
# (FNET_DOWNLOAD_URL, which redirects to the bucket) and checks it against
# DIR/SHA256SUMS.
#
# Bare-metal nodes (fnet-scripts' update_binary.sh) compare their binaries with
# fnet.algorand.tech/static/SHA256SUMS and then download from here, so run this
# before update-site.sh: once the new SHA256SUMS is live, the files it names
# must already be served. Uploads go one object at a time; if one fails, the
# bucket holds a mix until a re-run (nodes are safe meanwhile: their hash check
# against the old SHA256SUMS rejects the new files).
#
# Usage: scripts/fnet/publish-binaries.sh DIR
#
# Environment:
#   R2_ACCESS_KEY_ID, R2_SECRET_ACCESS_KEY  required: S3 keys of an R2 API
#                                           token with Object Read & Write on
#                                           the bucket
#   CLOUDFLARE_ACCOUNT_ID                   required unless FNET_R2_ENDPOINT is set
#   FNET_R2_BUCKET, FNET_R2_ENDPOINT, FNET_DOWNLOAD_URL  see common.sh

set -euo pipefail

cd "$(dirname "$(realpath "$0")")/../.."
source scripts/fnet/common.sh

[ $# -eq 1 ] || fnet_die "usage: $0 DIR"
DIR="$1"
fnet_require_publishable "$DIR"

fnet_r2_setup

for bin in "${FNET_BINARIES[@]}"; do
    fnet_log "uploading $bin ($(du -h "$DIR/$bin" | cut -f1)) to R2 bucket $FNET_R2_BUCKET"
    fnet_r2_put "$DIR/$bin" "$bin" || fnet_die "upload of $bin failed"
done

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for bin in "${FNET_BINARIES[@]}"; do
    want=$(awk -v f="$bin" '$2 == f {print $1}' "$DIR/SHA256SUMS")
    url="$FNET_DOWNLOAD_URL/$bin"
    got=
    for attempt in 1 2 3 4 5; do
        got=
        if curl -fsSL --retry 3 -H 'Cache-Control: no-cache' -o "$tmp/$bin" "$url"; then
            got=$(sha256sum "$tmp/$bin" | cut -d' ' -f1)
            [ "$got" = "$want" ] && break
        fi
        fnet_log "$url: attempt $attempt got sha256 '${got:-download failed}', want $want; retrying"
        sleep $((attempt * 10))
    done
    [ "$got" = "$want" ] || fnet_die "$url serves sha256 '${got:-nothing}', expected $want"
    fnet_log "verified $url"
done
