{
  pkgs,
  src,
  sdk,
  registry,
  manifest,
}:
let
  inherit (pkgs) lib;
  cpu = pkgs.stdenv.hostPlatform.parsed.cpu.name;
  setup = ''
    export HOME="$TMPDIR" FOUNDATION_HOME="$TMPDIR/foundation"
    mkdir -p "$FOUNDATION_HOME"
    printf 'format foundation.registries/v1\nregistry foundation %s\n' "${registry}" > "$FOUNDATION_HOME/registries.conf"
    export FOUNDATION_C_COMPILER="$(command -v clang)" FOUNDATION_ARCHIVER="$(command -v ar)"
  '';
  nativeBuildInputs = with pkgs; [
    sdk
    clang
    lld
    python3
    pkg-config
  ];
  systemCore = pkgs.stdenv.mkDerivation {
    pname = "sinty-system-core";
    version = "1.0";
    src = "${src}/subprojects/libsingularity";
    nativeBuildInputs = [ pkgs.zig_0_16 ];
    buildPhase = ''
      export WORK="$TMPDIR" STAGE="$TMPDIR/stage" PRIVATE=/usr/lib
      sed 's/x86_64-linux-gnu/${cpu}-linux-gnu/;s@lib/singularity/lib@lib@' \
        ${src}/subprojects/packaging/build/recipes/singularity-system-core.sh | bash -e
      mv "$STAGE/usr" "$out"
      substituteInPlace "$out/lib/pkgconfig/sinty-system-1.pc" --replace-fail 'prefix=/usr' "prefix=$out"
    '';
    dontInstall = true;
  };
  iride = pkgs.stdenv.mkDerivation {
    pname = "iride";
    version = "0.1.0";
    src = "${src}/subprojects/iride";
    inherit nativeBuildInputs;
    buildInputs = with pkgs; [
      gtk4
      cairo
      gdk-pixbuf
    ];
    postPatch = ''
      patchShebangs iride/foundation-cc.sh
      substituteInPlace Makefile --replace-fail '$(FOUNDATION_BUILD) check' 'foundationc check' \
        --replace-fail ' --compiler "$(FOUNDATION_STAGE0)"' ""
    '';
    preBuild = setup;
    env.NIX_CFLAGS_COMPILE = "-fno-builtin";
    makeFlags = [
      "PREFIX=$(out)"
      "CC=clang"
    ];
    installTargets = [
      "install"
      "install-pixbuf"
    ];
  };
  libraries = with pkgs; [
    systemCore
    iride
    glib
    openssl
    vulkan-loader
    libjpeg_turbo
    libwebp
    libpng
    libtiff
    zlib
    harfbuzz
    freetype
    fontconfig
    libxkbcommon
    wayland
    libxml2
    libpulseaudio
    libpeas2
    systemd
    sqlite
    libgcrypt
    libsodium
    libarchive
    libfido2
    gnutls
    libgphoto2
    gst_all_1.gstreamer
    lcms2
    xz
    nettle
    pipewire
    sane-backends
    libxcb
    zstd
    fuse3
    libepoxy
  ];
  toolkit = pkgs.stdenv.mkDerivation {
    pname = "singularity-toolkit";
    version = "unstable-${src.shortRev or "local"}";
    inherit nativeBuildInputs;
    buildInputs = libraries;
    dontUnpack = true;
    buildPhase = setup + ''
      mkdir -p "$out/lib" "$out/share/sit" "$out/toolkit"
      cp -r ${src}/subprojects/{sit,libsinty,singularity-draw} "$out/toolkit/"
      chmod -R u+w "$out/toolkit"
      cd "$out/toolkit"
      python3 libsinty/scripts/link-toolkit.py . .
      for package in ${lib.escapeShellArgs (map (lib.concatStringsSep "/") manifest.packages)}; do
        echo "Building $package"
        (cd "$package"
         foundationc package resolve .
         foundationc build-library . -o "$TMPDIR/bundle" --kind shared --abi fn \
           --backend forge --triple ${cpu}-unknown-linux-gnu --sysroot / --cc "$FOUNDATION_C_COMPILER" --library-path "$out/lib")
        cp -a "$TMPDIR/bundle/lib/." "$out/lib/"
        rm -rf "$TMPDIR/bundle"
      done
      cp -r sit/foundation/sit/icons "$out/share/sit"
      cp -r libsinty/data "$out/share/singularity"
    '';
    dontInstall = true;
  };
in
{
  inherit
    iride
    systemCore
    toolkit
    setup
    nativeBuildInputs
    libraries
    ;
}
