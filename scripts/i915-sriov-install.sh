#!/bin/bash
#
# Copyright (C) 2026  Laszlo Zrubecz <mail@zrubi.hu>
#
# Fetch the built i915 SR-IOV modules from the build qube, install them for
# one dom0 kernel, rebuild that kernel's initramfs, and build the matching VM
# kernel. These are steps 5 and 6 of docs/i915-driver-setup.md, and the dracut
# part of step 1.
# Guide: docs/i915-build-scripts.md
#
# Runs in dom0 as a normal user, and uses sudo for each command that writes
# outside your home. Without --yes it fetches and checks, then only prints
# the install commands.
#
# Usage: i915-sriov-install.sh <BUILD_QUBE> <KERNEL_VERSION> <DRIVER_TAG> [--yes]
#   e.g. i915-sriov-install.sh dev-build 7.3.4-1.qubes.fc41.x86_64 2026.11.26
#
# Fetches  ~/i915-sriov-build/<VERSION>-<RELEASE>_<DRIVER_TAG>/{i915.ko,intel_sriov_compat.ko}
#          from the build qube (the output of i915-sriov-build-vm.sh)
#          into the same path in dom0
# Writes   /lib/modules/<KERNEL_VERSION>/extra/{i915.ko,intel_sriov_compat.ko}  (sudo)
#          /boot/initramfs-<KERNEL_VERSION>.img  (dracut, only for this kernel)
#          /var/lib/qubes/vm-kernels/<VERSION>-<RELEASE>.SRIOV/  (qubes-prepare-vm-kernel)
# Backup   the modules it replaces in extra/ are first copied to ~/i915-sriov-backup/.
#          The initramfs is not backed up: to go back, boot another kernel.
#
# It stops before doing anything if the VM kernel directory already exists.
# It does not delete anything. It does not touch GRUB, or the initramfs of
# other kernels. /boot changes, so re-sign it with Heads before you reboot.
set -euo pipefail

MODULES_BASE=/lib/modules
BOOT_DIR=/boot
VMKERNEL_BASE=/var/lib/qubes/vm-kernels
STAGING_BASE="$HOME/i915-sriov-build"
BACKUP_BASE="$HOME/i915-sriov-backup"
# Where the build script leaves its result, in the build qube. The ~ is
# expanded by the shell of the build qube, not here.
REMOTE_BASE='~/i915-sriov-build'
FILES=(i915.ko intel_sriov_compat.ko)

die() {
    echo "Error: $*" >&2
    exit 1
}

EXECUTE=0
if [ "$#" -eq 4 ] && [ "$4" = "--yes" ]; then
    EXECUTE=1
elif [ "$#" -ne 3 ]; then
    echo "Usage: $0 <BUILD_QUBE> <KERNEL_VERSION> <DRIVER_TAG> [--yes]" >&2
    echo "Without --yes it fetches and checks, then only prints the install commands." >&2
    exit 2
fi
BUILD_QUBE=$1
KERNEL=$2
TAG=$3

# Strict patterns, so the arguments cannot become options or odd paths.
if ! [[ "$BUILD_QUBE" =~ ^[A-Za-z0-9_][A-Za-z0-9_-]*$ ]]; then
    echo "Invalid qube name: $BUILD_QUBE" >&2
    exit 2
fi
if ! [[ "$KERNEL" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?-[0-9]+\.qubes\.fc[0-9]+\.x86_64$ ]]; then
    echo "Invalid kernel version: $KERNEL" >&2
    echo "Expected the full string, like 7.3.4-1.qubes.fc41.x86_64" >&2
    exit 2
fi
if ! [[ "$TAG" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
    echo "Invalid driver tag: $TAG" >&2
    exit 2
fi

[ "$(id -u)" -ne 0 ] || die "run this as a normal user, it uses sudo itself"
qvm-check -q "$BUILD_QUBE" || die "no qube named $BUILD_QUBE"

SHORT=${KERNEL%%.qubes.*}
NAME="${SHORT}_${TAG}"
STAGING="$STAGING_BASE/$NAME"
KDIR="$MODULES_BASE/$KERNEL"
EXTRA="$KDIR/extra"
BACKUP="$BACKUP_BASE/${KERNEL}_${TAG}_$(date -u +%Y%m%dT%H%M%SZ)"
VMKERNEL_NAME="${SHORT}.SRIOV"
VMKERNEL_DIR="$VMKERNEL_BASE/$VMKERNEL_NAME"

[ -d "$KDIR" ] || die "kernel $KERNEL is not installed ($KDIR not found)"
[ ! -e "$VMKERNEL_DIR" ] ||
    die "$VMKERNEL_DIR already exists. Move it away yourself, then run this again."

# --- Fetch. This writes only into the staging directory in your home. ---

mkdir -p "$STAGING"
for f in "${FILES[@]}"; do
    echo "+ qvm-run --pass-io $BUILD_QUBE 'cat $REMOTE_BASE/$NAME/$f' > $STAGING/$f"
    qvm-run --pass-io "$BUILD_QUBE" "cat $REMOTE_BASE/$NAME/$f" > "$STAGING/$f"
done

# --- Checks. They only read. ---

for f in "${FILES[@]}"; do
    [ -s "$STAGING/$f" ] || die "$STAGING/$f is empty"
    # A plain byte search for the kernel string, nothing parses the file.
    grep -a -q -F "vermagic=$KERNEL " "$STAGING/$f" ||
        die "$f was not built for kernel $KERNEL"
done

echo
echo "Fetched and checked for $KERNEL. Compare these with the hashes printed by the build:"
(cd "$STAGING" && sha256sum "${FILES[@]}")
echo

# --- Install. ---

run() {
    if [ "$EXECUTE" -eq 1 ]; then
        printf '+'
    else
        printf 'would run:'
    fi
    printf ' %q' "$@"
    printf '\n'
    if [ "$EXECUTE" -eq 1 ]; then
        "$@"
    fi
}

backed_up=()
for f in "${FILES[@]}"; do
    if [ -e "$EXTRA/$f" ]; then
        backed_up+=("$f")
    fi
done

if [ "${#backed_up[@]}" -ne 0 ]; then
    run mkdir -p "$BACKUP_BASE"
    run mkdir "$BACKUP"
    for f in "${backed_up[@]}"; do
        run cp -a "$EXTRA/$f" "$BACKUP/$f"
    done
else
    echo "Nothing to back up: $EXTRA has no modules from an earlier install."
fi

run sudo mkdir -p "$EXTRA"
for f in "${FILES[@]}"; do
    run sudo install -m 0644 -o root -g root "$STAGING/$f" "$EXTRA/$f"
done
run sudo depmod -a "$KERNEL"

if [ "$EXECUTE" -eq 1 ]; then
    found=$(modinfo -k "$KERNEL" -n i915)
    echo "modinfo -k $KERNEL -n i915 -> $found"
    case "$found" in
        "$EXTRA"/*) echo "OK: i915 resolves to extra/." ;;
        *) die "i915 resolves to $found, not into $EXTRA. Use the rollback below." ;;
    esac
else
    echo "would check: modinfo -k $KERNEL -n i915 must point into $EXTRA"
fi

# The initramfs of this kernel only, so the custom i915 is in it. This must come
# after the modules are installed and depmod has run. The other kernels keep their
# initramfs, so they stay bootable as a fallback.
run sudo dracut --force "$BOOT_DIR/initramfs-$KERNEL.img" "$KERNEL"

# The VM kernel. It copies /lib/modules/<KERNEL_VERSION>, so it must come
# after the modules are installed.
run sudo qubes-prepare-vm-kernel "$KERNEL" "$VMKERNEL_NAME"

# --- What is left to do. ---

echo
if [ "$EXECUTE" -eq 0 ]; then
    echo "This was a dry run. Nothing was installed. Run again with --yes to do it."
    echo
fi
echo "To roll back:"
if [ "${#backed_up[@]}" -ne 0 ]; then
    for f in "${backed_up[@]}"; do
        echo "  sudo cp -a $BACKUP/$f $EXTRA/$f"
    done
fi
for f in "${FILES[@]}"; do
    case " ${backed_up[*]:-} " in
        *" $f "*) ;;
        *) echo "  sudo rm $EXTRA/$f   # new file, no earlier version" ;;
    esac
done
echo "  sudo depmod -a $KERNEL"
echo "  sudo rm -r $VMKERNEL_DIR   # only if no qube uses it"
echo "The initramfs is not backed up. To go back, boot another kernel."
echo
echo "Still to do:"
echo "  - re-sign /boot with Heads before you reboot, /boot has changed"
echo "  - to use the VM kernel, set it on a qube (see docs/i915-driver-setup.md):"
echo "      qvm-prefs <QUBE> kernel $VMKERNEL_NAME"
