#!/usr/bin/env bash
#
# Builds the FNet algod Docker image from a directory staged by build.sh and
# tags it IMAGE:<version>, IMAGE:<commit> and IMAGE:latest (IMAGE is
# $FNET_IMAGE, default tasosbit/algod-fnet). Nothing is pushed.
#
# Usage: scripts/fnet/docker-build.sh DIR

set -euo pipefail

cd "$(dirname "$(realpath "$0")")/../.."
source scripts/fnet/common.sh

[ $# -eq 1 ] || fnet_die "usage: $0 DIR"
DIR="$1"
fnet_load_version "$DIR"
# A dirty build's commit ends in +, which Docker tags can't hold. Such an image
# is for local testing only: docker-push.sh refuses dirty builds.
COMMIT_TAG="${FNET_COMMIT/+/-dirty}"

# CI artifacts lose the executable bit; the image must not.
for bin in "${FNET_BINARIES[@]}"; do
    chmod 755 "$DIR/$bin"
done

# No attestations: they make the pushed tag an OCI image index, which the
# docker nodes' digest check (fnet-algod-docker get_remote_image_digest.sh)
# can't read, so those nodes would stop updating. docker-push.sh checks this.
docker build \
    --provenance=false \
    --sbom=false \
    -f scripts/fnet/Dockerfile \
    --label "org.opencontainers.image.version=$FNET_VERSION" \
    --label "org.opencontainers.image.revision=$FNET_COMMIT" \
    --label "org.opencontainers.image.ref.name=$FNET_TAG" \
    -t "$FNET_IMAGE:$FNET_VERSION" \
    -t "$FNET_IMAGE:$COMMIT_TAG" \
    -t "$FNET_IMAGE:latest" \
    "$DIR"

# The image must report the version it was tagged with.
image_full=$(docker run --rm "$FNET_IMAGE:$FNET_VERSION" algod -v | sed -n 2p)
expected=$(sed -n 's/^full=//p' "$DIR/version.txt")
[ "$image_full" = "$expected" ] || fnet_die "image reports '$image_full', expected '$expected'"

fnet_log "built $FNET_IMAGE:{$FNET_VERSION,$COMMIT_TAG,latest}"
