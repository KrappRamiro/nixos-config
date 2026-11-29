{
  lib,
  config,
  pkgs,
  ...
}:
let
  cfg = config.core.coolercontrol;

  # CoolerControl's parser only accepts nested values (channel settings,
  # temp_source, ...) as inline tables: `fan1 = { profile_uid = "..." }`.
  # pkgs.formats.toml writes them as separate [a.b] tables, which the daemon
  # rejects, so this renders the file by hand:
  # - an attrset at the top level becomes a [section] (and its attrset
  #   values become [section.key] sub-sections, used for device-settings);
  # - a list of attrsets at the top level becomes [[section]] entries;
  # - anything nested deeper is written inline.
  value =
    v:
    if builtins.isAttrs v then
      "{ " + lib.concatStringsSep ", " (lib.mapAttrsToList (k: x: "${k} = ${value x}") v) + " }"
    else if builtins.isList v then
      "[" + lib.concatMapStringsSep ", " value v + "]"
    else
      builtins.toJSON v;

  keyValues = attrs: lib.concatStrings (lib.mapAttrsToList (k: v: "${k} = ${value v}\n") attrs);

  section =
    name: attrs:
    let
      plain = lib.filterAttrs (_: v: !builtins.isAttrs v) attrs;
      nested = lib.filterAttrs (_: builtins.isAttrs) attrs;
    in
    "\n[${name}]\n"
    + keyValues plain
    + lib.concatStrings (lib.mapAttrsToList (k: v: "\n[${name}.${k}]\n" + keyValues v) nested);

  toToml =
    attrs:
    lib.concatStrings (
      lib.mapAttrsToList (
        name: v:
        if builtins.isList v then
          lib.concatMapStrings (entry: "\n[[${name}]]\n" + keyValues entry) v
        else
          section name v
      ) attrs
    );

  configFile = pkgs.writeText "coolercontrol-config.toml" (toToml cfg.settings);
in
{
  options.core.coolercontrol = {
    enable = lib.mkEnableOption "CoolerControl, a GUI and daemon for controlling fan/pump curves via hwmon and liquidctl";

    # CoolerControl keeps its curves in /etc/coolercontrol/config.toml and
    # rewrites that file itself, so it cannot be a read-only symlink into the
    # Nix store. When this is set, the file is copied over before every daemon
    # start: Nix is the source of truth, and curve edits made in the GUI only
    # last until the next restart or reboot.
    settings = lib.mkOption {
      type = lib.types.nullOr (lib.types.attrsOf lib.types.anything);
      default = null;
      description = "Full CoolerControl config.toml (profiles, functions, device-settings, settings). null leaves the file to the GUI.";
    };
  };

  config = lib.mkIf cfg.enable {
    programs.coolercontrol.enable = true;

    # Fallback for hwmon chips CoolerControl's built-in Super-I/O detection
    # doesn't pick up automatically; run `sudo sensors-detect` to probe.
    environment.systemPackages = [ pkgs.lm_sensors ];

    systemd.services.coolercontrold = lib.mkIf (cfg.settings != null) {
      preStart = ''
        install -D -m 644 ${configFile} /etc/coolercontrol/config.toml
      '';
      # Restart the daemon when the curves change, so a deploy applies them.
      restartTriggers = [ configFile ];
    };
  };
}
