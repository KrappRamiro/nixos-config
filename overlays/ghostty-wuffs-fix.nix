# Backports ghostty-org/ghostty#13789 ("pkg/wuffs: use C-only mirror of
# wuffs", merged upstream 2026-08-17) onto nixpkgs' currently-pinned
# ghostty v1.3.1, which predates that fix by several months.
#
# Why this exists: ghostty's build fetches google/wuffs as a Zig package
# dependency. The full wuffs source tree ships a deliberately malformed
# JPEG test fixture (test/data/artificial-jpeg/hippopotamus-bad-comment-length.jpeg)
# that ESET Endpoint Antivirus quarantines as Win32/Exploit.MS04-028 on
# ubuntu-gocloud — a known false positive, see
# https://github.com/google/wuffs/issues/164. Upstream's fix swaps that
# dependency for google/wuffs-mirror-release-c, Google's official C-only
# release mirror, which doesn't include the test corpus.
#
# The fix only touches dependency manifests (pkg/wuffs/build.zig.zon) —
# no Zig source changed — so it backports cleanly onto v1.3.1 via
# postPatch + a matching deps.nix entry, without needing the Zig 0.16
# toolchain that ghostty's unreleased main branch has since moved to.
#
# Remove this overlay once nixpkgs bumps ghostty to a release that
# already contains the fix (check with:
# `curl -s https://raw.githubusercontent.com/ghostty-org/ghostty/v<version>/pkg/wuffs/build.zig.zon`
# and look for `wuffs-mirror-release-c` in the URL). Until then, this is
# a no-op if nixpkgs' ghostty version ever moves off "1.3.1", so a
# `just update` can't silently break the build with a stale deps.nix.
final: prev: {
  ghostty =
    if prev.ghostty.version == "1.3.1" then
      prev.ghostty.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          substituteInPlace pkg/wuffs/build.zig.zon \
            --replace-fail \
              '.url = "https://deps.files.ghostty.org/wuffs-122037b39d577ec2db3fd7b2130e7b69ef6cc1807d68607a7c232c958315d381b5cd.tar.gz",' \
              '.url = "git+https://github.com/google/wuffs-mirror-release-c.git?rev=v0.4.0-alpha.10#7411f488fe2e2c205c3d3b3d28638b7356522930",' \
            --replace-fail \
              '.hash = "N-V-__8AAAzZywE3s51XfsLbP9eyEw57ae9swYB9aGB6fCMs",' \
              '.hash = "N-V-__8AAP5JWgCGP_AD0teWpa4krRvE9VPZzvviGdbmN4jI",'
        '';
        deps = prev.callPackage ./ghostty-wuffs-fix-deps.nix {
          name = "ghostty-cache-${old.version}";
        };
      })
    else
      prev.ghostty;
}
