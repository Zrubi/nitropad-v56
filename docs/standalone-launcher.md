# Standalone GPU disposable launcher

`scripts/gpu-dispvm.py` starts one app in a new disposable that gets one free SR-IOV
VF. It is a local tool that runs in dom0, and it changes nothing in Qubes OS. It is
method B in [gpu-disposables.md](gpu-disposables.md), which also has the prerequisites
and the disposable template settings.

Use it when you do not want to patch dom0. If you want disposables from the menu or
from plain `qvm-run`, use the [`sriov-pool` patch](sriov-pool-patch.md) instead.

Do not use the launcher with a template that has the `sriov-pool` feature set. The
disposable would get two VFs.

## Setup

1. Complete the prerequisites and the template settings in
   [gpu-disposables.md](gpu-disposables.md). Do not set `sriov-pool`.
2. Copy `scripts/gpu-dispvm.py` and `scripts/gpu-vf-status.py` to dom0, for example to
   `~/bin/`, and make them executable. Read them first. They are short.

## Usage

```
gpu-vf-status.py
gpu-dispvm.py [-v] [-q] vGPU-dvm <app-id>
```

- `<app-id>` is the desktop id, for example `org.gnome.Ptyxis` or `org.mozilla.firefox`.
  See [Finding an app id](gpu-disposables.md#finding-an-app-id).
- `-v` prints progress. `-q` reduces messages. The default is silent, as in `qvm-run`.
- The launcher returns the exit code of the app's service.

## Design

- **Launch:** the launcher uses the public `qubesadmin` API in separate steps: create
  the disposable, assign the VF, start the qube, run the app. These are the same calls
  that `qvm-run --dispvm` makes. Neither `qvm-run` nor Qubes core is changed.
- **Free VF:** a VF is free only if no qube has a persistent assignment and no qube has
  it attached. A VF held by any qube, running or halted, is never used. A static qube
  that owns a VF is therefore protected.
- **Lock:** `$XDG_RUNTIME_DIR/gpu-dispvm.lock`, held from the free-VF check until the VF
  is assigned.
- **Pool size:** the number of free VFs at launch time. The VF count is set by
  `i915-vf.sh`, up to `sriov_totalvfs` (7 on the tested system).
- **VF count changes:** only N → 0 → M, and only while no VF is in use. The VF-up script
  follows this order.
- **Static assignments:** they name an exact PCI ID. A qube with one starts only while
  that VF exists and is free.
- **Cleanup:** the disposable is removed when its app closes (`auto_cleanup`). The
  launcher also kills it if it is still running after its service ends. If assignment or
  start fails, the launcher removes the disposable, which returns the VF.

The details of the API behaviour the launcher relies on are in
[findings/launcher-internals.md](findings/launcher-internals.md).

## Limitations

- **Desktop menu entries** are not covered. The dom0 menu runs each entry's `Exec` line
  verbatim. Those entries are generated from the disposable template's applications and
  rewritten after package changes in the template and on manual refresh, so any change
  to them has to be re-applied. The `sriov-pool` patch does not have this limit.
- **Hardware specifics:** the script uses the PF address `0000:00:02.0` and the port
  format `dom0:00_02.x`. They are specific to this machine.
- **Leftovers:** a disposable left behind by a crash is removed by hand, using `qvm-ls`
  to find it and `qvm-remove` to delete it.
- **Boot:** `i915-vf.sh` must be run manually after each boot.
