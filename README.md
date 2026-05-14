# nixos-config

## Setup on NixOS

### Existing machine (desktop, thinkpad)

Clone the repo, then symlink `/etc/nixos` to it so NixOS uses it as the live configuration:

```bash
sudo ln -sf /home/krapp/nixos-config /etc/nixos
```

Create a `.machine-name` file with the host name (this file is gitignored, each machine has its own):

```bash
echo "desktop" > .machine-name   # or "thinkpad"
```

Then run `just deploy`.

### New machine

> INFO: Replace `<hostname>` with the hostname your machine will have

The host name must match in three places:

- the directory `hosts/<hostname>/`
- the key in `flake.nix` under `nixosConfigurations`: `<hostname> = mkHost "<hostname>";`
- the content of `.machine-name`

**Steps:**

**1.** Create the host directory by copying an existing one as a base:

```bash
cp -r hosts/desktop hosts/<hostname>
```

**2.** Edit `hosts/<hostname>/configuration.nix` and `hosts/<hostname>/home.nix` for the new machine's needs.

**3.** Generate the hardware config and replace the placeholder:

```bash
nixos-generate-config --show-hardware-config > hosts/<hostname>/hardware-configuration.nix
```

**4.** Register the host in `flake.nix` under `nixosConfigurations`:

```nix
<hostname> = mkHost "<hostname>";
```

**5.** Create `.machine-name`:

```bash
echo "<hostname>" > .machine-name
```

**6.** Deploy:

```bash
just deploy
```

## Setup en Ubuntu (con Home Manager standalone)

Para usar la config de Home Manager en una máquina con Ubuntu (sin NixOS):

### 1. Instalar Nix (multi-user)

```bash
sh <(curl -L https://nixos.org/nix/install) --daemon
```

> INFO: Usar `--daemon` (multi-user) corre un `nix-daemon` como root.

### 2. Clonar el repo y aplicar la config

```bash
git clone https://github.com/KrappRamiro/nixos-config ~/nixos-config
cd ~/nixos-config

# Primera vez: home-manager todavía no está en el PATH
nix run home-manager -- switch --flake .#krapp --impure

# De ahí en adelante
just home-switch
```

La config del host Ubuntu está en `hosts/ubuntu-gocloud/home.nix`.

## Usage

```bash
just deploy   # build and switch to current machine's config
just debug    # same with --show-trace --verbose
just update   # update all flake inputs
```
