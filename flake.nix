{
  description = "Singularity Desktop — A Wayland desktop environment built on GTK4 and labwc";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-unstable";

    # Last GTK4/Vala revision before upstream switched to the Foundation SDK.
    singularity-desktop-src = {
      url = "git+https://github.com/singularityos-lab/singularity-desktop.git?submodules=1&rev=42e4fca351cadd6c77fe5cf644fcd906000cf836";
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
      applicationPackageNames = map (id: "singularity-${id}") applicationIds;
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
        builtins.listToAttrs (
          map (name: {
            inherit name;
            value = self.packages.${final.stdenv.hostPlatform.system}.${name};
          }) applicationPackageNames
        )
        // {
          singularity-desktop = self.packages.${final.stdenv.hostPlatform.system}.default;
          singularity-desktop-core =
            self.packages.${final.stdenv.hostPlatform.system}.singularity-desktop-core;
        };

      nixosModules.default = import ./nix/modules/singularity-desktop.nix {
        package = pkgs: self.packages.${pkgs.stdenv.hostPlatform.system}.singularity-desktop-core;
        applications =
          pkgs: map (name: self.packages.${pkgs.stdenv.hostPlatform.system}.${name}) applicationPackageNames;
        overlay = self.overlays.default;
        defaultText = "inputs.singularity-desktop.packages.\${pkgs.system}.singularity-desktop-core";
      };
    };
}
