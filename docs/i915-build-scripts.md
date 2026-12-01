# Build and install scripts for the i915 SR-IOV modules

Two helper scripts for steps 4 and 5 of [i915-driver-setup.md](i915-driver-setup.md). That
guide is the reference for how the setup works and for everything around it. This one only
covers the scripts.

**Status:** both scripts were used on the Nitropad V56 to build, install and run driver tag
`2026.11.26` for the dom0 kernel `7.3.4-1.qubes.fc41.x86_64`. That setup is in daily use.
It is the only combination tested. Other kernels and driver tags should work the same way,
but have not been tried.

| Script | Runs in | What it does |
|---|---|---|
| [`i915-sriov-build-vm.sh`](../scripts/i915-sriov-build-vm.sh) | a dev VM or a disposable, never dom0 | Builds the two modules for one dom0 kernel and one driver tag, offline |
| [`i915-sriov-install.sh`](../scripts/i915-sriov-install.sh) | dom0, as a normal user | Fetches the two modules from the build qube, installs them into `/lib/modules/<kernel>/extra/`, rebuilds that kernel's initramfs, and builds the VM kernel |

## What they do not do

- The build script never uses the network. The install script only talks to the build qube.
- Neither script deletes anything. The build keeps its work directory, and the installer
  backs up the modules it replaces.
- The installer rebuilds the initramfs of the one kernel you name, and no other. It does not
  back it up. The way back is to boot another kernel.
- They do not touch GRUB, the initramfs of other kernels, or Heads. `/boot` changes, so you
  re-sign it with Heads yourself before you reboot. They do not set the
  kernel of any qube. The steps around these two are in
  [i915-driver-setup.md](i915-driver-setup.md): the dom0 kernel options, the headers and
  the VM kernel support package (steps 1 to 3), and the VFs and the qube settings
  (steps 7 and later).
- They do not check the driver source. The clone is trusted as it is, like in the manual
  guide.

## Where the scripts live

Put them where you keep your own tools. On the tested setup the build script is in the
template's `/usr/local/bin`, and the install script is in dom0's `~/bin`. The examples
below call them by name, without a path.

Read both before you use them. The install script runs `sudo` in dom0.

## What you need before the build

In the build qube:

1. **The driver clone in `~/i915-sriov-dkms`.** The script never clones, because the build
   qube should not need network access. Clone it in a qube that has network, then move the
   whole directory, with `.git`, into the build qube, and keep the same user:

   ```
   git clone --branch 2026.11.26 https://github.com/strongtz/i915-sriov-dkms.git
   ```

   The clone needs the tag you will ask for. A `--depth 1` clone of that tag is enough.
   Keep the full history if you want to review the changes between two tags before moving
   to a new one (`git diff <OLD_TAG> <NEW_TAG> --stat`).

2. **The packages the headers need, installed in the template.** The build qube cannot
   fetch anything, and a package installed in an AppVM is gone after it shuts down, because
   its system image comes from the template. So install the dependencies in the **template**,
   which has network access, and restart the build qube. To see what the headers package
   asks for, run this in the qube where you have the RPM (step 2 of
   [i915-driver-setup.md](i915-driver-setup.md) shows how to get it):

   ```
   rpm -qpR ./kernel-latest-devel-7.3.4-1.qubes.fc41.x86_64.rpm
   ```

   Install what is missing in the template with `dnf`, as usual. The kernel build can need
   more than this list. A failed build shows which package is missing.

3. **The kernel headers for the target dom0 kernel,** in
   `/usr/src/kernels/<KERNEL_VERSION>`. Copy the RPM into the build qube as in step 2 of
   [i915-driver-setup.md](i915-driver-setup.md), then install it there with `rpm`, not
   `dnf`. `rpm` never uses the network, and it refuses, with the name, if a dependency is
   missing:

   ```
   sudo rpm -ivh ./kernel-latest-devel-7.3.4-1.qubes.fc41.x86_64.rpm
   ```

   In an AppVM this is gone after the qube shuts down, so repeat it for each build. The
   headers are only needed while you build.

4. **The build tools:** `git`, `tar`, `make`, `gcc`, `sha256sum`, `modinfo` and `nproc`. The
   script lists the ones that are missing. Install them in the template too.

## Build

In the build qube, with the full kernel version string of the dom0 kernel (the
`uname -r` of the kernel you are building for, and the name of its directory in
`/usr/src/kernels`) and the driver tag:

```
i915-sriov-build-vm.sh 7.3.4-1.qubes.fc41.x86_64 2026.11.26
```

The script:

1. Checks that both arguments have the expected form. The kernel version is the full
   string, like `7.3.4-1.qubes.fc41.x86_64`. The tag is letters, digits, dots, dashes and
   underscores.
2. Checks the tools, the clone, that the tag exists in it, and that the headers are
   installed. Nothing is created until all of these pass.
3. Extracts the commit that the tag points to with `git archive`, and builds that. Local
   changes and leftovers in the clone cannot change the result.
4. Fails if a built module does not carry `vermagic` for the requested kernel.

It writes `~/i915-sriov-build/7.3.4-1_2026.11.26/`:

| File | Content |
|---|---|
| `i915.ko`, `intel_sriov_compat.ko` | the modules. The install script fetches these two |
| `SHA256SUMS` | hashes of the two modules, for you to compare with the install script's output |
| `vermagic.txt` | the `vermagic` of each module |
| `build-info.txt` | kernel, driver tag, commit, time |

The directory name has the kernel version with its release number (`7.3.4-1`), then the
tag. The install script looks for the modules in exactly this place, so do not rename it.
The build tree stays next to it as `…_2026.11.26.work`. The script refuses to run if either
directory already exists. Move or delete them yourself.

The commit is printed and written to `build-info.txt`. This is a record of what was built,
not a check.

## Install

In dom0, as a normal user, with the name of the build qube and the same kernel version and
tag. The build qube must exist. If it is halted, `qvm-run` starts it. Read the script first.
It is short, and it prints every command before it runs it.

```
i915-sriov-install.sh <BUILD_QUBE> 7.3.4-1.qubes.fc41.x86_64 2026.11.26
```

Replace `<BUILD_QUBE>` with the name of the build qube, without the angled brackets.

Without `--yes` this fetches and checks, then prints the install commands and stops. The
fetch writes only into `~/i915-sriov-build/7.3.4-1_2026.11.26/` in dom0. The script:

1. Checks the arguments, that the build qube exists (`qvm-check`), that the kernel is
   installed in dom0, and that the VM kernel directory does not exist yet (see below).
2. Fetches the two modules from `~/i915-sriov-build/<…>/` in the build qube, one file at a
   time, with `qvm-run --pass-io`.
3. Fails if a module is empty, or if it does not contain `vermagic=<KERNEL_VERSION> `. This
   is a plain byte search for that text. Nothing is parsed.
4. Prints the hash of each module. Compare them with the hashes the build printed.

If it looks right, run it again with `--yes` added at the end:

```
i915-sriov-install.sh <BUILD_QUBE> 7.3.4-1.qubes.fc41.x86_64 2026.11.26 --yes
```

It then:

1. Copies any module that is already in `extra/` to
   `~/i915-sriov-backup/<KERNEL_VERSION>_<TAG>_<UTC_TIME>/`.
2. Installs the two modules into `/lib/modules/<KERNEL_VERSION>/extra/` with `sudo`.
3. Runs `sudo depmod -a <KERNEL_VERSION>`.
4. Checks that `modinfo -k <KERNEL_VERSION> -n i915` points into `extra/`.
5. Rebuilds the initramfs of this kernel, so the custom `i915` is in it:
   `sudo dracut --force /boot/initramfs-<KERNEL_VERSION>.img <KERNEL_VERSION>`. This has to
   run after the modules are installed and `depmod` has run. The guide's step 1 shows
   `dracut --regenerate-all`, which rewrites the initramfs of every installed kernel,
   including the older one you may need as a fallback. The script rewrites only the one
   it installed the modules for.
6. Builds the VM kernel, as in step 6 of [i915-driver-setup.md](i915-driver-setup.md):
   `sudo qubes-prepare-vm-kernel <KERNEL_VERSION> <VERSION>-<RELEASE>.SRIOV`, for example
   `7.3.4-1.SRIOV`. It copies the modules from `/lib/modules/<KERNEL_VERSION>`, so it
   runs after the install. It takes a while, because it builds an initramfs.

The only check on the VM kernel is the one before everything else: if
`/var/lib/qubes/vm-kernels/<VERSION>-<RELEASE>.SRIOV/` already exists, the script prints that
and stops, before it fetches or installs anything. Move the directory away yourself and run it
again. The script trusts `qubes-prepare-vm-kernel` and does not look inside its result. If
you want to, check the directory and `modules.img` as in step 6 of the manual guide.

At the end it prints the commands to roll back the modules and the VM kernel directory, and
what is left to do. Before you reboot, re-sign `/boot` with Heads, because the initramfs
changed. To use the new VM kernel, set it on a qube:

```
qvm-prefs <QUBE> kernel 7.3.4-1.SRIOV
```

If the new initramfs does not boot, boot another kernel from the GRUB menu. The initramfs
of the other kernels was not touched. If you rebuild for the same kernel, the kernel to fall
back to must be a different version. To run the script again, move the VM kernel directory
it created away first.

## Trust

- The hashes come from the files themselves, so they only help you notice a copy or build
  mix-up when you compare them with the build's output. They are not checked automatically.
- You trust the driver repository, as in the manual guide. The scripts cannot tell a bad
  commit from a bad tag.
- The installer runs `sudo` in dom0 and loads files from another qube. That is why it is a
  plain script that prints every command before it runs, and that does a dry run by
  default. The `vermagic` check catches a module built for the wrong kernel, which would
  otherwise be installed ahead of the in-tree `i915`.

## Messages

Build script:

| Message | Meaning |
|---|---|
| `Invalid kernel version` | Use the full string, as in `uname -r` in dom0 |
| `missing tools: …` | Install them in the build qube |
| `… is not usable as a git repository` | The clone is missing, or it is not in `~/i915-sriov-dkms` |
| `tag … not found` | The clone does not have that tag. Fetch it and move the clone again |
| `no kernel headers in …` | Install the kernel-devel RPM with `rpm -ivh` |
| `… already exists` | An earlier run left the output or work directory. Move or delete it |
| `the build did not produce …` | The `make` output above it shows why |
| `… was built for '…', not for …` | The headers do not match the requested kernel |

Install script:

| Message | Meaning |
|---|---|
| `Invalid qube name`, `Invalid kernel version`, `Invalid driver tag` | The argument has an unexpected form |
| `no qube named …` | `qvm-check` does not know that qube |
| `kernel … is not installed` | `/lib/modules/<KERNEL_VERSION>` does not exist in dom0 |
| `… already exists. Move it away yourself` | The VM kernel directory is already there. Move it, then run the script again |
| `cat: …: No such file or directory`, and the script stops | The build qube has no output for this kernel and tag. A 0-byte file is left in the staging directory. Nothing was installed |
| `… is empty` | The module was empty in the build qube |
| `… was not built for kernel …` | The module has a different `vermagic`. Check the arguments, and rebuild |
| `i915 resolves to …, not into …` | `depmod` did not pick the new module. Use the rollback commands |
