# GPU disposables on Qubes OS 4.3

Disposables that each get one virtual function (VF) of an SR-IOV capable GPU. The VF
is taken from a pool of free VFs when the disposable starts, and it is free again when
the disposable is removed.

This was tested on one system only (Meteor Lake-P iGPU, Qubes OS 4.3 dom0, out-of-tree
`i915-sriov-dkms`). It is experimental.

## Two ways to do it

| | Method A: `sriov-pool` patch | Method B: standalone launcher |
|---|---|---|
| What it is | A small change to Qubes core in dom0, proposed upstream in [qubes-issues#11293](https://github.com/QubesOS/qubes-issues/issues/11293) | A script that runs in dom0 and wraps the public `qubesadmin` API |
| Start with | the menu, `qvm-run`, the API | `gpu-dispvm.py` only |
| Changes dom0 | yes, two Python files, lost on a `qubes-core-dom0` update | no |
| How the VF is chosen | set `sriov-pool` on the disposable template | the script picks it |
| Documentation | [sriov-pool-patch.md](sriov-pool-patch.md) | [standalone-launcher.md](standalone-launcher.md) |

Use one method per disposable template. If a template has `sriov-pool` set and is also
started with `gpu-dispvm.py`, the disposable gets two VFs.

Method A is the one that may become part of Qubes OS. Method B works on an unmodified
system, but only for apps started through the script.

## Prerequisites

1. **A working SR-IOV setup**, with the VFs created and bound to `pciback`. Follow
   [i915-driver-setup.md](i915-driver-setup.md), then run `sudo scripts/i915-vf.sh <count>`
   in dom0. The script must be run again after every boot. Neither method creates VFs.
2. **A VM kernel and a template that work with the vGPU**, as in the driver setup. The
   kernel name below is the one from that setup.
3. **A disposable template** configured as below.

You can check which VFs exist and whether they are free with:

```
scripts/gpu-vf-status.py
```

## Disposable template settings

Run these in dom0. `vGPU-dvm` is the name of the disposable template. It must be an
existing qube based on a template with the apps you want to run.

```
qvm-prefs vGPU-dvm template_for_dispvms True
qvm-prefs vGPU-dvm virt_mode hvm
qvm-prefs vGPU-dvm kernel 7.2.11-1.SRIOV
qvm-prefs vGPU-dvm kernelopts "module_blacklist=xe"
qvm-prefs vGPU-dvm netvm ''
qvm-prefs vGPU-dvm maxmem 0
qvm-features vGPU-dvm preload-dispvm-max ''
qvm-service vGPU-dvm software-rendering off
```

Only for method A, also set the pool selector, which is the PCI `<vendor>:<device>` of
the VFs:

```
qvm-features vGPU-dvm sriov-pool 8086:7d55
```

What each setting does:

- `template_for_dispvms` lets the qube be used as a disposable template. It is described
  in the official
  [disposable customization](https://doc.qubes-os.org/en/r4.3/user/advanced-topics/disposable-customization.html)
  page.
- `virt_mode hvm` is the mode this setup was tested in.
- `netvm ''` gives the disposables no network. Set a network qube if the apps need one.
- `kernel` is the VM kernel built in the driver setup. `kernelopts` stops the guest
  from trying the `xe` driver. See [findings/i915-sriov.md](findings/i915-sriov.md).
- `maxmem 0` is the "Include in memory balancing" setting, switched off. PCI-attached
  qubes do not balloon memory. The same setting is used in
  [How to use PCI devices](https://doc.qubes-os.org/en/r4.3/user/how-to-guides/how-to-use-pci-devices.html).
  The qube keeps its full `memory` while it runs, so set `memory` high enough.
- `preload-dispvm-max` must be empty. A preloaded disposable would hold a VF while it
  waits, and method A does not handle preloading. Method B refuses to run if it is above 0.
  The feature is described in
  [How to use disposables](https://doc.qubes-os.org/en/r4.3/user/how-to-guides/how-to-use-disposables.html#faster-disposable-startup-preloading).
- `qvm-service software-rendering off` is the only way to set that service. It is stored
  as a feature. Without it, the guest renders in software.

To customize the template's applications, start the template and change them. This is
described in
[Disposable customization](https://doc.qubes-os.org/en/r4.3/user/advanced-topics/disposable-customization.html#change-application-settings-manually).

## Finding an app id

Both methods run an app through the `qubes.StartApp` service. The argument is the
desktop file id, for example `org.mozilla.firefox` or `org.gnome.Ptyxis`. A short name
such as `firefox` or `ptyxis` can fail. To find the id:

```
grep -rh "StartApp+" ~/.local/share/applications/ /usr/share/applications/ | grep -i <name>
```

Run it in dom0. It was checked on one template only, so the ids may differ on another.

## Limits

- The VF count is set when the VFs are created and can only change while no VF is in
  use. See [findings/i915-sriov.md](findings/i915-sriov.md).
- Windowed 3D apps are limited by the Qubes window path, not by the GPU. Games are out
  of scope.
- The vendor and device ID in the examples (`8086:7d55`) is this machine's GPU. Check
  yours with `lspci -nn`. The standalone launcher also has this machine's PCI address
  hardcoded, see [standalone-launcher.md](standalone-launcher.md).
