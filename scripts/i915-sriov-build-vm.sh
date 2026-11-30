#!/bin/bash
#
# Copyright (C) 2026  Laszlo Zrubecz <mail@zrubi.hu>
#
# Build the out-of-tree i915 SR-IOV modules for one dom0 kernel.
# This is step 4 of docs/i915-driver-setup.md. Guide: docs/i915-build-scripts.md
#
# Runs in a qube (a dev VM, or a disposable you started by hand), never in dom0.
# It needs no network and no root, and it never changes the clone.
#
# Usage: i915-sriov-build-vm.sh <KERNEL_VERSION> <DRIVER_TAG>
#   e.g. i915-sriov-build-vm.sh 7.3.4-1.qubes.fc41.x86_64 2026.11.26
#
# It expects, and installs nothing itself:
#   ~/i915-sriov-dkms                   git clone of strongtz/i915-sriov-dkms
#                                       that contains <DRIVER_TAG>
#   /usr/src/kernels/<KERNEL_VERSION>   the kernel-devel headers from dom0
#
# It writes ~/i915-sriov-build/<VERSION>-<RELEASE>_<DRIVER_TAG>/ with the two
# modules, SHA256SUMS, vermagic.txt and build-info.txt. i915-sriov-install.sh in
# dom0 fetches the two modules from there, so keep that path. The build tree is
# kept next to it, in the same name with ".work" added. Nothing is ever deleted.
set -euo pipefail

REPO="$HOME/i915-sriov-dkms"
HEADERS_BASE=/usr/src/kernels
OUT_BASE="$HOME/i915-sriov-build"
# Paths of the modules inside the driver tree.
MODULES=(drivers/gpu/drm/i915/i915.ko compat/intel_sriov_compat.ko)
TOOLS=(git tar make gcc sha256sum modinfo nproc)

die() {
    echo "Error: $*" >&2
    exit 1
}

if [ "$#" -ne 2 ]; then
    echo "Usage: $0 <KERNEL_VERSION> <DRIVER_TAG>" >&2
    echo "Example: $0 7.3.4-1.qubes.fc41.x86_64 2026.11.26" >&2
    exit 2
fi
KERNEL=$1
TAG=$2

# Strict patterns, so the arguments cannot become options or odd paths.
if ! [[ "$KERNEL" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?-[0-9]+\.qubes\.fc[0-9]+\.x86_64$ ]]; then
    echo "Invalid kernel version: $KERNEL" >&2
    echo "Expected the full string, like 7.3.4-1.qubes.fc41.x86_64" >&2
    exit 2
fi
if ! [[ "$TAG" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
    echo "Invalid driver tag: $TAG" >&2
    exit 2
fi

# 7.3.4-1.qubes.fc41.x86_64 -> 7.3.4-1
SHORT=${KERNEL%%.qubes.*}

# --- Checks. Nothing is created before all of them pass. ---

missing=()
for tool in "${TOOLS[@]}"; do
    command -v "$tool" >/dev/null 2>&1 || missing+=("$tool")
done
if [ "${#missing[@]}" -ne 0 ]; then
    die "missing tools: ${missing[*]} (install them in this qube, see docs/i915-build-scripts.md)"
fi

if ! err=$(git -C "$REPO" rev-parse --git-dir 2>&1); then
    die "$REPO is not usable as a git repository: $err"
fi

# Resolve the tag to a commit. The commit is what gets built and recorded.
if ! COMMIT=$(git -C "$REPO" rev-parse --verify --quiet "refs/tags/${TAG}^{commit}"); then
    die "tag $TAG not found in $REPO (last tags: $(git -C "$REPO" tag -l | tail -n 5 | tr '\n' ' '))"
fi

HEADERS="$HEADERS_BASE/$KERNEL"
if ! [ -f "$HEADERS/Makefile" ]; then
    die "no kernel headers in $HEADERS. Install the kernel-devel RPM for $KERNEL offline with 'sudo rpm -ivh' (see docs/i915-build-scripts.md)"
fi

OUT="$OUT_BASE/${SHORT}_${TAG}"
WORK="$OUT.work"
[ ! -e "$OUT" ] || die "$OUT already exists. Move or delete it first."
[ ! -e "$WORK" ] || die "$WORK already exists. Move or delete it first."

# --- Build. ---

mkdir -p "$OUT_BASE"
mkdir "$OUT" "$WORK"

trap 'rc=$?; if [ "$rc" -ne 0 ]; then
    echo "Build failed. Nothing was deleted. Before you try again, move or delete:" >&2
    echo "  $OUT" >&2
    echo "  $WORK" >&2
fi' EXIT

echo "Kernel:  $KERNEL"
echo "Driver:  $TAG -> $COMMIT"
echo "Headers: $HEADERS"
echo "Output:  $OUT"

# Build from the commit itself, not from the working tree, so local changes and
# leftovers of earlier builds in the clone cannot change the result.
git -C "$REPO" archive --format=tar "$COMMIT" | tar -x -C "$WORK"

make -C "$HEADERS" M="$WORK" -j"$(nproc)" modules

names=()
for mod in "${MODULES[@]}"; do
    name=$(basename "$mod")
    [ -f "$WORK/$mod" ] || die "the build did not produce $mod"
    cp "$WORK/$mod" "$OUT/$name"
    vermagic=$(modinfo -F vermagic "$OUT/$name")
    case "$vermagic" in
        "$KERNEL "*) ;;
        *) die "$name was built for '$vermagic', not for $KERNEL" ;;
    esac
    echo "$name: $vermagic" >> "$OUT/vermagic.txt"
    names+=("$name")
done

(cd "$OUT" && sha256sum "${names[@]}" > SHA256SUMS)

{
    echo "kernel: $KERNEL"
    echo "driver_tag: $TAG"
    echo "driver_commit: $COMMIT"
    echo "built_utc: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "script: $(basename "$0")"
} > "$OUT/build-info.txt"

echo
echo "Done. Result in $OUT:"
(cd "$OUT" && cat SHA256SUMS vermagic.txt)
echo
echo "Next, in dom0, fetch and install it (see docs/i915-build-scripts.md):"
echo "  i915-sriov-install.sh <THIS_QUBE> $KERNEL $TAG"
echo
echo "The build tree is kept in $WORK. Delete it yourself when you no longer need it."
