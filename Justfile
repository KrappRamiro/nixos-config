
host := `cat .machine-name`

deploy:
    NIXPKGS_ALLOW_UNFREE=1 nixos-rebuild switch --flake .#{{host}} --sudo --impure

debug:
    NIXPKGS_ALLOW_UNFREE=1 nixos-rebuild switch --flake .#{{host}} --sudo --show-trace --verbose

update:
    NIXPKGS_ALLOW_UNFREE=1 nix flake update

# To re-enroll from scratch: sudo rm -rf /var/lib/fprint/ && sudo systemctl restart fprintd
fingerprint-enroll:
    sudo fprintd-enroll krapp

logout:
    swaymsg exit

# Battery profile: conserve battery lifespan (charge between 40-80%)
battery-longevity:
    echo "auto" | sudo tee /sys/class/power_supply/BAT0/charge_behaviour
    sudo tlp setcharge 50 80 BAT0

# Battery profile: charge to full (e.g. before a long day without outlet)
battery-full:
    sudo tlp fullcharge BAT0

# Battery profile: run purely from AC, ignore battery entirely (preserves charge level)
battery-ac-only:
    echo "inhibit-charge" | sudo tee /sys/class/power_supply/BAT0/charge_behaviour

# Show disk usage overview: partition usage, trash, cache breakdown, nix store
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

# Run nix garbage collection and delete all old system generations (requires sudo)
disk-clean-nix:
    sudo nix-collect-garbage -d

# Full cleanup: safe caches + nix GC
disk-clean: disk-clean-safe disk-clean-nix

# Visualize nix store space: which GC roots are keeping the most paths alive
# Opens result in browser. Pass -s=SIZE to filter (e.g. just disk-nix-graph -s=500MB)
disk-nix-graph *args:
    nix-du {{args}} | dot -Tsvg > /tmp/nix-du.svg
    ${BROWSER:-firefox} /tmp/nix-du.svg

