host := `cat .machine-name`

# List all available recipes
[default]
list:
    @just --list --unsorted

# ---

# Build and switch to the current machine's NixOS config (reads host from .machine-name)
[group('nix')]
deploy: nixos-only claude-mem-hash
    sudo nixos-rebuild switch --flake .#{{host}}

# Same as deploy but with verbose output and stack traces, useful for debugging
[group('nix')]
debug: nixos-only claude-mem-hash
    sudo nixos-rebuild switch --flake .#{{host}} --show-trace --verbose

# Stop deploy and debug on a non-NixOS machine, where home-switch is the right command
[private]
nixos-only:
    @test -e /etc/NIXOS || { echo "Not a NixOS machine: use 'just home-switch'" >&2; exit 1; }

# Update all flake inputs to their latest commits
[group('nix')]
update:
    nix flake update
    @just claude-mem-hash

# Update only Claude Code (the claude-code-nix input) and apply it on this machine
[group('nix')]
update-claude:
    nix flake update claude-code-nix
    @if [ -e /etc/NIXOS ]; then just deploy; else just home-switch; fi

# Refresh the claude-mem npm dependencies hash after its bun.lock changes (runs automatically)
[group('nix')]
claude-mem-hash:
    #!/usr/bin/env bash
    set -euo pipefail
    hash_file=pkgs/claude-mem-node-modules.hash
    if out=$(nix build --no-link .#claude-mem-node-modules 2>&1); then
        exit 0
    fi
    got=$(grep -oP 'got:\s+\K\S+' <<<"$out") || { echo "$out" >&2; exit 1; }
    echo "$got" > "$hash_file"
    nix build --no-link .#claude-mem-node-modules
    echo "claude-mem: updated $hash_file to $got (commit it with the flake.lock change)"

# Evaluate every host and lint the Nix code, without building or switching anything
[group('nix')]
check:
    nix eval --raw .#nixosConfigurations.desktop.config.system.build.toplevel.drvPath > /dev/null
    nix eval --raw .#nixosConfigurations.thinkpad.config.system.build.toplevel.drvPath > /dev/null
    nix eval --raw .#homeConfigurations.krapp.activationPackage.drvPath > /dev/null
    nix run nixpkgs#deadnix -- --fail --exclude hosts/desktop/hardware-configuration.nix hosts/thinkpad/hardware-configuration.nix -- .
    nix run nixpkgs#statix -- check -i hardware-configuration.nix -- .
    nix fmt -- --ci

# Format every Nix file
[group('nix')]
fmt:
    nix fmt

# Apply Home Manager config standalone (Ubuntu or any non-NixOS machine)
[group('nix')]
home-switch: claude-mem-hash
    home-manager switch --flake .#krapp

# Let Nix-built Chromium create user namespaces on Ubuntu, so it keeps its sandbox (non-NixOS only)
[group('nix')]
apparmor-nix-chromium:
    sudo install -m 644 hosts/ubuntu-gocloud/apparmor/nix-chromium /etc/apparmor.d/nix-chromium
    sudo apparmor_parser -r /etc/apparmor.d/nix-chromium

# Keep Admin By Request's NSS module after systemd in nsswitch.conf, or GDM
# boots to a black screen; installs a dpkg hook and fixes the file now
# (work laptop only, needs root; see the admin-by-request skill)
[group('nix')]
abr-nss-order:
    sudo install -m 755 hosts/ubuntu-gocloud/abr/abr-nss-order /usr/local/sbin/abr-nss-order
    sudo install -m 644 hosts/ubuntu-gocloud/abr/zz-abr-nss-order /etc/dpkg/dpkg.cfg.d/zz-abr-nss-order
    sudo /usr/local/sbin/abr-nss-order
    grep -E '^(passwd|group|initgroups):' /etc/nsswitch.conf

# Install the udev rules that Ubuntu lacks (non-NixOS only): Keychron keyboards
# for Chrome WebHID (launcher.keychron.com), and ddcutil's rule so the
# monitor-brightness keys can reach external monitors over I2C (DDC/CI)
[group('nix')]
udev-rules:
    sudo install -m 644 hosts/ubuntu-gocloud/udev/70-keychron.rules /etc/udev/rules.d/70-keychron.rules
    sudo install -m 644 "$(nix build --no-link --print-out-paths --inputs-from . nixpkgs#ddcutil)/lib/udev/rules.d/60-ddcutil-i2c.rules" /etc/udev/rules.d/60-ddcutil-i2c.rules
    sudo udevadm control --reload-rules
    sudo udevadm trigger --subsystem-match=hidraw --subsystem-match=i2c-dev
    getfacl -p /dev/hidraw* /dev/i2c-* 2>/dev/null | grep -B3 "user:$USER" | grep '^# file' || true

# keyd comes from this flake's nixpkgs; a GC root keeps that store path alive.
# Copilot key acts as Super while held, through keyd (non-NixOS only)
[group('nix')]
keyd-copilot:
    #!/usr/bin/env bash
    set -euo pipefail
    keyd=$(nix build --no-link --print-out-paths --inputs-from . nixpkgs#keyd)
    sudo ln -sfn "$keyd" /nix/var/nix/gcroots/keyd
    sudo install -d /etc/keyd
    sudo install -m 644 hosts/ubuntu-gocloud/keyd/default.conf /etc/keyd/default.conf
    sed "s|@keyd@|$keyd|" hosts/ubuntu-gocloud/keyd/keyd.service | sudo install -m 644 /dev/stdin /etc/systemd/system/keyd.service
    sudo systemctl daemon-reload
    sudo systemctl enable keyd
    sudo systemctl restart keyd
    systemctl --no-pager status keyd | head -n 5

# Undo keyd-copilot: stop keyd and remove its service, config and GC root
[group('nix')]
keyd-copilot-remove:
    sudo systemctl disable --now keyd || true
    sudo rm -f /etc/systemd/system/keyd.service /etc/keyd/default.conf /nix/var/nix/gcroots/keyd
    sudo systemctl daemon-reload

# Fix the ThinkBook volume keys that get stuck when held (non-NixOS only)
[group('nix')]
hwdb-volume-fix:
    sudo rm -f /etc/udev/hwdb.d/61-thinkbook-volumeup.hwdb
    sudo install -m 644 hosts/ubuntu-gocloud/hwdb/61-thinkbook-volume-keys.hwdb /etc/udev/hwdb.d/61-thinkbook-volume-keys.hwdb
    sudo systemd-hwdb update
    sudo udevadm trigger --sysname-match='event*'
    cat /sys/bus/serio/devices/serio0/force_release

# ---

# Exit the Sway session
[group('desktop')]
logout:
    swaymsg exit

# Enroll fingerprint for the current user
# To re-enroll from scratch: sudo rm -rf /var/lib/fprint/ && sudo systemctl restart fprintd
[group('desktop')]
fingerprint-enroll:
    sudo fprintd-enroll krapp

# ---

# Battery profile: conserve battery lifespan (thresholds from services.tlp.settings in hosts/thinkpad)
[group('battery')]
battery-longevity:
    echo "auto" | sudo tee /sys/class/power_supply/BAT0/charge_behaviour
    sudo tlp setcharge

# Battery profile: charge to full (e.g. before a long day without outlet)
[group('battery')]
battery-full:
    sudo tlp fullcharge BAT0

# Battery profile: run purely from AC, ignore battery entirely (preserves charge level)
[group('battery')]
battery-ac-only:
    echo "inhibit-charge" | sudo tee /sys/class/power_supply/BAT0/charge_behaviour

# ---

# Show disk usage overview: partition usage, trash, cache breakdown, nix store
[group('disk')]
disk-analyze:
    @echo "=== Partition usage ==="
    df -h /
    @echo ""
    @echo "=== Top space hogs (home, depth 3) ==="
    eza -lDT -rs size --total-size --no-permissions --no-user --no-time --no-quotes -L3 ~
    @echo ""
    @echo "=== Cache breakdown ==="
    du -sh ~/.cache/*/ 2>/dev/null | sort -rh | head -15
    @echo ""
    @echo "=== Nix store ==="
    @echo -n "Total size: "; du -sh /nix/store 2>/dev/null | cut -f1
    @echo -n "Store paths: "; nix path-info --all 2>/dev/null | wc -l
    @echo -n "System generations: "; ls /nix/var/nix/profiles/ | grep -c "^system-[0-9]"
    @echo ""
    @echo "=== Nix GC dry run ==="
    sudo nix-collect-garbage -d --dry-run 2>&1 | grep -E "would remove|store paths would be deleted"

# Remove trash, browser cache, and Python/uv package caches (no sudo needed)
[group('disk')]
disk-clean-safe:
    @echo "Emptying trash..."
    rm -rf ~/.local/share/Trash/*
    @echo "Clearing Mozilla cache..."
    rm -rf ~/.cache/mozilla/
    @echo "Clearing uv cache..."
    uv cache clean 2>/dev/null || true
    @echo "Clearing pip cache..."
    pip cache purge 2>/dev/null || true
    @echo "Done. Run 'df -h /' to verify."

# Run nix garbage collection and delete all old generations, without a password.
# Your own run drops the Home Manager generations; the store GC goes through the
# nix daemon, so no root needed. On NixOS, `sudo` also drops system generations
# (passwordless through the rule in modules/core/users.nix). On Ubuntu, sudo has
# no nix on its PATH and no such rule, so it is skipped.
[group('disk')]
disk-clean-nix:
    nix-collect-garbage -d
    if [ -e /etc/NIXOS ]; then sudo nix-collect-garbage -d; fi

# Full cleanup: safe caches + nix GC
[group('disk')]
disk-clean: disk-clean-safe disk-clean-nix

# Visualize nix store space: which GC roots are keeping the most paths alive. Opens result in browser
# Pass -s=SIZE to filter (e.g. just disk-nix-graph -s=500MB)
[group('disk')]
disk-nix-graph *args:
    nix-du {{args}} | dot -Tsvg > /tmp/nix-du.svg
    ${BROWSER:-firefox} /tmp/nix-du.svg
