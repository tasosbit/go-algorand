#!/usr/bin/env bash
#
# Pushes the image that docker-build.sh tagged for DIR (or that `docker load`
# restored). Docker nodes (fnet-algod-docker's auto-update.sh) restart onto
# :latest when its digest changes, so :latest goes last, and only after the
# pushed manifest has been checked to be one those nodes can read.
#
# Usage: scripts/fnet/docker-push.sh DIR
#
# Needs `docker login` to the registry first.

set -euo pipefail

cd "$(dirname "$(realpath "$0")")/../.."
source scripts/fnet/common.sh

[ $# -eq 1 ] || fnet_die "usage: $0 DIR"
DIR="$1"
fnet_require_publishable "$DIR"

# The nodes' digest check asks Docker Hub only for Docker v2 manifests and
# manifest lists; an OCI manifest or index gets no digest back and the node
# never updates. Check the pushed :<version> before moving :latest.
readable_by_nodes() {
    local media
    media=$(docker buildx imagetools inspect --raw "$1" | jq -r .mediaType) || return 1
    case "$media" in
        application/vnd.docker.distribution.manifest.v2+json | \
        application/vnd.docker.distribution.manifest.list.v2+json)
            return 0 ;;
    esac
    echo "$(basename "$0"): $1 has manifest type $media" >&2
    return 1
}

fnet_log "pushing $FNET_IMAGE:$FNET_VERSION"
docker push "$FNET_IMAGE:$FNET_VERSION"
readable_by_nodes "$FNET_IMAGE:$FNET_VERSION" ||
    fnet_die "docker nodes can't read that manifest type; not moving :latest"

for tag in "$FNET_COMMIT" latest; do
    fnet_log "pushing $FNET_IMAGE:$tag"
    docker push "$FNET_IMAGE:$tag"
done
