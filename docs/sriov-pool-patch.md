# `sriov-pool`: a pool of VFs for disposables (patch for testing)

A disposable template with the `sriov-pool` feature gives every new disposable one free
SR-IOV VF. It works with the menu, `qvm-run`, and the API, because the VF is assigned
when the disposable is created. This is method A in [gpu-disposables.md](gpu-disposables.md).

The change is proposed upstream in
[qubes-issues#11293](https://github.com/QubesOS/qubes-issues/issues/11293). It is not
merged, and it is not part of any Qubes OS release. This page is for people who want to
try it while it is under discussion.

**Status:** tested on one machine (Nitropad V56, Meteor Lake-P iGPU `8086:7d55`, Qubes OS
4.3, core-admin 4.3.53, out-of-tree `i915-sriov-dkms`). It has run as the daily setup there
for a couple of days without problems. The code was written with AI assistance and tested on
that machine only.

## What the patch changes

The patch is [`patches/dom0-sriov-pool-r4.3.53.patch`](../patches/dom0-sriov-pool-r4.3.53.patch).
It touches two files in dom0:

- `qubes/ext/sriov.py` (new): a core extension that picks a free VF and assigns it as
  `required`. A VF is free when no qube, running or halted, has it assigned or attached.
- `qubes/vm/dispvm.py`: a new `domain-dispvm-created` event, fired in `from_appvm` after
  the disposable is created on disk and before it is saved or started. If a handler
  raises, the disposable is removed and the error is passed to the caller.

The patch does not register the extension, because that is generated package metadata
and not source code. See step 5 of [Applying the patch](#applying-the-patch).

Read the patch before you apply it. It changes code that runs as root in dom0.

## Requirements

- The prerequisites and the template settings in [gpu-disposables.md](gpu-disposables.md),
  including `sriov-pool` on the disposable template.
- Exactly core-admin **4.3.53**. The patch was made against the `v4.3.53` tag. The steps
  below stop if the installed file is different. Check the version in dom0 with
  `rpm -q qubes-core-dom0`.

## Applying the patch

`patch` is not installed in dom0, so the patch is applied to a clean copy of the source
in a qube, and only the two resulting files go to dom0.

1. **In a qube**, with the `patches/` directory of this repo, build the two files:

   ```
   (cd <PATH_TO_THIS_REPO>/patches && sha256sum -c SHA256SUMS)
   git clone --depth 1 --branch v4.3.53 https://github.com/QubesOS/qubes-core-admin.git
   cd qubes-core-admin
   sha256sum qubes/vm/dispvm.py
   patch -p1 < <PATH_TO_THIS_REPO>/patches/dom0-sriov-pool-r4.3.53.patch
   sha256sum qubes/vm/dispvm.py qubes/ext/sriov.py
   ```

   The hashes must be:

   | File | Before | After |
   |---|---|---|
   | `qubes/vm/dispvm.py` | `1d04c19e0394866e4eb64d0c540cb64b1303a87ae1c486c674f784eca4d3857a` | `be444544187050dc6437a5ab0fb0e9d447e25cdf1d20eb56f86db2472156b433` |
   | `qubes/ext/sriov.py` | does not exist | `bb0a35b5a1ea9124f94de7f08c19f046d67633e087d4527209e1946d0919b8f4` |

   Do not continue if they differ.

2. **In dom0**, copy the two files from the qube. Replace `<QUBE>` and the path:

   ```
   qvm-run --pass-io <QUBE> 'cat <PATH>/qubes/vm/dispvm.py' > ~/dispvm.py
   qvm-run --pass-io <QUBE> 'cat <PATH>/qubes/ext/sriov.py' > ~/sriov.py
   sha256sum ~/dispvm.py ~/sriov.py
   ```

   The hashes must match the "After" column. Copying files into dom0 is a risk by
   itself, which is why the hashes and the patch are checked before and after.

3. **In dom0**, check that the installed file is the base the patch was made for, and
   back up what will change:

   ```
   QUBES_DIR=$(python3 -c "import qubes, os; print(os.path.dirname(qubes.__file__))")
   sha256sum "$QUBES_DIR/vm/dispvm.py"
   cp -a "$QUBES_DIR/vm/dispvm.py" ~/dispvm.py.orig
   cp -a "$QUBES_DIR"/../qubes-*.egg-info/entry_points.txt ~/entry_points.txt.orig
   ```

   The first hash must be the "Before" value above. If it is not, stop.

4. **In dom0**, install the two files:

   ```
   sudo install -m 0644 -o root -g root ~/dispvm.py "$QUBES_DIR/vm/dispvm.py"
   sudo install -m 0644 -o root -g root ~/sriov.py "$QUBES_DIR/ext/sriov.py"
   ```

5. **In dom0**, register the extension.

   Qubes finds extensions through the `qubes.ext` entry points of the installed
   `qubes-core-dom0` package. That list is the file `entry_points.txt` in the package's
   `.egg-info` directory. It is generated when the package is built, from `setup.py`,
   and it is not part of the source tree. A patch made from the source tree can
   therefore not contain it, which is why this step is manual.

   The full upstream change does include the registration, in `setup.py` and in the
   file list of the RPM spec. Once the feature is part of a package, this step is not
   needed.

   Open the installed metadata with `vim`:

   ```
   sudo vim "$QUBES_DIR"/../qubes-*.egg-info/entry_points.txt
   ```

   Under `[qubes.ext]`, add this line:

   ```
   qubes.ext.sriov = qubes.ext.sriov:SRIOVPoolExtension
   ```

   The file belongs to the installed package, so a `qubes-core-dom0` update replaces it
   and removes the registration. The extension then stays on disk but is not loaded,
   which is the same state as after the rollback.

6. **In dom0**, check that it imports, then restart `qubesd`. Do this when no backup or
   update is running:

   ```
   sudo python3 -c "import qubes.ext.sriov, qubes.vm.dispvm; print('ok')"
   sudo systemctl restart qubesd
   sudo journalctl -u qubesd -n 30
   ```

   The log must show no errors.

## Using it

Set the feature on the disposable template. It is a feature, not a property, so
`qvm-prefs` does not accept it:

```
qvm-features vGPU-dvm sriov-pool 8086:7d55
qvm-features vGPU-dvm
```

Then start disposables the usual way: from the application menu, or

```
qvm-run --dispvm=vGPU-dvm -- true
```

Do not start these disposables with `scripts/gpu-dispvm.py`. The disposable would get two
VFs. To see which VFs are free, run `scripts/gpu-vf-status.py` in dom0.

## Checks

| # | Check | Expected | Result |
|---|---|---|---|
| 1 | Open an app from the `vGPU-dvm` entries in the start menu | The disposable starts with a VF | OK |
| 2 | `qvm-run --dispvm=vGPU-dvm -- true` with a free VF | Works | OK |
| 3 | Start as many disposables at once as there are free VFs | Each gets a different VF, and they do not conflict | OK |
| 4 | Start one more than there are free VFs, with `qvm-run` | Message `No free SR-IOV virtual function 8086:7d55 ...` and a non-zero exit code (255 on the tested system) | OK |
| 5 | `qvm-ls` after check 4 | No leftover `dispNNNN` | OK |
| 6 | `sudo journalctl -u qubesd -n 30` after check 4 | The same error and nothing unexpected | OK |
| 7 | Close a disposable, then launch again | The freed VF is used again | OK |
| 8 | Check 4 from the start menu | Fails, with no popup, only a journal entry | Known gap |
| 9 | Preload with the feature set | Not handled: a preload would take a VF | Not tested |

Check 3 was done by starting as many GPU disposables as the machine allowed. No conflicts
were seen, and the VFs came back to the pool after shutdown. It was not a stress test of
simultaneous starts.

## Known gaps

- The template is not checked. A template that is not set up as described in
  [gpu-disposables.md](gpu-disposables.md) fails late, when the disposable starts.
- An error from the menu shows up only in the journal. This matches how other failures
  to create a disposable behave.
- Preloading is not handled. Leave `preload-dispvm-max` empty on the template.
- When a disposable closes, `widget-wrapper` may log `QubesVMNotFoundError: No such
  domain` tracebacks. They also happen with normal disposables and before the patch.

## Rollback

```
sudo cp -a ~/dispvm.py.orig "$QUBES_DIR/vm/dispvm.py"
sudo rm "$QUBES_DIR/ext/sriov.py"
sudo cp -a ~/entry_points.txt.orig "$QUBES_DIR"/../qubes-*.egg-info/entry_points.txt
sudo systemctl restart qubesd
```

A package update of `qubes-core-dom0` overwrites `dispvm.py` and the metadata. That
removes the patch. `sriov.py` stays on disk but is not used. The patch is made for
core-admin 4.3.53 only, and the hash checks above refuse any other version.

## Feedback

Please report what you tried, with your GPU, the Qubes and core-admin versions, and the
result of each check, in
[qubes-issues#11293](https://github.com/QubesOS/qubes-issues/issues/11293). A result from
a second machine is the most useful thing at this stage.
