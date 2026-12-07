{
  description = "bat, with man page hyperlinks and formatting kept by --strip-ansi=auto (a fork of sharkdp/bat)";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, ... }@inputs:
    let
      supportedSystems = [
        "x86_64-linux" # 64-bit Intel/AMD Linux
        "aarch64-linux" # 64-bit ARM Linux
        "aarch64-darwin" # 64-bit ARM macOS
        "x86_64-darwin" # 64-bit Intel macOS
      ];

      forEachSupportedSystem =
        f:
        inputs.nixpkgs.lib.genAttrs supportedSystems (
          system:
          f {
            inherit system;
            pkgs = import inputs.nixpkgs {
              inherit system;
            };
          }
        );

      cargoToml = builtins.fromTOML (builtins.readFile ./Cargo.toml);

      # nixpkgs' bat recipe (dependencies, man page, completions, the less
      # wrapper and the tests it skips in the sandbox), built from this tree.
      # Its build runs the full cargo test suite.
      batFor =
        pkgs:
        pkgs.bat.overrideAttrs (old: {
          version = cargoToml.package.version;
          src = self;
          cargoDeps = pkgs.rustPlatform.importCargoLock { lockFile = ./Cargo.lock; };
          # nixpkgs skips the Git diff tests, which need git. With git here
          # they run; only its pager and filesystem skips remain.
          nativeCheckInputs = (old.nativeCheckInputs or [ ]) ++ [ pkgs.git ];
          checkFlags = builtins.filter (
            flag: !(pkgs.lib.hasPrefix "--skip=diff" flag || flag == "--skip=plain_without_diff_still_works")
          ) old.checkFlags;
          meta = old.meta // {
            description = "cat(1) clone with wings; this fork keeps man page hyperlinks with --strip-ansi=auto";
            homepage = "https://github.com/pmarreck/bat";
          };
        });
    in
    {
      packages = forEachSupportedSystem (
        { pkgs, system }:
        {
          default = batFor pkgs;
          bat = self.packages.${system}.default;
        }
      );

      # Mechatron Prime CI builds these for every push (.mechatron-prime/targets);
      # ./test builds them locally.
      checks = forEachSupportedSystem (
        { pkgs, system }:
        let
          bat = self.packages.${system}.default;
        in
        {
          # The build and the full cargo test suite.
          default = bat;

          fmt = pkgs.runCommand "bat-fmt-check" { nativeBuildInputs = [ pkgs.cargo pkgs.rustfmt ]; } ''
            cd ${self}
            cargo fmt --all -- --check
            touch $out
          '';

          clippy = bat.overrideAttrs (old: {
            pname = "bat-clippy";
            nativeBuildInputs = old.nativeBuildInputs ++ [ pkgs.clippy ];
            buildPhase = ''
              runHook preBuild
              cargo clippy --locked --offline --all-targets --all-features -- -D warnings
              runHook postBuild
            '';
            doCheck = false;
            doInstallCheck = false;
            installPhase = "touch $out";
            postInstall = "";
            postFixup = "";
          });
        }
      );

      devShells = forEachSupportedSystem (
        { pkgs, system }:
        {
          default = pkgs.mkShell {
            inputsFrom = [ self.packages.${system}.default ];
            packages = with pkgs; [
              cargo
              rustc
              rustfmt
              clippy
            ];
          };
        }
      );
    };
}
