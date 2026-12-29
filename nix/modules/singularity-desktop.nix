{
  package,
  applications,
  overlay,
  defaultText,
}:
{
  lib,
  config,
  pkgs,
  ...
}:

let
  cfg = config.programs.sinty-desktop;
  gcfg = cfg.greeter;
  cacheSubstituter = "https://singularity-flake.cachix.org";
  cachePublicKey = "singularity-flake.cachix.org-1:VuMgdHdcA0CNCZiX05SEqR/e78PGf3obmZI/2zI4CEo=";
  defaultPackage = package pkgs;
  defaultApplications = applications pkgs;
  usingDefaultPackage = cfg.package == defaultPackage;
  applicationId =
    application:
    application.passthru.sintyAppId or application.passthru.singularityAppId
      or (lib.getName application);
  excludedApplicationIds = map applicationId cfg.excludePackages;
  requiredApplicationIds = [ "files" ];
  requiredDefaultApplications = lib.filter (
    application: lib.elem (applicationId application) requiredApplicationIds
  ) defaultApplications;
  enabledOptionalApplications = lib.filter (
    application:
    !(lib.elem (applicationId application) requiredApplicationIds)
    && !(lib.elem (applicationId application) excludedApplicationIds)
  ) defaultApplications;
  selectedDefaultApplications =
    requiredDefaultApplications ++ lib.optionals cfg.core-apps.enable enabledOptionalApplications;
  displayManagerXdgDataDirs = lib.concatStringsSep ":" (
    lib.filter (s: s != "") [
      "${config.services.displayManager.sessionData.desktops}/share"
      "/run/current-system/sw/share"
      (toString (config.services.displayManager.generic.environment.XDG_DATA_DIRS or ""))
    ]
  );

  session-launcher = pkgs.writeShellScript "singularity-greeter-session-launcher" ''
    if [ "$#" -ne 1 ]; then
      echo "singularity-greeter-session-launcher: expected one desktop file argument, got $#" >&2
      exit 1
    fi

    desktop_file="$1"
    if [ -z "$desktop_file" ] || [ ! -r "$desktop_file" ]; then
      echo "singularity-greeter-session-launcher: unreadable session file: $desktop_file" >&2
      exit 1
    fi

    desktop_key() {
      ${pkgs.gawk}/bin/awk -F= -v key="$1" '
        /^\[/ { in_desktop = ($0 == "[Desktop Entry]"); next }
        in_desktop && $1 == key {
          sub(/^[^=]*=/, "")
          print
          exit
        }
      ' "$desktop_file"
    }

    set_var_names() {
      _set_vars=
      for _var_name in "$@"; do
        [ -n "''${!_var_name+x}" ] || continue
        _set_vars="''${_set_vars:+$_set_vars }$_var_name"
      done
      printf '%s\n' "$_set_vars"
    }

    exec_line="$(desktop_key Exec || true)"
    desktop_names="$(desktop_key DesktopNames || true)"
    session_name="$(desktop_key Name || true)"
    session_id="$(${pkgs.coreutils}/bin/basename "$desktop_file" .desktop)"

    if [ -z "$exec_line" ]; then
      echo "singularity-greeter-session-launcher: missing Exec in $desktop_file" >&2
      exit 1
    fi

    if [ -z "$desktop_names" ]; then
      desktop_names="$session_id"
    fi

    current_desktop="$(printf '%s\n' "$desktop_names" \
      | ${pkgs.gnused}/bin/sed -e 's/;*$//' -e 's/;/:/g')"
    if [ -z "$current_desktop" ]; then
      current_desktop="$session_id"
    fi

    clean_exec="$(printf '%s\n' "$exec_line" \
      | ${pkgs.gnused}/bin/sed \
          -e 's/%%/__SINGULARITY_GREETER_PERCENT__/g' \
          -e 's/[[:space:]]*%[fFuUick]//g' \
          -e 's/__SINGULARITY_GREETER_PERCENT__/%/g')"

    if [ -r /etc/profile ]; then
      . /etc/profile
    fi
    if [ -n "''${HOME:-}" ] && [ -r "$HOME/.profile" ]; then
      . "$HOME/.profile"
    fi
    if [ -n "''${HOME:-}" ] && [ -r "$HOME/.xprofile" ]; then
      . "$HOME/.xprofile"
    fi

    # greetd passes start_session.env into PAM before pam_systemd. It clears
    # XDG_SESSION_CLASS before exec, so keep these in the child environment too.
    export XDG_SESSION_TYPE="''${XDG_SESSION_TYPE:-wayland}"
    export XDG_SESSION_CLASS="''${XDG_SESSION_CLASS:-user}"
    export XDG_SESSION_DESKTOP="''${XDG_SESSION_DESKTOP:-$session_id}"
    export XDG_CURRENT_DESKTOP="''${XDG_CURRENT_DESKTOP:-$current_desktop}"
    export DESKTOP_SESSION="''${DESKTOP_SESSION:-$session_id}"
    export GDK_BACKEND="''${GDK_BACKEND:-wayland}"

    if [ -n "$session_name" ]; then
      export SINGULARITY_GREETER_SESSION_NAME="$session_name"
    fi

    export PATH="/run/wrappers/bin:/run/current-system/sw/bin:${config.systemd.package}/bin:${pkgs.dbus}/bin:${pkgs.coreutils}/bin''${PATH:+:$PATH}"
    export XDG_CONFIG_DIRS="/etc/xdg''${XDG_CONFIG_DIRS:+:$XDG_CONFIG_DIRS}"
    export XDG_DATA_DIRS="${displayManagerXdgDataDirs}''${XDG_DATA_DIRS:+:$XDG_DATA_DIRS}"

    if [ -z "''${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ -n "''${XDG_RUNTIME_DIR:-}" ] && [ -S "$XDG_RUNTIME_DIR/bus" ]; then
      export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
    fi

    import_vars="$(set_var_names \
      PATH XDG_CONFIG_DIRS XDG_DATA_DIRS XDG_RUNTIME_DIR XDG_SESSION_ID \
      XDG_SESSION_TYPE XDG_SESSION_CLASS XDG_SESSION_DESKTOP \
      XDG_CURRENT_DESKTOP DESKTOP_SESSION DBUS_SESSION_BUS_ADDRESS \
      WAYLAND_DISPLAY DISPLAY GDK_BACKEND)"

    if [ -n "$import_vars" ]; then
      ${config.systemd.package}/bin/systemctl --user import-environment $import_vars || true
    fi

    ${config.systemd.package}/bin/systemctl --user unset-environment \
      LD_LIBRARY_PATH GI_TYPELIB_PATH GSETTINGS_SCHEMA_DIR QT_QPA_PLATFORMTHEME \
      SINGULARITY_GREETER_SESSION_NAME || true

    if [ -n "$import_vars" ]; then
      ${pkgs.dbus}/bin/dbus-update-activation-environment --systemd $import_vars || true
    fi

    ${pkgs.dbus}/bin/dbus-update-activation-environment \
      LD_LIBRARY_PATH= GI_TYPELIB_PATH= GSETTINGS_SCHEMA_DIR= QT_QPA_PLATFORMTHEME= \
      SINGULARITY_GREETER_SESSION_NAME= || true

    echo "singularity-greeter-session-launcher: session=$session_id desktop=$XDG_CURRENT_DESKTOP type=$XDG_SESSION_TYPE class=$XDG_SESSION_CLASS id=''${XDG_SESSION_ID:-unset}" >&2

    exec ${pkgs.runtimeShell} -c "exec $clean_exec"
  '';

  start-greeter = pkgs.writeShellScript "singularity-start-greeter" ''
    export PATH="${cfg.package}/bin''${PATH:+:$PATH}"
    export SINGULARITY_GREETER_SESSION_DIR="${config.services.displayManager.sessionData.desktops}/share/wayland-sessions"
    export SINGULARITY_GREETER_SESSION_LAUNCHER="${session-launcher}"
    ${lib.optionalString (gcfg.background != null) ''
      export SINGULARITY_GREETER_BACKGROUND=${lib.escapeShellArg "${gcfg.background}"}
    ''}
    if [ -x "${cfg.package}/bin/singularity-session" ]; then
      exec "${cfg.package}/bin/singularity-session" greeter
    fi
    # Keep custom packages using the original greeter interface working.
    exec "${cfg.package}/bin/labwc" -S "${cfg.package}/bin/singularity-greeter"
  '';
in
{
  # Alias individual options so existing definitions, priorities and reads
  # still work when configurations mix the old and new namespaces.
  imports =
    let
      alias = from: to: lib.mkAliasOptionModule (lib.splitString "." from) (lib.splitString "." to);
      desktopAlias = path: alias "programs.singularity-desktop.${path}" "programs.sinty-desktop.${path}";
    in
    [ (alias "singularity-flake.cache.enable" "sinty-flake.cache.enable") ]
    ++ map desktopAlias [
      "enable"
      "package"
      "excludePackages"
      "core-apps.enable"
      "greeter.enable"
      "greeter.user"
      "greeter.background"
    ];

  options.sinty-flake.cache.enable = lib.mkEnableOption "the Sinty Desktop binary cache" // {
    default = true;
    description = ''
      Enable the Sinty Desktop binary cache. The cache is managed by
      the Sinty Desktop project and can be disabled if you do not want
      to trust or use it.
    '';
  };

  options.programs.sinty-desktop = {
    enable = lib.mkEnableOption "Sinty Desktop Environment";

    package = lib.mkOption {
      type = lib.types.package;
      default = defaultPackage;
      defaultText = lib.literalExpression defaultText;
      description = ''
        The sinty-desktop package to use. Defaults to the package
        provided by this flake. Custom packages must provide the session and
        greeter executables used by this module, including
        <filename>bin/singularity-labwc-session</filename>,
        <filename>bin/labwc</filename>, and the portal/session metadata
        installed by the default package. The portal metadata must include
        a desktop-specific configuration at
        <filename>share/xdg-desktop-portal/&lt;desktop&gt;-portals.conf</filename>.
      '';
    };

    excludePackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      example = lib.literalExpression ''
        with pkgs; [
          sinty-calculator
          sinty-music
          sinty-store
        ]
      '';
      description = ''
        Packages from the default Sinty application set that should not
        be installed. This option is supported when using the desktop package
        provided by this flake. Packages that are not part of the default
        application set are ignored. <literal>sinty-files</literal>
        cannot be excluded because it implements the desktop's FileChooser
        portal.
      '';
    };

    core-apps.enable =
      lib.mkEnableOption ''
        installation of the optional Sinty application suite (calculator,
        calendar, edit, git, leafs, monitor, music, photos, store, videos,
        write). Sinty Files remains installed when this is false because
        it provides the FileChooser portal. Individual optional applications
        can still be removed with <option>excludePackages</option>
      ''
      // {
        default = true;
      };

    greeter = {
      enable = lib.mkEnableOption ''
        the Sinty greeter on top of greetd. This replaces your display
        manager with greetd launching the Sinty greeter; disable any
        active display manager (gdm/sddm/lightdm) when enabling this
      '';

      user = lib.mkOption {
        type = lib.types.str;
        default = "greeter";
        defaultText = lib.literalExpression "''greeter''";
        description = ''
          User under which greetd runs the greeter session. Defaults to
          <literal>greeter</literal>, the user NixOS's
          <option>services.greetd</option> creates automatically. If you set
          this to anything else you are responsible for creating that user
          yourself (NixOS requires exactly one of <option>isSystemUser</option>
          / <option>isNormalUser</option>) and adding it to the
          <literal>video</literal>/<literal>input</literal>/<literal>render</literal>
          groups.
        '';
      };

      background = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        description = ''
          Wallpaper image to show as the greeter background. The path is
          copied to the Nix store (world-readable) and exposed to the
          greeter via <literal>SINGULARITY_GREETER_BACKGROUND</literal>. Use
          this when your usual wallpaper lives inside a 0700 home directory
          the <literal>greeter</literal> user cannot read.

          If null, the greeter falls back to the user's AccountsService
          wallpaper (when readable) or the stock Sinty wallpaper.
        '';
      };
    };
  };

  config = lib.mkMerge [
    (lib.mkIf config.sinty-flake.cache.enable {
      nix.settings = {
        extra-substituters = [ cacheSubstituter ];
        extra-trusted-public-keys = [ cachePublicKey ];
      };
    })

    # Make the default applications available as pkgs.sinty-* so option
    # values can use the same `with pkgs; [ ... ]` style as NixOS's GNOME
    # module. Register the overlay whenever this module is imported so those
    # attributes are also available while evaluating the option values.
    {
      nixpkgs.overlays = [ overlay ];
    }

    (lib.mkIf cfg.enable {
      services.displayManager.sessionPackages = [ cfg.package ];

      environment.systemPackages = lib.mkIf usingDefaultPackage selectedDefaultApplications;

      systemd.packages = [ cfg.package ];
      services.dbus.packages = [ cfg.package ];
      security.pam.services.singularity-lockscreen = { };
      hardware.graphics.enable = lib.mkDefault true;

      systemd.user.targets.singularity-session = {
        description = "Sinty compositor session";
        documentation = [ "man:systemd.special(7)" ];
        bindsTo = [ "graphical-session.target" ];
        wants = [ "graphical-session-pre.target" ];
        after = [ "graphical-session-pre.target" ];
      };

      programs.dconf.enable = true;

      # These are the system services used directly by the shell and portal.
      # mkDefault keeps every choice overridable by the host configuration.
      networking.networkmanager.enable = lib.mkDefault true;
      hardware.bluetooth.enable = lib.mkDefault true;
      services.upower.enable = lib.mkDefault true;
      services.power-profiles-daemon.enable = lib.mkDefault true;
      services.pipewire = {
        enable = lib.mkDefault true;
        alsa.enable = lib.mkDefault true;
        pulse.enable = lib.mkDefault true;
      };
      security.polkit.enable = lib.mkDefault true;
      security.rtkit.enable = lib.mkDefault true;

      xdg.portal = {
        enable = true;
        extraPortals = [
          cfg.package
          pkgs.xdg-desktop-portal-gtk
        ];
        # Let the package provide only the Sinty-specific routing
        # policy. mkDefault composes this with another DE's package-owned
        # portal config instead of replacing it.
        configPackages = lib.mkDefault [ cfg.package ];
      };

      # Auto-enable accounts-daemon when the greeter is on so this works out of the box (still overridable).
      services.accounts-daemon.enable = lib.mkIf gcfg.enable (lib.mkDefault true);

      services.greetd = lib.mkIf gcfg.enable {
        enable = true;
        settings = {
          terminal.vt = 1;
          default_session = {
            command = "${start-greeter}";
            user = gcfg.user;
          };
        };
      };

      # NixOS greetd creates `users.users.greeter` with isSystemUser=true and
      # adds it to video+input but not render.
      users.users.greeter = lib.mkIf (gcfg.enable && gcfg.user == "greeter") {
        extraGroups = lib.mkAfter [ "render" ];
      };

      assertions = [
        {
          assertion = !(lib.elem "files" excludedApplicationIds);
          message = ''
            programs.sinty-desktop.excludePackages cannot contain
            sinty-files: the Sinty portal advertises FileChooser
            and delegates that interface to the Files application.
          '';
        }
        {
          assertion = usingDefaultPackage || cfg.excludePackages == [ ];
          message = ''
            programs.sinty-desktop.excludePackages is only supported
            with the Sinty desktop package provided by this flake.
            Custom packages are monolithic and cannot have bundled
            applications removed safely.
          '';
        }
        {
          assertion =
            !(
              gcfg.enable
              && (
                (config.services.displayManager.gdm.enable or false)
                || (config.services.displayManager.sddm.enable or false)
                || (config.services.xserver.displayManager.lightdm.enable or false)
              )
            );
          message = ''
            programs.sinty-desktop.greeter launches its greeter through greetd,
            which must own VT 1. Disable your current display manager
            (services.displayManager.{gdm,sddm,lightdm}.enable = false)
            before enabling the greeter.
          '';
        }
      ];
    })
  ];
}
