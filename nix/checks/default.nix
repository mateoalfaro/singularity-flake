{
  self,
  nixpkgs,
  system,
  applicationIds,
}:

let
  pkgs = nixpkgs.legacyPackages.${system};
  cacheSubstituter = "https://singularity-flake.cachix.org";
  cachePublicKey = "singularity-flake.cachix.org-1:VuMgdHdcA0CNCZiX05SEqR/e78PGf3obmZI/2zI4CEo=";
  appIdsFrom =
    configuration:
    map (application: application.passthru.sintyAppId) (
      builtins.filter (
        application: application ? passthru.sintyAppId
      ) configuration.environment.systemPackages
    );
  evaluate =
    module:
    (nixpkgs.lib.nixosSystem {
      inherit system;
      modules = [
        self.nixosModules.default
        { system.stateVersion = "26.05"; }
        module
      ];
    }).config;
  packages = self.packages.${system};
  overlay = self.overlays.default pkgs { };
  legacyConfiguration = evaluate (
    { pkgs, ... }: {
      programs.singularity-desktop = {
        enable = true;
        package = pkgs.singularity-desktop-core;
        excludePackages = [ pkgs.singularity-calculator ];
        greeter = {
          enable = true;
          user = "legacy-greeter";
          background = ../../README.md;
        };
      };
      programs.sinty-desktop.excludePackages = [ pkgs.sinty-music ];
      singularity-flake.cache.enable = false;
      services.displayManager.defaultSession = "singularity-desktop";
    }
  );
  defaultConfiguration = evaluate {
    programs.sinty-desktop.enable = true;
  };
  cacheDisabledConfiguration = evaluate {
    programs.sinty-desktop.enable = true;
    sinty-flake.cache.enable = false;
  };
  greeterConfiguration = evaluate {
    programs.sinty-desktop = {
      enable = true;
      greeter.enable = true;
    };
  };
  excludedConfiguration = evaluate (
    { pkgs, ... }: {
      programs.sinty-desktop = {
        enable = true;
        excludePackages = with pkgs; [
          sinty-calculator
          sinty-music
        ];
      };
    }
  );
  bareConfiguration = evaluate {
    programs.singularity-desktop = {
      enable = true;
      core-apps.enable = false;
    };
  };
  excludedFilesConfiguration = evaluate (
    { pkgs, ... }: {
      programs.sinty-desktop = {
        enable = true;
        excludePackages = [ pkgs.sinty-files ];
      };
    }
  );
  serviceOverridesConfiguration = evaluate {
    programs.sinty-desktop.enable = true;
    networking.networkmanager.enable = false;
    hardware.bluetooth.enable = false;
    services.upower.enable = false;
    services.power-profiles-daemon.enable = false;
    services.pipewire.enable = false;
    security.polkit.enable = false;
    security.rtkit.enable = false;
  };
  customConfiguration = evaluate {
    programs.sinty-desktop = {
      enable = true;
      package = pkgs.writeShellScriptBin "custom-singularity-desktop" "exit 0";
      excludePackages = [ packages.sinty-calculator ];
    };
  };
  defaultIds = appIdsFrom defaultConfiguration;
  excludedIds = appIdsFrom excludedConfiguration;
  bareIds = appIdsFrom bareConfiguration;
  failedFilesAssertions = builtins.filter (
    assertion: !assertion.assertion
  ) excludedFilesConfiguration.assertions;
  failedCustomAssertions = builtins.filter (
    assertion: !assertion.assertion
  ) customConfiguration.assertions;
  singularitySessionTarget = defaultConfiguration.systemd.user.targets.singularity-session;
  applicationPackages = map (id: packages."sinty-${id}") applicationIds;
in
{
  module-options =
    assert packages.default == packages.sinty-desktop;
    assert packages.default.meta.mainProgram == "sinty-desktop";
    assert builtins.all
      (
        id:
        let
          current = "sinty-${id}";
          legacy = "singularity-${id}";
        in
        packages.${current} == packages.${legacy}
        && overlay.${current} == packages.${current}
        && overlay.${legacy} == packages.${current}
      )
      (
        applicationIds
        ++ [
          "desktop"
          "desktop-core"
        ]
      );
    assert builtins.all (
      id:
      packages.default.applications."singularity-${id}".singularityAppId == id
      && packages.default.sintyApplications."sinty-${id}".meta.mainProgram == "sinty-${id}"
    ) applicationIds;
    assert defaultConfiguration.programs.singularity-desktop.enable;
    assert legacyConfiguration.programs.sinty-desktop.package == packages.sinty-desktop-core;
    assert legacyConfiguration.programs.sinty-desktop.greeter.background == ../../README.md;
    assert legacyConfiguration.services.greetd.settings.default_session.user == "legacy-greeter";
    assert !legacyConfiguration.sinty-flake.cache.enable;
    assert appIdsFrom legacyConfiguration == excludedIds;
    assert builtins.elem "singularity-desktop"
      legacyConfiguration.services.displayManager.sessionData.sessionNames;
    assert builtins.elem cacheSubstituter (defaultConfiguration.nix.settings.extra-substituters or [ ]);
    assert builtins.elem cachePublicKey (
      defaultConfiguration.nix.settings.extra-trusted-public-keys or [ ]
    );
    assert
      !(builtins.elem cacheSubstituter (
        cacheDisabledConfiguration.nix.settings.extra-substituters or [ ]
      ));
    assert
      !(builtins.elem cachePublicKey (
        cacheDisabledConfiguration.nix.settings.extra-trusted-public-keys or [ ]
      ));
    assert builtins.length defaultIds == builtins.length applicationIds;
    assert builtins.all (id: builtins.elem id defaultIds) applicationIds;
    assert builtins.length excludedIds == builtins.length applicationIds - 2;
    assert !(builtins.elem "calculator" excludedIds);
    assert !(builtins.elem "music" excludedIds);
    assert bareIds == [ "files" ];
    assert builtins.length failedFilesAssertions >= 1;
    assert builtins.length failedCustomAssertions >= 1;
    assert defaultConfiguration.networking.networkmanager.enable;
    assert defaultConfiguration.hardware.bluetooth.enable;
    assert defaultConfiguration.services.upower.enable;
    assert defaultConfiguration.services.power-profiles-daemon.enable;
    assert defaultConfiguration.services.pipewire.enable;
    assert defaultConfiguration.services.pipewire.alsa.enable;
    assert defaultConfiguration.services.pipewire.pulse.enable;
    assert defaultConfiguration.security.polkit.enable;
    assert defaultConfiguration.hardware.graphics.enable;
    assert defaultConfiguration.security.pam.services ? singularity-lockscreen;
    assert greeterConfiguration.services.greetd.enable;
    assert greeterConfiguration.services.greetd.settings.default_session.user == "greeter";
    assert !defaultConfiguration.services.greetd.enable;
    assert defaultConfiguration.security.rtkit.enable;
    assert !serviceOverridesConfiguration.networking.networkmanager.enable;
    assert !serviceOverridesConfiguration.hardware.bluetooth.enable;
    assert !serviceOverridesConfiguration.services.upower.enable;
    assert !serviceOverridesConfiguration.services.power-profiles-daemon.enable;
    assert !serviceOverridesConfiguration.services.pipewire.enable;
    assert !serviceOverridesConfiguration.security.polkit.enable;
    assert !serviceOverridesConfiguration.security.rtkit.enable;
    assert singularitySessionTarget.bindsTo == [ "graphical-session.target" ];
    assert singularitySessionTarget.wants == [ "graphical-session-pre.target" ];
    pkgs.runCommand "sinty-desktop-module-options" { } ''
      touch $out
    '';

  cached-packages =
    pkgs.runCommand "sinty-desktop-cached-packages"
      {
        paths = pkgs.lib.unique (builtins.attrValues packages);
      }
      ''
        mkdir -p $out
        echo "Cached all sinty-desktop packages ($(echo "$paths" | wc -w) store paths)"
      '';

  package-layout =
    pkgs.runCommand "sinty-desktop-package-layout"
      {
        core = packages.sinty-desktop-core;
        calculator = packages.sinty-calculator;
        files = packages.sinty-files;
        git = packages.sinty-git;
        store = packages.sinty-store;
        write = packages.sinty-write;
        aggregate = packages.default;
        applications = pkgs.lib.concatStringsSep " " applicationPackages;
      }
      ''
        app_ids=(${pkgs.lib.concatStringsSep " " applicationIds})
        app_paths=($applications)

        for index in "''${!app_ids[@]}"; do
          app_id="''${app_ids[$index]}"
          app_path="''${app_paths[$index]}"

          test ! -e "$core/bin/sinty-$app_id"
          test ! -e "$core/bin/singularity-$app_id"
          test "$app_path/bin/sinty-$app_id" -ef "$app_path/bin/singularity-$app_id"
          test -x "$aggregate/bin/singularity-$app_id"

          # Every split application wrapper must expose its own data directory.
          grep -aF "$app_path/share" "$app_path/bin/singularity-$app_id" >/dev/null

          for service in "$app_path/share/dbus-1/services/"*.service; do
            [ -f "$service" ] || continue
            grep -F "Exec=$app_path/bin/" "$service"
          done
          for manifest in "$app_path/share/singularity/"{cards/*.card,widgets/*.widget}; do
            [ -f "$manifest" ] || continue
            module=$(sed -n 's/^Module=//p' "$manifest")
            test -f "$(dirname "$manifest")/$module"
          done

          # Outputs that ship a schema must also ship their compiled database.
          if find "$app_path/share/glib-2.0/schemas" \
            -name '*.gschema.xml' -print -quit 2>/dev/null | grep -q .; then
            test -e "$app_path/share/glib-2.0/schemas/gschemas.compiled"
          fi
        done

        test -f "$core/lib/singularity/plugins/caffeine/caffeine.plugin"
        test -f "$core/share/dbus-1/services/org.freedesktop.secrets.service"
        for plugin in photos-wallpapers videos-recent video-thumbnails; do
          directory="$aggregate/share/singularity/plugins/$plugin"
          test -f "$directory/$plugin.plugin"
          test -f "$directory/lib$plugin.so"
        done

        for command in "$aggregate"/bin/singularity-*; do
          test "$command" -ef "$aggregate/bin/sinty-''${command##*/singularity-}"
        done
        # Smoke-test the Foundation session dispatcher without starting a compositor.
        status=0
        "$core/bin/sinty-session" >usage 2>&1 || status=$?
        test "$status" = 2
        grep -F 'usage: singularity-session' usage
        "$core/bin/sinty-compositor" --version
        for name in singularity-desktop singularity-session singularity-labwc-session \
          singularity-desktop-session singularity-greeter singularity-lockscreen \
          singularity-splash singularity-shortcut labwc; do
          test -x "$core/bin/$name"
        done
        session="$core/share/wayland-sessions/singularity-desktop.desktop"
        grep -Fx "Name=Sinty Desktop" "$session"
        grep -Fx "Exec=$core/bin/sinty-labwc-session" "$session"
        grep -Fx "DesktopNames=Singularity" "$session"
        grep -Fx "libexecdir=$core/libexec" "$core/share/singularity/session.conf"
        for service in singularity-polkit-agent xdg-desktop-portal-singularity; do
          test -x "$core/libexec/$service"
          grep -Fx "ExecStart=$core/libexec/$service" "$core/share/systemd/user/$service.service"
        done
        test -e "$core/share/systemd/user/singularity-session.target"
        test -e "$core/share/glib-2.0/schemas/gschemas.compiled"
        test -e "$core/share/glib-2.0/schemas/dev.sinty.desktop.gschema.xml"
        test -e "$core/share/xdg-desktop-portal/singularity-portals.conf"
        test ! -e "$core/share/xdg-desktop-portal/portals.conf"
        test -e "$core/share/xdg-desktop-portal/portals/singularity.portal"
        test -x "$core/libexec/hyprpicker"
        test -e "$core/share/backgrounds/singularity/default.png"
        grep -F "$core/libexec/xdg-desktop-portal-singularity" \
          "$core/share/dbus-1/services/org.freedesktop.impl.portal.desktop.singularity.service"
        test ! -e "$core/share/applications/dev.sinty.calculator.desktop"
        test -e "$calculator/share/applications/dev.sinty.calculator.desktop"
        test -e "$files/share/icons/hicolor/scalable/apps/ush-penguin.svg"
        test ! -e "$core/share/icons/hicolor/scalable/apps/ush-penguin.svg"
        for provider in "${pkgs.dbus}/bin" "${pkgs.networkmanager}/bin" "${pkgs.wl-clipboard}/bin"; do
          grep -aF "$provider" "$core/bin/singularity-labwc-session" >/dev/null
        done

        # Split application wrappers expose only the runtime tools they need.
        grep -aF "${pkgs.git}/bin" "$git/bin/singularity-git" >/dev/null
        grep -aF "${pkgs.flatpak}/bin" "$store/bin/singularity-store" >/dev/null
        for provider in "${pkgs.bash}/bin" "${pkgs.zip}/bin" "${pkgs.coreutils}/bin"; do
          grep -aF "$provider" "$write/bin/singularity-write" >/dev/null
        done
        for provider in "${pkgs.libarchive}/bin" "${pkgs.unzip}/bin" "${pkgs.gnutar}/bin" "${pkgs.zip}/bin"; do
          grep -aF "$provider" "$files/bin/singularity-files" >/dev/null
        done

        test -x "$aggregate/bin/singularity-desktop"
        touch $out
      '';
}
