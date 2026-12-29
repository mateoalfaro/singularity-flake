{
  pkgs,
  src,
  tools,
  loginui,
}:
let
  inherit (pkgs) lib;
  inherit (tools) toolkit;
  cpu = pkgs.stdenv.hostPlatform.parsed.cpu.name;
  components = builtins.fromJSON (
    builtins.readFile "${src}/subprojects/packaging/build/components.json"
  );
  component =
    name:
    lib.findFirst (item: item.name == name) (throw "Missing upstream component ${name}") components;
  source =
    item:
    if item.name == "singularity-desktop-data" then
      src
    else
      "${src}/subprojects/${if item.name == "singularity-splash" then item.name else item.repo}";

  # Build each binary and plugin separately. All consumers must use the same
  # package digests as the shared libraries, including path dependencies.
  buildMember =
    item: member:
    let
      session = item.name == "singularity-session";
      library = lib.hasSuffix ".so" member.output;
    in
    pkgs.stdenv.mkDerivation {
      pname = "${item.name}-${member.output}";
      version = "unstable-${src.shortRev or "local"}";
      src = source item;
      nativeBuildInputs = tools.nativeBuildInputs;
      # New Wayland headers append "warp" to wl_pointer_listener. The older
      # positional initializer in sinty.wayland safely zeroes this field.
      env =
        lib.optionalAttrs
          (lib.elem member.output [
            "singularity-nearby"
            "singularity-sharing"
            "singularity-desktop"
            "xdg-desktop-portal-singularity"
          ])
          {
            NIX_CFLAGS_COMPILE = "-Wno-error=missing-field-initializers";
          }
        // lib.optionalAttrs (member.output == "singularity-edit") {
          # The bundled Tree-sitter Unicode headers include one another as unicode/*.
          NIX_CFLAGS_COMPILE = "-I${source item}/vendor/tree-sitter/lib/src -I${source item}/vendor/tree-sitter/lib/include";
        };
      buildInputs = lib.optionals (!session) (
        tools.libraries
        ++ [
          toolkit
          pkgs.pam
        ]
      );
      dontConfigure = true;
      buildPhase = tools.setup + ''
        ${lib.optionalString (!session) ''
          python3 ${toolkit}/toolkit/libsinty/scripts/link-toolkit.py ${toolkit}/toolkit .
        ''}
        ${lib.optionalString (item.name == "singularity-session") ''
          # Do not export process-local library and schema paths to other desktops.
          sed -i '/settings.Set("GSETTINGS_SCHEMA_DIR"/d' src/{desktop,greeter}.fn
          substituteInPlace src/common.fn \
            --replace-fail 'if layout.Prefix == "/usr" return' \
              'if layout.Prefix == "/usr" || text.StartsWith(layout.Prefix, "/nix/store/") return'
          substituteInPlace src/desktop.fn \
            --replace-fail 'GTK_USE_PORTAL QT_QPA_PLATFORM " +' 'XDG_DATA_DIRS " +' \
            --replace-fail '"QT_QPA_PLATFORMTHEME GSETTINGS_SCHEMA_DIR XDG_DATA_DIRS XDG_CONFIG_DIRS " +' '"XDG_CONFIG_DIRS " +' \
            --replace-fail '"GI_TYPELIB_PATH PATH LD_LIBRARY_PATH"' '"PATH"'
        ''}
        cd ${lib.escapeShellArg member.folder}
        foundationc package resolve .
        mkdir -p "$out"
        target=(--backend forge --triple ${cpu}-unknown-linux-gnu --sysroot / --cc "$FOUNDATION_C_COMPILER" ${
          lib.optionalString (!session) "--library-path ${toolkit}/lib"
        })
        ${
          if library then
            ''
              foundationc build-library . -o "$TMPDIR/bundle" --kind shared --abi fn "''${target[@]}"
              find "$TMPDIR/bundle/lib" -type f -name '*.so*' ! -name 'libfoundation-runtime*' -print0 \
                | xargs -0 -r -I{} cp {} "$out/${member.output}"
            ''
          else
            ''
              foundationc build . -o "$out/${member.output}" "''${target[@]}"
            ''
        }
        test -s "$out/${member.output}"
        ${lib.optionalString session ''
          foundationc test . "''${target[@]}"
        ''}
      '';
      dontInstall = true;
    };
  build =
    name:
    let
      item = component name;
      members = map (m: m // { binary = buildMember item m; }) (item.members or [ ]);
      options = builtins.filter (o: !lib.hasPrefix "-Dpam_dir=" o && o != "-Dlogin-screen=true") (
        item.options or [ ]
      );
    in
    pkgs.stdenv.mkDerivation {
      pname = name;
      version = "unstable-${src.shortRev or "local"}";
      src = source item;
      nativeBuildInputs = with pkgs; [
        pkg-config
        meson
        ninja
        gettext
        wayland-scanner
        python3
        glib.dev
        sassc
        desktop-file-utils
        tools.iride
      ];
      buildInputs =
        with pkgs;
        [
          tools.systemCore
          glib
          wayland
          wayland-protocols
          libxkbcommon
          gdk-pixbuf
          json-glib
          fontconfig
          pam
          libpng
          cairo
          pango
        ]
        ++ lib.optional (lib.elem name [
          "singularity-shell"
          "singularity-greeter"
          "singularity-splash"
        ]) loginui;
      patches = lib.optional (
        name == "singularity-greeter"
      ) ../../patches/singularity-greeter-session-wrapper.patch;
      postPatch =
        lib.optionalString (name == "singularity-session") ''
          substituteInPlace meson.build --replace-fail "dependency('systemd', required: false)" "disabler()"
        ''
        + lib.optionalString (name == "singularity-shell") ''
          # /proc records the actual executable behind Nix's multicall sleep.
          substituteInPlace native/tests/crash_handler_test.sh \
            --replace-fail 'Executable=.*sleep' "Executable=$(readlink -f "$(command -v sleep)")"
          substituteInPlace native/lockscreen/meson.build --replace-fail "'/etc/pam.d'" "get_option('prefix') / 'etc/pam.d'"
        '';
      preConfigure = ''
        export HOME="$TMPDIR" FONTCONFIG_FILE="${
          pkgs.makeFontsConf { fontDirectories = [ pkgs.dejavu_fonts ]; }
        }"
        ${lib.optionalString (builtins.elem "-Diride=enabled" options) ''
          # Iride renders SVGs through GTK, which needs a display even for
          # offscreen snapshots. Broadway stays inside the build sandbox.
          export GDK_BACKEND=broadway BROADWAY_DISPLAY=:5 XDG_RUNTIME_DIR="$TMPDIR/runtime"
          mkdir -m700 "$XDG_RUNTIME_DIR"
          ${pkgs.gtk4}/bin/gtk4-broadwayd :5 &
          broadway=$!
          trap 'kill "$broadway" || true' EXIT
        ''}
        mkdir -p "$TMPDIR/programs"
        ${lib.concatMapStringsSep "\n" (m: ''
          cp ${m.binary}/${m.output} "$TMPDIR/programs/"
          ${lib.optionalString (m ? install) ''
            install -Dm755 "${m.binary}/${m.output}" "$out/${lib.removePrefix "usr/" m.install}"
          ''}
          ${lib.optionalString (m ? option) ''
            mesonFlagsArray+=("-D${m.option}=$TMPDIR/programs/${m.output}")
          ''}
        '') members}
        ${lib.optionalString (item ? folder_option) ''
          mesonFlagsArray+=("-D${item.folder_option}=$TMPDIR/programs")
        ''}
      '';
      mesonFlags = [
        "-Dauto_features=auto"
        "--libexecdir=libexec"
      ]
      ++ options;
      doCheck = true;
    };
in
{
  inherit build components;
}
