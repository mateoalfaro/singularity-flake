{
  pkgs,
  nixpkgs,
  inputs,
  applicationIds,
}:
let
  inherit (pkgs) lib;
  src = inputs.singularity-desktop-src;
  version = "unstable-${src.shortRev or "local"}";
  foundation = import ./foundation.nix { inherit pkgs src; };
  components = lib.importJSON "${src}/subprojects/packaging/build/components.json";
  component =
    name:
    lib.findFirst (item: item.name == name) (throw "Missing upstream component ${name}") components;
  tools = import ./toolkit.nix (
    {
      inherit pkgs src;
      manifest = component "singularity-toolkit";
    }
    // foundation
  );
  native = import ./native.nix { inherit pkgs src; };
  compositor = import ./labwc.nix {
    inherit pkgs nixpkgs version;
    src = "${src}/subprojects/labwc";
  };
  inherit
    (import ./components.nix {
      inherit
        pkgs
        src
        tools
        component
        ;
      inherit (native) loginui;
    })
    build
    ;

  systemComponents = map (c: build c.name) (
    lib.filter (
      # The standalone hostname, locale and time daemons are Void-only.
      # NixOS provides these services through systemd.
      c:
      !(c ? tier)
      && (c.kind or "application") == "application"
      && !(lib.elem c.name [
        "singularity-loginui"
        "sinty-hostname"
        "sinty-locale"
        "sinty-timedate"
      ])
    ) components
  );
  meta = {
    description = "Sinty Desktop for Wayland, built with Foundation";
    homepage = "https://github.com/singularityos-lab/singularity-desktop";
    license = lib.licenses.gpl3Plus;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    mainProgram = "sinty-desktop";
  };
  databases = ''
    schemas="$out/share/glib-2.0/schemas"
    mkdir -p "$schemas"
    for schema in "$out"/share/gsettings-schemas/*/glib-2.0/schemas/*.gschema.xml; do
      [ -f "$schema" ] || continue
      ln -sf "$schema" "$schemas/"
    done
    rm -f "$schemas/gschemas.compiled"
    ${pkgs.glib.dev}/bin/glib-compile-schemas --strict "$schemas"
    if [ -d "$out/share/applications" ]; then
      rm -f "$out/share/applications/mimeinfo.cache"
      ${pkgs.desktop-file-utils}/bin/update-desktop-database "$out/share/applications"
    fi
  '';
  # GLib falls back to these directories when XDG_DATA_DIRS is unset.
  # Preserve that fallback when prepending the package's data on non-NixOS hosts.
  dataDefaults = "--set-default XDG_DATA_DIRS /usr/local/share:/usr/share";
  # Libraries loaded with dlopen are invisible to the linker's dependency scan.
  mediaLibraries = with pkgs; [
    gst_all_1.gstreamer
    gst_all_1.gst-plugins-base
    poppler
    cairo
    enchant
    zbar
    libheif
    libraw
  ];
  mediaPlugins = with pkgs.gst_all_1; [
    gstreamer
    gst-plugins-base
    gst-plugins-good
    gst-libav
  ];
  mediaArgs = ''
    --prefix GST_PLUGIN_PATH_1_0 : "${lib.makeSearchPath "lib/gstreamer-1.0" mediaPlugins}"
  '';
  # Upstream components still call the singularity-* commands. Link the new
  # names after wrapping so both entry points get the same environment.
  sintyCommands = ''
    for command in "$out"/bin/singularity-*; do
      ln -s "$(basename "$command")" "$out/bin/sinty-''${command##*/singularity-}"
    done
  '';
  core = pkgs.symlinkJoin {
    name = "sinty-desktop-core-${version}";
    inherit meta;
    paths = systemComponents ++ [
      compositor
      native.gestures
      native.plugins
      native.speech
    ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    passthru = {
      # Keep saved session selections and upstream portal routing intact.
      providedSessions = [ "singularity-desktop" ];
      labwcPackage = compositor;
    };
    postBuild = ''
      # Foundation resolves helpers relative to /proc/self/exe. The session,
      # shell and portal need the combined prefix, even when started by D-Bus.
      for binary in bin/singularity-session bin/singularity-desktop libexec/xdg-desktop-portal-singularity; do
        real=$(readlink -f "$out/$binary")
        cp --remove-destination "$real" "$out/$binary"
      done
      # The injected service needs these commands even before session activation.
      rm "$out/share/dbus-1/services/dev.sinty.Speech1.service"
      makeWrapper ${native.speech}/libexec/sinty-speechd "$out/libexec/singularity-speech" \
        --prefix PATH : "${
          lib.makeBinPath [
            pkgs.espeak-ng
            pkgs.pipewire
          ]
        }"
      substitute ${native.speech}/share/dbus-1/services/dev.sinty.Speech1.service \
        "$out/share/dbus-1/services/dev.sinty.Speech1.service" \
        --replace-fail "${native.speech}/libexec/sinty-speechd" "$out/libexec/singularity-speech"
      ln -s sinty-compositor "$out/bin/labwc"
      ln -s ../bin/singularity-desktop "$out/libexec/singularity-wallpaper-import"
      ln -s ${pkgs.hyprpicker}/bin/hyprpicker "$out/libexec/hyprpicker"
      for tool in singularity-polkit-agent singularity-polkit-auth-helper; do
        ln -s "../libexec/$tool" "$out/bin/$tool"
      done
      for folder in ${tools.toolkit}/share/*; do
        mkdir -p "$out/share/$(basename "$folder")"
        cp -rs "$folder/." "$out/share/$(basename "$folder")/"
      done
      rm "$out/share/singularity/session.conf"
      echo "libexecdir=$out/libexec" > "$out/share/singularity/session.conf"
      mv "$out/bin/singularity-session" "$out/bin/.singularity-session"
      runtime=(
        ${dataDefaults}
        --prefix XDG_DATA_DIRS : "$out/share"
        --suffix PATH : "${
          lib.makeBinPath (
            with pkgs;
            [
              bash
              coreutils
              dbus
              glib
              libnotify
              networkmanager
              procps
              systemd
              wl-clipboard
              xsettingsd
              xdg-user-dirs
              xwayland
              espeak-ng
            ]
          )
        }"
      )
      makeWrapper "$out/bin/.singularity-session" "$out/bin/singularity-session" "''${runtime[@]}"
      for entry in labwc-session:compositor desktop-session:desktop shortcut:shortcut; do
        alias="$out/bin/singularity-''${entry%:*}"
        rm "$alias"
        makeWrapper "$out/bin/.singularity-session" "$alias" --add-flags "''${entry#*:}" "''${runtime[@]}"
      done
      # Keep dlopen paths local to the shell instead of exporting them to
      # every application it starts.
      chmod u+w "$out/bin/singularity-desktop"
      ${pkgs.patchelf}/bin/patchelf --add-rpath "${lib.makeLibraryPath mediaLibraries}" "$out/bin/singularity-desktop"
      media=(${mediaArgs})
      wrapProgram "$out/bin/singularity-desktop" "''${runtime[@]}" "''${media[@]}"
      wrapProgram "$out/libexec/xdg-desktop-portal-singularity" "''${runtime[@]}"

      ${sintyCommands}
      rm "$out/share/wayland-sessions/singularity.desktop"
      cat > "$out/share/wayland-sessions/singularity-desktop.desktop" <<EOF_SESSION
      [Desktop Entry]
      Name=Sinty Desktop
      Exec=$out/bin/sinty-labwc-session
      DesktopNames=Singularity
      Type=Application
      EOF_SESSION
      for service in singularity-polkit-agent xdg-desktop-portal-singularity; do
        unit="$out/share/systemd/user/$service.service"
        sed -i "s|^ExecStart=.*|ExecStart=$out/libexec/$service|" "$unit"
      done
      portal="$out/share/dbus-1/services/org.freedesktop.impl.portal.desktop.singularity.service"
      rm -f "$portal"
      cat > "$portal" <<EOF_PORTAL
      [D-BUS Service]
      Name=org.freedesktop.impl.portal.desktop.singularity
      Exec=$out/libexec/xdg-desktop-portal-singularity
      SystemdService=xdg-desktop-portal-singularity.service
      EOF_PORTAL
      ${databases}
    '';
  };
  providers = with pkgs; {
    files = [
      libarchive
      unzip
      gnutar
      zip
    ];
    git = [ git ];
    store = [ flatpak ];
    write = [
      bash
      zip
      coreutils
    ];
    music = [ librespot ];
  };
  applications = lib.genAttrs (map (id: "sinty-${id}") applicationIds) (
    packageName:
    let
      id = lib.removePrefix "sinty-" packageName;
      name = "singularity-${id}";
      unwrapped = build name;
      commands = providers.${id} or [ ];
      usesMedia = lib.elem id [
        "files"
        "leafs"
        "music"
        "photos"
        "videos"
        "write"
      ];
    in
    pkgs.symlinkJoin {
      name = "${packageName}-${version}";
      paths = [ unwrapped ];
      nativeBuildInputs = [ pkgs.makeWrapper ];
      passthru = {
        sintyAppId = id;
        singularityAppId = id;
      };
      meta = meta // {
        mainProgram = packageName;
        description = "${packageName} from Sinty Desktop";
      };
      postBuild = ''
        ${databases}
        args=(
          ${dataDefaults}
          --prefix XDG_DATA_DIRS : "$out/share:${tools.toolkit}/share"
          ${lib.optionalString (commands != [ ]) ''--prefix PATH : "${lib.makeBinPath commands}"''}
          ${lib.optionalString usesMedia mediaArgs}
        )
        # The shell searches XDG data directories for plugins from other packages.
        if [ -d "$out/lib/singularity/plugins" ]; then
          mkdir -p "$out/share/singularity/plugins"
          cp -rs "$out/lib/singularity/plugins/." "$out/share/singularity/plugins/"
        fi
        # The loader checks beside each manifest before the system libdirs.
        for kind in cards widgets; do
          for module in "$out/lib/singularity/$kind/"*.so; do
            [ -f "$module" ] || continue
            ln -s "$module" "$out/share/singularity/$kind/"
          done
        done
        ${lib.optionalString usesMedia ''
          exe="$out/bin/${name}"
          real=$(readlink -f "$exe")
          cp --remove-destination "$real" "$exe"
          chmod u+w "$exe"
          ${pkgs.patchelf}/bin/patchelf --add-rpath "${lib.makeLibraryPath mediaLibraries}" "$exe"
        ''}
        wrapProgram "$out/bin/${name}" "''${args[@]}"
        ${lib.optionalString (id == "store") ''
          wrapProgram "$out/bin/singularity-store-updates" "''${args[@]}"
        ''}
        ${sintyCommands}
        # D-Bus activation needs the same environment as desktop launchers.
        for service in "$out/share/dbus-1/services/"*.service; do
          [ -f "$service" ] || continue
          sed -i "s|^Exec=${unwrapped}/bin/|Exec=$out/bin/|" "$service"
        done
      '';
    }
  );
  legacyNames = lib.mapAttrs' (
    name: package: lib.nameValuePair "singularity-${lib.removePrefix "sinty-" name}" package
  );
  desktop = pkgs.symlinkJoin {
    name = "sinty-desktop-${version}";
    inherit meta;
    paths = [ core ] ++ lib.attrValues applications;
    passthru = core.passthru // {
      # Preserve the original application map for callers enumerating its values.
      applications = legacyNames applications;
      sintyApplications = applications;
    };
    postBuild = ''
      ${databases}
      wrapProgram "$out/bin/singularity-desktop" ${dataDefaults} --prefix PATH : "$out/bin" --prefix XDG_DATA_DIRS : "$out/share"
      # symlinkJoin points at the core package. Use the aggregate wrapper here.
      ln -sfn singularity-desktop "$out/bin/sinty-desktop"
    '';
    nativeBuildInputs = [ pkgs.makeWrapper ];
  };
  packages = applications // {
    sinty-desktop-core = core;
    sinty-desktop = desktop;
  };
in
packages // legacyNames packages // { default = desktop; }
