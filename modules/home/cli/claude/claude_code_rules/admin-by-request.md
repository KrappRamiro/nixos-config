# Admin By Request on this machine

This is the Ubuntu work laptop. It runs Admin By Request (ABR), a company
privilege manager that hooks sudo, PAM, NSS (`/etc/nsswitch.conf`) and
polkit. Invoke the `admin-by-request` skill before: any `sudo` or root
task; apt or dpkg touching `abr-*` packages; editing `/etc/nsswitch.conf`
or `/etc/pam.d`; touching ABR services; or diagnosing a boot that ends on
a black screen.

Never stop, restart or disable `abr-service` (sudo crashes without it),
never remove `abr` from nsswitch or `pam_abr.so` from PAM, and never
uninstall or bypass ABR: they are company controls.
