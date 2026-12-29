# singularity-flake
Build the Foundation edition of [Singularity Desktop](https://github.com/singularityos-lab/singularity-desktop) with Nix, or enable it as a Wayland session on NixOS.

The default package includes the desktop, Sinty compositor and 12 applications.
The first build compiles Foundation 1.7.6, then uses Forge to build the shared
SIT and libsinty libraries, programs and plugins. Each compiler process can use
several GiB of RAM. On machines with limited memory, run
`nix build --max-jobs 1 --cores 2` to build one derivation at a time.

## Usage

```sh
# Run the packaged Singularity Desktop binary directly without installing.
# This is useful for quick experiments, but it is not a full display-manager
# session.
nix run github:mateoalfaro/singularity-flake

# Build the package
nix build github:mateoalfaro/singularity-flake
```

## NixOS module

For a real desktop session, use the NixOS module. Add the flake to your inputs
and enable it with a single option. This registers the session with an existing
display manager. Enable the optional Singularity greeter below if the machine
does not already have one.

```nix
{
  inputs.singularity-desktop.url = "github:mateoalfaro/singularity-flake";

  outputs = { self, nixpkgs, singularity-desktop, ... }: {
    nixosConfigurations.myhost = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        singularity-desktop.nixosModules.default
        { programs.singularity-desktop.enable = true; }
      ];
    };
  };
}
```

## Configuration

```nix
{
  programs.singularity-desktop = {
    enable = true;

    # Optional: you can also exclude bundled applications from the system profile.
    excludePackages = with pkgs; [
      singularity-calculator
      singularity-music
      singularity-store
    ];

    # To keep only Files, replace excludePackages with this setting.
    # core-apps.enable = false;

    greeter = {
      enable = true;   # enables the Singularity greeter via greetd (disabled by default)
      # background = ./wallpaper.jpg;
    };

  };

  # The Singularity Cachix binary cache is enabled by default. Set this to
  # false if you do not want to use or trust it.
  # singularity-flake.cache.enable = false;
}
```

`programs.singularity-desktop.excludePackages` accepts package values, like
`environment.gnome.excludePackages`. Importing the Singularity NixOS module
adds an overlay that exposes these default applications under `pkgs`:

- `singularity-files`
- `singularity-calculator`
- `singularity-calendar`
- `singularity-edit`
- `singularity-git`
- `singularity-leafs`
- `singularity-monitor`
- `singularity-music`
- `singularity-photos`
- `singularity-store`
- `singularity-videos`
- `singularity-write`

`singularity-files` cannot be excluded: the Singularity portal advertises the
FileChooser interface and delegates it to Files. Setting `core-apps.enable` to
false therefore leaves Files installed while removing the other applications.

When `programs.singularity-desktop.greeter.enable = true`, your desktop session
is started by `greetd` on `tty1`. If you later switch to another display
manager such as GDM with `nixos-rebuild switch` while still logged into that session,
the existing `greetd` session will still be present in `tty1/tty2`.
Reboot for the old session to disappear.
This appears to be intended greetd behavior and cannot be fixed by this flake.

For display manager changes such as `greetd` <-> `gdm`, prefer one of these:

- use `nixos-rebuild boot` and reboot
- run `nixos-rebuild switch` from another TTY or over SSH
- after switching, move to the VT where the new display manager started
  (commonly `Ctrl`+`Alt`+`F2` or `Ctrl`+`Alt`+`F3`)

### Custom package requirements

`programs.singularity-desktop.package` can be overridden, but the replacement
package must provide the same runtime interface as the default package:

- `bin/singularity-labwc-session`
- `bin/singularity-desktop-session`
- `bin/labwc`
- the greeter executables used by the module
- Wayland session metadata under `share/wayland-sessions`
- xdg-desktop-portal metadata and services, including a desktop-specific
  config at `share/xdg-desktop-portal/<desktop>-portals.conf`
- `passthru.providedSessions`

The portal configuration must be scoped to the package's desktop name. The
module installs the package as an additional portal implementation and uses a
low-priority `xdg.portal.configPackages` entry, so GNOME, KDE, Hyprland, Niri,
and other desktop modules can retain their own portal configuration when they
are used instead of Singularity. A replacement package must not provide a
generic `share/xdg-desktop-portal/portals.conf` that changes portal selection
for every desktop.

## Building from source

The flake tracks `nixos-unstable` and upstream `master` with submodules.
`flake.lock` records both commits. The desktop source supplies the component
manifest, compositor patches, toolkit and application sources. The build also
uses Zig 0.16 and Clang. It requires no container or system installation.

`nix/packages/foundation.nix` pins the Foundation 1.7.6 source by commit and
hash. The 1.7.5 SDK bootstraps the compiler and downloads the locked registry
packages. Foundation 1.7.6 uses Forge for the desktop components and session
tests on both architectures. Forge support on ARM64 is experimental. Iride
keeps its upstream C backend.

```sh
nix build .#singularity-desktop-core
nix build .#singularity-files
nix flake check --no-build --all-systems
nix flake check --max-jobs 1 --cores 2
```

The last command builds all packages and runs the native package checks.
CI uses separate x86-64 and ARM64 runners. A successful build does not test
signing in through a display manager.

To use a local desktop checkout, select the revision from the lock file
and initialize its submodules.

```sh
git clone https://github.com/singularityos-lab/singularity-desktop.git
git -C singularity-desktop checkout "$(jq -r '.nodes["singularity-desktop-src"].locked.rev' flake.lock)"
git -C singularity-desktop submodule update --init --recursive
nix build --override-input singularity-desktop-src 'git+file:'"$PWD"'/singularity-desktop?submodules=1'
```

## Updating inputs

Run `nix flake update` to advance both inputs. Inspect changes to
`subprojects/packaging/build/components.json` and the compositor wraps
when updating the desktop.

The registry fetch in `nix/packages/foundation.nix` verifies each package
against upstream's Foundation lockfiles. All subsequent compilation uses
that registry offline. When the locked package set changes, temporarily
set `outputHash = pkgs.lib.fakeHash;` and run `nix build`. After all package
digests have been verified, replace the placeholder with the reported
recursive hash and rerun `nix flake check`. The speech service uses a
separate Go vendor hash in `nix/packages/native.nix`.
