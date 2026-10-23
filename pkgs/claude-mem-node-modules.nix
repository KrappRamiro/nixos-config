# claude-mem's hooks expect its npm dependencies (zod, tree-sitter
# grammars) in node_modules next to the plugin, and refuse to start
# without them. The flake input is a read-only store path, so they are
# fetched here with `bun install` from the plugin's own bun.lock.
#
# This is a fixed-output derivation, so it needs the hash of its output.
# The hash lives in ./claude-mem-node-modules.hash, and `just update`
# (plus deploy and home-switch) rewrites it automatically when bun.lock
# changes. The lockfile hash is part of the name so a stale hash can't
# silently reuse old dependencies.
{
  pkgs,
  lib,
  claude-mem,
}:
let
  src = "${claude-mem}/plugin";
in
pkgs.stdenvNoCC.mkDerivation {
  name = "claude-mem-node-modules-${
    builtins.substring 0 12 (builtins.hashFile "sha256" "${src}/bun.lock")
  }";
  inherit src;
  nativeBuildInputs = [
    pkgs.bun
    pkgs.nodejs
  ];
  SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
  NODE_EXTRA_CA_CERTS = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
  buildPhase = ''
    export HOME=$TMPDIR
    bun install --frozen-lockfile --no-progress
  '';
  installPhase = "cp -r node_modules $out";
  dontFixup = true;
  outputHashMode = "recursive";
  outputHashAlgo = "sha256";
  outputHash = lib.fileContents ./claude-mem-node-modules.hash;
}
