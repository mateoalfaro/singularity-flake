{
  description = "Sinty Desktop — A Wayland desktop environment built with Foundation and the Sinty compositor";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-unstable";

    singularity-desktop-src = {
      url = "git+https://github.com/singularityos-lab/singularity-desktop.git?submodules=1";
      flake = false;
    };
  };

  outputs =
    inputs@{ self, nixpkgs, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems f;
      applicationIds = import ./nix/applications.nix;
      applicationPackageNames = map (id: "sinty-${id}") applicationIds;
    in
    {
      packages = forAllSystems (
        system:
        import ./nix/packages {
          inherit nixpkgs applicationIds inputs;
          pkgs = nixpkgs.legacyPackages.${system};
        }
      );

      checks = forAllSystems (
        system:
        import ./nix/checks {
          inherit
            self
            nixpkgs
            system
            applicationIds
            ;
        }
      );

      overlays.default =
        final: _prev:
        let
          # Compute keys without forcing final.stdenv during overlay construction.
          names =
            nixpkgs.lib.concatMap
              (id: [
                "sinty-${id}"
                "singularity-${id}"
              ])
              (
                applicationIds
                ++ [
                  "desktop"
                  "desktop-core"
                ]
              );
        in
        nixpkgs.lib.genAttrs names (name: self.packages.${final.stdenv.hostPlatform.system}.${name});

      nixosModules.default = import ./nix/modules/singularity-desktop.nix {
        package = pkgs: self.packages.${pkgs.stdenv.hostPlatform.system}.sinty-desktop-core;
        applications =
          pkgs: map (name: self.packages.${pkgs.stdenv.hostPlatform.system}.${name}) applicationPackageNames;
        overlay = self.overlays.default;
        defaultText = "inputs.sinty-desktop.packages.\${pkgs.system}.sinty-desktop-core";
      };
    };
}
