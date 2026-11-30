# Standalone launcher: API behaviour it relies on

Background notes for [`scripts/gpu-dispvm.py`](../../scripts/gpu-dispvm.py), described in
[standalone-launcher.md](../standalone-launcher.md). They were collected while writing
it, on Qubes OS 4.3 (core-admin 4.3.53). They are not needed to use the launcher.

## Behaviour the launcher relies on

- Device state comes from the `qubesadmin` API. `get_assigned_devices()` gives the
  persistent assignments, and `get_attached_devices()` gives the live attachments
  (`qubesadmin/tools/qvm_device.py`).
- A VF has a `physfn` link in sysfs. A physical function does not.
- `DispVMWrapper.run_service` applies a longer connection timeout only before the
  disposable exists (`qubesadmin/vm/__init__.py`). The launcher passes
  `connect_timeout=disp.qrexec_timeout` itself.
- Disposables copy the template's cloneable properties and features, except
  `preload-dispvm*` (`qubes/vm/dispvm.py`, `DispVM.__init__`). This is how `kernel`,
  `kernelopts`, `virt_mode`, `maxmem`, and `service.software-rendering` reach the
  disposable.
- `from_appvm` requires `template_for_dispvms` to be set (`qubes/vm/dispvm.py`).
- `qvm-service` stores a service flag as the feature `service.<name>`
  (`qubesadmin/tools/qvm_service.py`).
- `qubes.StartApp+<id>` takes the desktop-file id. A short name fails with
  `<name> not found in <dirs>` and exit code 1. That message is shown with `qvm-run -p`.

## Upstream example

The official
[How to use disposables](https://doc.qubes-os.org/en/r4.3/user/how-to-guides/how-to-use-disposables.html#open-an-application-in-a-disposable-from-gui-domain)
page gives `qvm-run --dispvm=default-dvm --service -- qubes.StartApp+firefox` as the
command-line example. On the tested template, `firefox` is not an id. The id is
`org.mozilla.firefox`. This may depend on the template's packaging. It has not been
checked on a second template.
