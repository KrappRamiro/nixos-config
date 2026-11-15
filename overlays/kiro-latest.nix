# Newer Kiro IDE than nixpkgs carries (nixpkgs is at 0.12.333, from 2026-08-27).
# Bump `version`, `hash` and the URL together; the hash comes from
#   nix store prefetch-file --hash-type sha256 <url>
#
# From 1.2.4 the tarball no longer ships resources/app/node_modules/@vscode/
# ripgrep/bin/rg, which buildVscode's patchPhase removes before replacing it
# with nixpkgs' ripgrep. The placeholder keeps that rm from failing.
_final: prev: {
  kiro = prev.kiro.overrideAttrs (old: {
    version = "1.2.4";
    src = prev.fetchurl {
      url = "https://prod.download.desktop.kiro.dev/releases/stable/linux-x64/signed/1.2.4/tar/kiro-ide-1.2.4-stable-linux-x64.tar.gz";
      hash = "sha256-Vw0fFLoyuvAU0Nk07I0aiwb4Q5hVEtCFnG1NtWIBwTA=";
    };
    # The agent extension ships its own bwrap, which links libcap.so.2.
    buildInputs = (old.buildInputs or [ ]) ++ [ prev.libcap ];
    prePatch = (old.prePatch or "") + ''
      mkdir -p resources/app/node_modules/@vscode/ripgrep/bin
      touch resources/app/node_modules/@vscode/ripgrep/bin/rg
    '';
    # The bundled ripgrep-universal rg is shipped without the execute bit,
    # so the extension gets EACCES when it spawns it. Point it at nixpkgs'
    # ripgrep, as buildVscode does for its own copy.
    postPatch = (old.postPatch or "") + ''
      rm -f resources/app/node_modules/@vscode/ripgrep-universal/bin/linux-x64/rg
      ln -s ${prev.ripgrep}/bin/rg resources/app/node_modules/@vscode/ripgrep-universal/bin/linux-x64/rg
    '';
  });
}
