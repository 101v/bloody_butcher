{
  description = "Bloody Butcher — a Pomodoro app built with Blood and its native UI toolkit";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  };

  outputs = { self, nixpkgs }:
    let
      version = "0.0.28";

      platforms = {
        aarch64-darwin = {
          asset = "blood-${version}-macos-arm64.tar.gz";
          sha256 = "67037f4b13d6e8eacfd9f320dac2a02f9f6fe393263bed06d02ba281db2d9ee1";
        };
        x86_64-linux = {
          asset = "blood-${version}-linux-x86_64.tar.gz";
          sha256 = "6722f48ec0407017595c0539682077132385607710f1657e3766884a6483365b";
        };
        aarch64-linux = {
          asset = "blood-${version}-linux-arm64.tar.gz";
          sha256 = "657610f36a2c0b04148a651f2f1308f58ef304e11f2991a4b7e0ad2207db1bce";
        };
      };

      forAllSystems = nixpkgs.lib.genAttrs (builtins.attrNames platforms);
    in
    {
      packages = forAllSystems (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          platform = platforms.${system};

          blood = pkgs.stdenvNoCC.mkDerivation {
            pname = "blood";
            inherit version;

            src = pkgs.fetchurl {
              url = "https://github.com/anomalyco/blood/releases/download/v${version}/${platform.asset}";
              sha256 = platform.sha256;
            };

            sourceRoot = ".";
            dontConfigure = true;
            dontBuild = true;
            dontStrip = true;
            dontPatchShebangs = true;

            nativeBuildInputs =
              pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [
                pkgs.autoPatchelfHook
              ];

            buildInputs =
              pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [
                pkgs.stdenv.cc.cc.lib
                pkgs.zlib
              ];

            unpackPhase = ''
              runHook preUnpack
              mkdir -p unpacked
              tar -xzf "$src" -C unpacked
              runHook postUnpack
            '';

            installPhase = ''
              runHook preInstall

              tc_dir="$out/lib/blood/toolchains/v${version}"
              mkdir -p "$tc_dir" "$out/bin"
              cp -a unpacked/. "$tc_dir/"
              chmod +x "$tc_dir/blood"
              if [ -f "$tc_dir/blood-dev" ]; then
                chmod +x "$tc_dir/blood-dev"
              fi
              printf '%s\n' "anomalyco/blood" > "$tc_dir/.source-repo"
              ln -s "toolchains/v${version}" "$out/lib/blood/default"

              cat > "$out/bin/blood" <<EOF
              #!/bin/sh
              export BLOOD_TOOLCHAIN="\''${BLOOD_TOOLCHAIN:-local}"
              export BLOOD_TOOLCHAIN_AUTO="\''${BLOOD_TOOLCHAIN_AUTO:-0}"
              exec "$out/lib/blood/default/blood" "\$@"
              EOF
              chmod +x "$out/bin/blood"

              if [ -f "$tc_dir/blood-dev" ]; then
                cat > "$out/bin/blood-dev" <<EOF
              #!/bin/sh
              export BLOOD_TOOLCHAIN="\''${BLOOD_TOOLCHAIN:-local}"
              export BLOOD_TOOLCHAIN_AUTO="\''${BLOOD_TOOLCHAIN_AUTO:-0}"
              exec "$out/lib/blood/default/blood-dev" "\$@"
              EOF
                chmod +x "$out/bin/blood-dev"
              fi

              if [ -d "$tc_dir/share" ]; then
                ln -s "$tc_dir/share" "$out/share"
              fi

              runHook postInstall
            '';

            meta = with pkgs.lib; {
              description = "The Blood programming language compiler and toolchain";
              homepage = "https://github.com/anomalyco/blood";
              platforms = builtins.attrNames platforms;
              mainProgram = "blood";
            };
          };
        in
        {
          inherit blood;
          default = blood;
        }
      );

      devShells = forAllSystems (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          blood = self.packages.${system}.blood;
        in
        {
          default = pkgs.mkShellNoCC {
            packages = [
              blood
            ] ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [
              pkgs.clang
            ];

            BLOOD_TOOLCHAIN = "local";
            BLOOD_TOOLCHAIN_AUTO = "0";

            shellHook = ''
              export BLOOD_TOOLCHAIN_DIR="${blood}/lib/blood/default"
              echo "Bloody Butcher dev shell — $(blood --version)"
            '';
          };
        }
      );
    };
}
