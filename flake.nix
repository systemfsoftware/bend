# Nix flake for Bend, written by release.ts (in the bend-lang.com repo,
# from release/flake.nix.in) with the version and the sha256 of each
# release archive filled in: do not bump it by hand. The package fetches
# the host's archive from GitHub Releases, the same one install.sh and
# the Homebrew formula install, lands it whole in libexec/bend (bin/bend
# beside bend2/ and guide/, the layout the executable expects) and puts
# a wrapper at bin/bend that adds clang to PATH on Linux (bend -o needs
# clang 14+) and names Apple's clang on macOS. On Linux the Bun
# executable is patched to find the store's glibc. Use:
# `nix profile install github:bendlang/bend`, `nix run github:bendlang/bend`,
# or `inputs.bend.url = "github:bendlang/bend"` and
# `inputs.bend.packages.${system}.default` in a flake.
{
  description = "Bend: C speed, CUDA parallelism, Lean proofs, Python syntax";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      ver = "2.0.40";
      archives = {
        aarch64-darwin = { target = "darwin-arm64"; sha256 = "b2be003b041eb6cfc65326be18f79eb2e0bae2189be79a18c507e661b4b6900b"; };
        x86_64-darwin  = { target = "darwin-x64";   sha256 = "9229c8bdd0a93f63fa45cc5af5e9e56389ebb620d655920915daf966c6ca561c"; };
        aarch64-linux  = { target = "linux-arm64";  sha256 = "2f42a6fa34ecdaa71ae105e5fa734f9a07e129d333e45448ab6d2ff03a837570"; };
        x86_64-linux   = { target = "linux-x64";    sha256 = "c9ff8d67bd903fb6ad9a26b43d8a62c01021de82a44d55ce4a3dcd4732113d6b"; };
      };
      each = f: nixpkgs.lib.mapAttrs (system: archive:
        f (import nixpkgs { inherit system; }) archive) archives;
      leanVer = "4.34.0";
      leanReleases = {
        x86_64-linux  = { suffix = "linux";         hash = "sha256-yqqYNWCYyF3A/LvSjh7GbznrZVGCmXK3Uv8g4ShrZGs="; };
        aarch64-linux = { suffix = "linux_aarch64"; hash = "sha256-QLBP23+4SdPIDhDDu+68e3NUttPwdFC5FowhSbQNKoI="; };
      };
      releaseOf = pkgs: archive: pkgs.fetchurl {
        url = "https://github.com/bendlang/bend/releases/download/v${ver}/"
          + "bend-${ver}-${archive.target}.tar.gz";
        inherit (archive) sha256;
      };
      bendttOf = pkgs: archive:
        let
          release = leanReleases.${pkgs.stdenv.hostPlatform.system};
          lean = pkgs.stdenv.mkDerivation {
            pname = "lean4-bin";
            version = leanVer;
            src = pkgs.fetchurl {
              url = "https://github.com/leanprover/lean4/releases/download/v${leanVer}/"
                + "lean-${leanVer}-${release.suffix}.tar.zst";
              inherit (release) hash;
            };
            nativeBuildInputs = [ pkgs.autoPatchelfHook pkgs.zstd ];
            dontConfigure = true;
            dontBuild = true;
            dontStrip = true;
            installPhase = "mkdir -p $out && cp -r . $out";
          };
        in pkgs.stdenv.mkDerivation {
          pname = "bendtt";
          version = ver;
          src = releaseOf pkgs archive;
          nativeBuildInputs = [ lean pkgs.autoPatchelfHook ];
          buildPhase = ''
            runHook preBuild
            lean --version | grep -q 'version ${leanVer},'
            lean -c bendtt.c bend2/bendtt.lean
            leanc -O3 -DNDEBUG bendtt.c -o bendtt
            runHook postBuild
          '';
          installPhase = "install -Dm755 bendtt $out/bin/bendtt";
          meta = {
            description = "BendTT, the kernel bend --verdict runs, built with Lean ${leanVer}";
            license = pkgs.lib.licenses.asl20;
            mainProgram = "bendtt";
          };
        };
    in {
      packages = each (pkgs: archive:
        let
          hasKernel = leanReleases ? ${pkgs.stdenv.hostPlatform.system};
          bendtt = bendttOf pkgs archive;
        in pkgs.lib.optionalAttrs hasKernel { inherit bendtt; } // {
        default = pkgs.stdenv.mkDerivation {
          pname = "bend";
          version = ver;
          src = releaseOf pkgs archive;
          nativeBuildInputs = [ pkgs.makeWrapper ]
            ++ pkgs.lib.optional pkgs.stdenv.hostPlatform.isLinux pkgs.autoPatchelfHook;
          dontBuild = true;
          dontStrip = true;
          installPhase = ''
            mkdir -p $out/libexec/bend $out/bin
            cp -r . $out/libexec/bend
            makeWrapper $out/libexec/bend/bin/bend $out/bin/bend \
              ${if pkgs.stdenv.hostPlatform.isLinux
                then ''--prefix PATH : "${pkgs.lib.makeBinPath [ pkgs.clang ]}"''
                else "--set-default CC /usr/bin/clang"} \
              ${pkgs.lib.optionalString hasKernel "--set-default BENDTT ${bendtt}/bin/bendtt"}
          '';
          meta = {
            description = "Bend: C speed, CUDA parallelism, Lean proofs, Python syntax";
            homepage = "https://bend-lang.com";
            license = pkgs.lib.licenses.asl20;
            mainProgram = "bend";
          };
        };
      });
      apps = each (pkgs: archive: {
        default = {
          type = "app";
          program = "${self.packages.${pkgs.system}.default}/bin/bend";
        };
      });
    };
}
