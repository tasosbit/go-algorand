# shellcheck shell=bash disable=SC2034
# Shared settings and helpers for the FNet build scripts. Source, don't run.
#
# Every setting can be overridden from the environment.

# Binaries shipped in the Docker image and on static.fnet.algorand.tech.
# algorand-indexer and conduit are also served there, but built elsewhere.
FNET_BINARIES=(algod goal kmd node_exporter)

FNET_IMAGE="${FNET_IMAGE:-tasosbit/algod-fnet}"
FNET_R2_BUCKET="${FNET_R2_BUCKET:-fnet-binaries}"
# Where nodes download binaries from: fnet-scripts' update_binary.sh fetches
# https://fnet.algorand.tech/static/<name>, which redirects to the R2 bucket.
FNET_DOWNLOAD_URL="${FNET_DOWNLOAD_URL:-https://fnet.algorand.tech/static}"
FNET_SITE_URL="${FNET_SITE_URL:-https://fnet.algorand.tech}"
# Exact version: wrangler runs with the Cloudflare token in its environment.
FNET_WRANGLER_VERSION="${FNET_WRANGLER_VERSION:-4.172.1}"

fnet_die() {
    echo "$(basename "$0"): ERROR: $*" >&2
    exit 1
}

fnet_log() {
    echo "$(basename "$0"): $*"
}

# fnet_load_version DIR: reads DIR/version.txt (written by build.sh) into
# FNET_VERSION, FNET_TAG and FNET_COMMIT.
fnet_load_version() {
    local dir="$1"
    [ -f "$dir/version.txt" ] || fnet_die "$dir/version.txt not found; run scripts/fnet/build.sh first"
    FNET_VERSION=$(sed -n 's/^version=//p' "$dir/version.txt")
    FNET_TAG=$(sed -n 's/^tag=//p' "$dir/version.txt")
    FNET_COMMIT=$(sed -n 's/^commit=//p' "$dir/version.txt")
    { [ -n "$FNET_VERSION" ] && [ -n "$FNET_COMMIT" ]; } || fnet_die "could not parse $dir/version.txt"
}

# fnet_require_publishable DIR: refuses builds that must not reach FNet nodes:
# ones made from a dirty tree (commit ends in +) and ones whose files no longer
# match their SHA256SUMS.
fnet_require_publishable() {
    local dir="$1"
    fnet_load_version "$dir"
    case "$FNET_COMMIT" in
        *+) fnet_die "build $FNET_VERSION comes from a dirty tree (commit $FNET_COMMIT); refusing to publish" ;;
    esac
    (cd "$dir" && sha256sum --quiet -c SHA256SUMS) || fnet_die "$dir does not match its SHA256SUMS"
}
