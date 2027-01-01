# nixos-config

## Setup on NixOS

### Existing machine (desktop, thinkpad)

Clone the repo, then symlink `/etc/nixos` to it so NixOS uses it as the live configuration:

```bash
sudo ln -sf /home/krapp/nixos-config /etc/nixos
```

Create a `.machine-name` file with the host name (this file is gitignored, each machine has its own):

```bash
echo "desktop" > .machine-name   # or "thinkpad", or "ubuntu-gocloud" on the Ubuntu laptop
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

### 2. Habilitar flakes

El installer de Nix no habilita flakes por defecto. Habilitarlos antes de seguir:

```bash
mkdir -p ~/.config/nix
echo "experimental-features = nix-command flakes" >> ~/.config/nix/nix.conf
```

### 3. Clonar el repo y aplicar la config

```bash
git clone https://github.com/KrappRamiro/nixos-config ~/nixos-config
cd ~/nixos-config

# Primera vez: home-manager todavía no está en el PATH
nix run home-manager -- switch --flake .#krapp

# De ahí en adelante
just home-switch
```

La config del host Ubuntu está en `hosts/ubuntu-gocloud/home.nix`.

### 4. Pasos manuales post-install (una sola vez)

Estos pasos requieren permisos de sistema y no se pueden automatizar con Home Manager standalone.

**Agregar el usuario a `trusted-users` en la config del daemon Nix:**

`devenv` necesita pasar el setting `system` al daemon Nix al evaluar shells. Por defecto solo `root` es trusted, así que devenv falla con:

> Failed to get drvPath from shell derivation: warning: ignoring the client-specified setting 'system', because it is a restricted setting and you are not a trusted user

Fix:

```bash
echo "trusted-users = root krapp" | sudo tee -a /etc/nix/nix.conf
sudo systemctl restart nix-daemon
```

**Agregar el usuario al grupo `video`:**

El grupo `video` da acceso a dos cosas:
- `/dev/dri/card*` — Sway necesita esto para DRM atomic commits; sin él aparece `Permission denied` al renderizar
- `/sys/class/backlight/*/brightness` — `brightnessctl` necesita esto para controlar el brillo de pantalla; sin el grupo solo root puede escribir ahí

```bash
sudo usermod -aG video krapp
```

Hacer logout completo para que el grupo se aplique.

**Por qué el `.desktop` sourcéa `hm-session-vars.sh`:**

GDM lanza la sesión con `/bin/sh` (dash), que no sourcéa `~/.bashrc`. El setup de Nix (PATH a `~/.nix-profile/bin`) vive en `.bashrc`, entonces sway arranca con el PATH default de Ubuntu — sin Nix. Esto rompe todo lo que use nombres bare: `swaymsg` (que HM usa internamente para activar `sway-session.target`), `rofi`, y cualquier `exec` en el config de sway.

`hm-session-vars.sh` es generado por HM y sourcéa `nix.sh`, que agrega el perfil de Nix al PATH. Al sourcearlo en el `Exec` del `.desktop`, sway y todos sus procesos hijos tienen el entorno de Nix completo.

**Configurar PAM para Veila (lock screen):**

Veila necesita dos cosas para autenticar la contraseña al desbloquear:

1. Un servicio PAM (`/etc/pam.d/veila`) que solo use módulos disponibles en el Nix store
2. El helper `unix_chkpwd` con bit setuid en una ruta que la `pam_unix.so` de Nix espera

El `pam_unix.so` del Nix store tiene hardcodeado `/run/wrappers/bin/unix_chkpwd`
(la ruta de NixOS). En Ubuntu ese binario vive en `/usr/sbin/unix_chkpwd`. Además:
- `/run` está montado con `nosuid`, así que un symlink no sirve (el kernel ignora suid)
- Ubuntu incluye `pam_sss.so` en su cadena de auth, pero ese módulo no existe en el Nix store

La solución (lo que NixOS hace): montar `/run/wrappers` como su propio tmpfs con suid
habilitado, y copiar `unix_chkpwd` ahí con el bit setuid.

Home Manager genera un script automatizado:

```bash
sudo ~/.config/veila/pam-fix/setup.sh
```

Instala dos systemd units (mount + oneshot copy) que recrean el wrapper en cada boot,
y un `/etc/pam.d/veila` autocontenido que no depende de módulos de Ubuntu.

**Configurar logind para no suspender al cerrar la tapa con monitor externo:**

Por defecto, `systemd-logind` suspende el sistema al cerrar la tapa, incluso con un monitor HDMI conectado. Para que solo envíe una señal de Lock (y Veila se encargue del bloqueo via `bindswitch`):

```bash
sudo mkdir -p /etc/systemd/logind.conf.d
sudo tee /etc/systemd/logind.conf.d/lid-switch.conf << 'EOF'
[Login]
HandleLidSwitchExternalPower=lock
EOF
sudo systemctl restart systemd-logind
```

Esto es equivalente al `services.logind.settings.Login.HandleLidSwitchExternalPower = "lock"` que se configura en NixOS via `configuration.nix`.

**Instalar xdg-desktop-portal para screen sharing:**

Screen sharing en Wayland (Chrome, Discord, Slack, etc.) requiere `xdg-desktop-portal-wlr`. Home Manager no puede instalar servicios de sistema, así que hay que hacerlo con apt una sola vez:

```bash
sudo apt install xdg-desktop-portal xdg-desktop-portal-wlr xdg-desktop-portal-gtk pipewire wireplumber
```

La inicialización del entorno D-Bus ya está en la config de Sway (`dbus-update-activation-environment`), así que no hace falta ningún otro paso.

**Registrar Sway como sesión en GDM:**

Home Manager instala el `.desktop` de Sway en `~/.nix-profile/share/wayland-sessions/`, pero GDM no lo encuentra por dos razones:
- GDM corre como usuario `gdm` y no lee rutas del perfil de usuario
- El `.desktop` del paquete tiene `Exec=sway` sin path absoluto, que GDM no puede resolver

Home Manager genera el archivo de sesión correcto en `~/.local/share/wayland-sessions/sway.desktop`. Hay que hacer dos cosas una sola vez:

**1.** Permitir que `gdm-greeter` pueda traversar el home para seguir el symlink (por defecto el home es `750`, GDM corre como otro usuario y no puede entrar):

```bash
chmod o+x /home/krapp /home/krapp/.local /home/krapp/.local/share
```

**2.** Symlinkear el archivo al path de sistema (requiere root):

```bash
sudo ln -sf ~/.local/share/wayland-sessions/sway.desktop /usr/share/wayland-sessions/sway.desktop
```

Después reiniciar GDM para que lo detecte:

```bash
sudo systemctl restart gdm
```

En el login, clickear en el nombre de usuario y usar el ícono de engranaje ⚙ (esquina inferior derecha) para elegir la sesión Sway.

**Permitir que bwrap del Nix store cree user namespaces (AppArmor):**

Ubuntu restringe la creación de user namespaces sin privilegios via AppArmor
(`kernel.apparmor_restrict_unprivileged_userns=1`). El único perfil que lo
permite explícitamente es el de `/usr/bin/bwrap` (el bubblewrap de Ubuntu);
el bwrap que viene del Nix store, el que usa cualquier paquete armado con
`buildFHSEnv`, como `kiro-cli`, corre sin perfil (`unconfined`) y por lo
tanto queda bloqueado, fallando con:

> bwrap: setting up uid map: Permission denied

Fix: agregar un perfil de AppArmor propio que apunte al path del Nix store
(con glob, para sobrevivir a rebuilds de bubblewrap) en vez de tocar el
perfil de Ubuntu:

```bash
sudo tee /etc/apparmor.d/nix-bwrap > /dev/null <<'EOF'
# Allow bubblewrap binaries built via Nix (nixpkgs `buildFHSEnv`, kiro-cli,
# and anything else that shells out to bwrap from the Nix store) to create
# user namespaces under Ubuntu's AppArmor unprivileged-userns restriction
# (kernel.apparmor_restrict_unprivileged_userns=1).
#
# Mirrors Ubuntu's stock profile for /usr/bin/bwrap
# (/etc/apparmor.d/bwrap-userns-restrict), but attaches to the Nix store
# path instead (which changes hash per rebuild, hence the glob) since the
# stock profile only covers the Ubuntu-packaged binary at /usr/bin/bwrap.

abi <abi/5.0>,

include <tunables/global>

profile nix_bwrap /nix/store/*/bin/bwrap flags=(attach_disconnected,mediate_deleted) {
  allow capability,
  allow file rwlkm /{**,},
  allow network,
  allow unix,
  allow ptrace,
  allow signal,
  allow mqueue,
  allow io_uring,
  allow userns,
  allow mount,
  allow umount,
  allow pivot_root,
  allow dbus,

  allow pix /** -> &nix_bwrap//&nix_unpriv_bwrap,

  include if exists <local/nix_bwrap>
}

profile nix_unpriv_bwrap flags=(attach_disconnected,mediate_deleted) {
  allow file rwlkm /{**,},
  allow network,
  allow unix,
  allow ptrace,
  allow signal,
  allow mqueue,
  allow io_uring,
  allow userns,
  allow mount,
  allow umount,
  allow pivot_root,
  allow dbus,

  allow pix /** -> &nix_unpriv_bwrap,

  audit deny capability,

  include if exists <local/nix_unpriv_bwrap>
}
EOF
sudo apparmor_parser -r /etc/apparmor.d/nix-bwrap
```

Se aplica una sola vez por máquina; al ser un archivo propio en
`/etc/apparmor.d/` (no una edición del perfil de Ubuntu) sobrevive updates
del paquete `apparmor`.

**Permitir que el Chromium del Nix store cree user namespaces (AppArmor):**

Es la misma restricción, pero para Chromium. El perfil de Ubuntu
(`/etc/apparmor.d/chromium`) cubre solo `/usr/lib/chromium`. Sin user
namespaces, el Chromium de Nix cae a su sandbox SUID, que no puede ser setuid
dentro del Nix store, y aborta con:

> FATAL:setuid_sandbox_host.cc The SUID sandbox helper binary was found, but is not configured correctly.

Lo usan los MCP de Playwright y chrome-devtools (`pkgs.chromium`). El perfil
está versionado en `hosts/ubuntu-gocloud/apparmor/nix-chromium` y se instala
con:

```bash
just apparmor-nix-chromium
```

Como el de bwrap, se aplica una sola vez por máquina, y el glob del perfil
(`/nix/store/*-chromium-unwrapped-*/…`) sobrevive a las actualizaciones de
nixpkgs.

**Instalar TLP para que la batería no se descargue tan rápido:**

Por defecto, Ubuntu gestiona la energía con `power-profiles-daemon`, que
puede quedar fijo en el perfil `performance` sin importar si estás
conectado a la corriente o no — esto hace que la batería se descargue
mucho más rápido de lo normal. Home Manager no puede instalar servicios
de sistema, así que hay que hacerlo con apt (el thinkpad ya resuelve esto
a nivel sistema vía `services.tlp` en `hosts/thinkpad/configuration.nix`,
acá es el equivalente manual):

```bash
sudo apt install -y tlp tlp-rdw
sudo systemctl disable --now power-profiles-daemon
sudo systemctl enable --now tlp
```

Agregar las reglas de AC/batería (gobernador de CPU, turbo boost, perfil
de plataforma ACPI):

```bash
sudo tee /etc/tlp.d/90-battery-saving.conf > /dev/null <<'EOF'
CPU_SCALING_GOVERNOR_ON_AC=performance
CPU_SCALING_GOVERNOR_ON_BAT=powersave

CPU_ENERGY_PERF_POLICY_ON_AC=performance
CPU_ENERGY_PERF_POLICY_ON_BAT=power

CPU_MIN_PERF_ON_AC=0
CPU_MAX_PERF_ON_AC=100
CPU_MIN_PERF_ON_BAT=0
CPU_MAX_PERF_ON_BAT=30

CPU_BOOST_ON_AC=1
CPU_BOOST_ON_BAT=0

PLATFORM_PROFILE_ON_AC=performance
PLATFORM_PROFILE_ON_BAT=low-power

PCIE_ASPM_ON_AC=default
PCIE_ASPM_ON_BAT=powersave
EOF
sudo tlp start
```

> INFO: `CPU_MAX_PERF_ON_BAT=30` es un valor probado en el ThinkBook 16 G7
> (Ryzen 5 7535HS) que bajó el consumo medido de ~35 W a ~17 W en batería.
> En otra máquina puede valer la pena ajustarlo si se siente muy lento.

Verificar que corrió:

```bash
tlp-stat -s -p
```

### Redmine MCP config files

The Redmine MCP server reads credentials and user info from `~/.config/redmine/`
at runtime (never stored in the repo). Create these files once per machine:

```bash
mkdir -p ~/.config/redmine
echo "<redmine-url>"      > ~/.config/redmine/url       # URL base de tu instancia (e.g. https://redmine.example.com/)
echo "<api-key>"          > ~/.config/redmine/api-key   # My account → API access key → Show
echo "<username>"         > ~/.config/redmine/username  # Tu login de Redmine (My account → Identificador)
echo "<user-id>"          > ~/.config/redmine/user-id      # curl -H "X-Redmine-API-Key: $(cat ~/.config/redmine/api-key)" "$(cat ~/.config/redmine/url)users/current.json" | jq .user.id
echo "<rrhh-email>"      > ~/.config/redmine/rrhh-email  # Email de administración al que se envía el reporte mensual de horas
```

## Usage

```bash
just deploy   # build and switch to current machine's config
just debug    # same with --show-trace --verbose
just update   # update all flake inputs
```

## Gaming

Steam, Proton GE, gamemode, gamescope y Bottles: por ahora solo en thinkpad. LACT: thinkpad y desktop.

Proton GE, gamemode, gamescope y MangoHud vienen de la config, pero Steam no usa nada de eso solo. Pasos manuales:

1. Después de un deploy que cambie Proton GE, reiniciá Steam para que vea la versión nueva.
2. Para todos los juegos: Steam → Settings → Compatibility → "Default compatibility tool" → `GE-Proton` (así se llama la que trae `proton-ge-bin`, sin número de versión). Para un solo juego: Propiedades del juego → Compatibilidad.
3. Por juego, en Propiedades → General → Opciones de lanzamiento, poné por ejemplo:

   ```
   gamescope -f -- gamemoderun %command%
   ```

   Más variantes (FSR, límite de FPS, MangoHud) en `modules/home/gui/steam.nix`.

Jackbox Utility (`steam.jackboxUtility.enable`, prendido en thinkpad) instala traducciones y arreglos en los juegos de Jackbox. Se abre desde rofi o con `jackbox-utility`. No se actualiza solo: para subir de versión, cambiá `version` y `hash` en `pkgs/jackbox-utility.nix`.

Worms W.M.D (`steam.wormsWmdFix.enable`, prendido en thinkpad): la versión nativa de Linux no arranca sola, le falta `libwavpack` y trae un `libstdc++` demasiado viejo para el driver de video. La opción agrega las dos bibliotecas a la carpeta `lib/` del juego. Si Steam pregunta cómo lanzarlo, elegí la primera opción: la otra usa `Run.sh`, que pisa las rutas de bibliotecas y sigue fallando.

Para programas de Windows que no vienen de Steam: Bottles. Para la GPU (perfil de energía y, en desktop, overclock y ventiladores): `lact`. En desktop, el overdrive necesita reiniciar después del primer deploy.

## Troubleshooting

- [Bluetooth headset volume drops to 0 in calls](docs/bluetooth-call-volume.md)
