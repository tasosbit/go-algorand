#!/usr/bin/env bash
#
# Builds the FNet node binaries and stages them in OUT_DIR with version.txt and
# SHA256SUMS, in the layout that the Docker image and static.fnet.algorand.tech
# serve.
#
# Usage: scripts/fnet/build.sh OUT_DIR
#
# OUT_DIR is emptied first. Keep it outside the repository: any untracked file
# in the tree marks the next build as dirty (commit hash ending in +).
#
# Environment:
#   FNET_ALLOW_DIRTY=1  build from a tree with local changes anyway. Such a
#                       build can't be published (see common.sh).
#   BRANCH              branch name stamped into the binaries; defaults to the
#                       checked-out branch.
#
# The binaries are installed into $(go env GOBIN) or $(go env GOPATH)/bin, as
# `make buildsrc` does. Set GOPATH to a scratch directory to leave yours alone.

set -euo pipefail

cd "$(dirname "$(realpath "$0")")/../.."
source scripts/fnet/common.sh

[ $# -eq 1 ] || fnet_die "usage: $0 OUT_DIR"
OUT_DIR="$1"

if [ -n "$(git status --porcelain)" ] && [ "${FNET_ALLOW_DIRTY:-}" != 1 ]; then
    git status --short >&2
    fnet_die "the tree has local changes (listed above); commit them or set FNET_ALLOW_DIRTY=1"
fi

# compute_branch.sh falls back to HEAD whenever the tree is dirty; name the
# branch explicitly so the binaries carry it.
export BRANCH="${BRANCH:-$(git rev-parse --abbrev-ref HEAD)}"

fnet_log "building $(git rev-parse --short=8 HEAD) on branch $BRANCH"
make buildsrc

if [ -n "$(go env GOBIN)" ]; then
    GOBIN_DIR="$(go env GOBIN)"
else
    GOBIN_DIR="$(go env GOPATH | cut -d: -f1)/bin"
fi

rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"

for bin in "${FNET_BINARIES[@]}"; do
    install -m 755 "$GOBIN_DIR/$bin" "$OUT_DIR/$bin"
    # The image is alpine, so a binary linked against glibc would not run in it.
    # No pipe into grep -q: under pipefail its early exit can fail readelf with
    # SIGPIPE and hide the match.
    headers=$(readelf -lW "$OUT_DIR/$bin") || fnet_die "readelf failed on $bin"
    if grep -q INTERP <<<"$headers"; then
        fnet_die "$bin is dynamically linked"
    fi
done

# Same format as the version.txt published on fnet.algorand.tech/static, which
# the site's binaries pages read. `algod -v` prints, on its second line:
#   4.8.298710.dev [fnet5] (commit #de8b523a)
full=$("$OUT_DIR/algod" -v | sed -n 2p)
version=$(awk '{print $1}' <<<"$full")
tag=$(awk '{print $2}' <<<"$full" | tr -d '[]')
commit=$(grep -oE '#[0-9a-f]+\+?' <<<"$full" | tr -d '#')
{ [ -n "$version" ] && [ -n "$commit" ]; } || fnet_die "could not parse algod -v output: $full"

cat >"$OUT_DIR/version.txt" <<EOF
full=$full
version=$version
tag=$tag
commit=$commit
EOF

(cd "$OUT_DIR" && sha256sum "${FNET_BINARIES[@]}" >SHA256SUMS)

goal_full=$("$OUT_DIR/goal" -v | sed -n 2p)
[ "$goal_full" = "$full" ] || fnet_die "goal version ($goal_full) differs from algod ($full)"

fnet_log "staged in $OUT_DIR:"
cat "$OUT_DIR/version.txt" "$OUT_DIR/SHA256SUMS"
