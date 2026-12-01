# NitroPad v56

Notes and optional extras for the Nitrokey NitroPad V56 (Intel Meteor Lake iGPU) running
Qubes OS.

**Qubes OS runs on this laptop without any of this.** The NitroPad V56 is
[certified for Qubes OS](https://doc.qubes-os.org/en/latest/user/hardware/certified-hardware/nitropad-v56.html),
and a standard installation works on it without modification. The pages here are not a
setup guide for getting Qubes OS to run.

What is in this repository:

- **A new and optional feature that Qubes OS currently does not offer:** sharing the integrated GPU between
  qubes through SR-IOV, with an out-of-tree driver in dom0, so that apps in a qube can use
  the GPU instead of software rendering. It is experimental, tested on one machine, and not
  supported by the Qubes OS Project or Nitrokey. 
- **Findings from using this laptop,** mainly about that feature: measurements, limits and
  open items.
- **Links to firmware and hardware issues** found on this laptop and reported upstream
  (see [Related links](#related-links)). They are not fixed here.


## Where to start

Read these in order:

1. [`docs/i915-driver-setup.md`](docs/i915-driver-setup.md): build and install the out-of-tree i915 SR-IOV driver (`i915-sriov-dkms`) in dom0, create the VFs, and test them in an AppVM. It marks which commands run in the dev VM and which in dom0, and has backup and revert steps.
2. [`docs/gpu-disposables.md`](docs/gpu-disposables.md): run disposables that each get one VF. It compares the two ways to do it, and lists the prerequisites and the disposable template settings.
3. One of the two methods:
   - [`docs/sriov-pool-patch.md`](docs/sriov-pool-patch.md): a small dom0 patch, proposed upstream in [qubes-issues#11293](https://github.com/QubesOS/qubes-issues/issues/11293). Works with the menu and plain `qvm-run`. **Looking for testers.**
   - [`docs/standalone-launcher.md`](docs/standalone-launcher.md): a script that needs no change to dom0.

## Findings

Measurements and investigations, for reference:

- [`docs/findings/i915-sriov.md`](docs/findings/i915-sriov.md): results, limits, and open items for the SR-IOV setup.
- [`docs/findings/webgl-firefox.md`](docs/findings/webgl-firefox.md): investigation of slow WebGL in Firefox on the vGPU AppVM.
- [`docs/findings/launcher-internals.md`](docs/findings/launcher-internals.md): API behaviour the standalone launcher relies on.

## Scripts and patches

- [`scripts/i915-sriov-build-vm.sh`](scripts/i915-sriov-build-vm.sh): builds the driver modules for one dom0 kernel and one driver tag, offline, in a dev VM. Tested on this laptop, see [`docs/i915-build-scripts.md`](docs/i915-build-scripts.md).
- [`scripts/i915-sriov-install.sh`](scripts/i915-sriov-install.sh): fetches the built modules from the build qube, installs them into `/lib/modules/<kernel>/extra/` in dom0, rebuilds that kernel's initramfs, and builds the VM kernel. Dry run unless given `--yes`. Tested on this laptop, see [`docs/i915-build-scripts.md`](docs/i915-build-scripts.md).
- [`scripts/i915-vf.sh`](scripts/i915-vf.sh): creates the SR-IOV VFs and binds them to `pciback` (run in dom0 after each boot).
- [`scripts/gpu-vf-status.py`](scripts/gpu-vf-status.py): read-only report of each VF as free or in use (dom0).
- [`scripts/gpu-dispvm.py`](scripts/gpu-dispvm.py): starts one app in a new GPU disposable on a free VF (dom0). Method B.
- [`patches/`](patches/): the `sriov-pool` patch for core-admin 4.3.53 and its checksum. Method A.

## Related links

- Driver source: [strongtz/i915-sriov-dkms](https://github.com/strongtz/i915-sriov-dkms) 
- Upstream feature request for the VF pool: [qubes-issues#11293](https://github.com/QubesOS/qubes-issues/issues/11293)
- Upstream bug reports (Dasharo):
  - [Issue #1617: phantom eDP in the VBT](https://github.com/Dasharo/dasharo-issues/issues/1617#issuecomment-6676778443)
  - [Issue #1954: i915 GPU hang after S3 resume](https://github.com/Dasharo/dasharo-issues/issues/1954)
- [Nitrokey support post](https://support.nitrokey.com/t/nitropad-v56-phantom-second-edp-in-the-vbt-gpu-hang-after-s3-resume/7809)
- [Qubes OS HCL report](https://forum.qubes-os.org/t/nitropad-v56-dasharo-heads-with-measured-boot/43877)
