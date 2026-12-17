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
# R2's S3 endpoint; defaults to the one of CLOUDFLARE_ACCOUNT_ID. Uploads use
# the S3 API because only it accepts R2 tokens scoped to a single bucket
# (wrangler goes through Cloudflare's REST API, which needs an account-wide
# token).
FNET_R2_ENDPOINT="${FNET_R2_ENDPOINT:-}"

fnet_die() {
    echo "$(basename "$0"): ERROR: $*" >&2
    exit 1
}

fnet_log() {
    echo "$(basename "$0"): $*"
}

# fnet_r2_setup: points the aws CLI at R2 with the keys of the bucket's R2 API
# token (R2_ACCESS_KEY_ID, R2_SECRET_ACCESS_KEY), and nothing else: no profile,
# config file or instance metadata.
fnet_r2_setup() {
    command -v aws >/dev/null || fnet_die "the aws CLI is not installed"
    [ -n "${R2_ACCESS_KEY_ID:-}" ] || fnet_die "R2_ACCESS_KEY_ID is not set"
    [ -n "${R2_SECRET_ACCESS_KEY:-}" ] || fnet_die "R2_SECRET_ACCESS_KEY is not set"
    if [ -z "$FNET_R2_ENDPOINT" ]; then
        [ -n "${CLOUDFLARE_ACCOUNT_ID:-}" ] || fnet_die "CLOUDFLARE_ACCOUNT_ID (or FNET_R2_ENDPOINT) is not set"
        FNET_R2_ENDPOINT="https://$CLOUDFLARE_ACCOUNT_ID.r2.cloudflarestorage.com"
    fi
    export AWS_ACCESS_KEY_ID="$R2_ACCESS_KEY_ID" AWS_SECRET_ACCESS_KEY="$R2_SECRET_ACCESS_KEY"
    export AWS_DEFAULT_REGION=auto AWS_REGION=auto AWS_EC2_METADATA_DISABLED=true
    export AWS_CONFIG_FILE=/dev/null AWS_SHARED_CREDENTIALS_FILE=/dev/null
    unset AWS_SESSION_TOKEN AWS_PROFILE
}

# fnet_r2 ARGS...: runs aws s3api against R2 (after fnet_r2_setup).
fnet_r2() {
    aws --endpoint-url "$FNET_R2_ENDPOINT" s3api "$@"
}

# fnet_r2_put FILE KEY: uploads FILE as FNET_R2_BUCKET/KEY in a single PUT
# (R2 takes up to 5 GiB that way), so a failed upload leaves the old object.
fnet_r2_put() {
    fnet_r2 put-object --bucket "$FNET_R2_BUCKET" --key "$2" --body "$1" \
        --content-type application/octet-stream >/dev/null
}

# fnet_r2_preflight: writes and deletes a probe object, the access the upload
# needs, so a bad token fails before anything is published.
fnet_r2_preflight() {
    fnet_r2_setup
    local probe=".fnet-ci-preflight-${GITHUB_RUN_ID:-$$}" file
    file=$(mktemp)
    echo "$probe" >"$file"
    if ! fnet_r2_put "$file" "$probe"; then
        rm -f "$file"
        fnet_die "cannot write to R2 bucket $FNET_R2_BUCKET"
    fi
    rm -f "$file"
    fnet_r2 delete-object --bucket "$FNET_R2_BUCKET" --key "$probe" >/dev/null \
        || fnet_die "wrote, but cannot delete, $FNET_R2_BUCKET/$probe"
    fnet_log "write access to R2 bucket $FNET_R2_BUCKET checked"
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
