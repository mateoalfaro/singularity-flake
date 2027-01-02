{
  pkgs,
  nixpkgs,
  src,
  version,
}:

let
  # Apply the compositor fork's patches to the same wlroots in both
  # consumers. The Meson fallback would fetch these projects at build time.
  inherit (nixpkgs) lib;
  wrapPatches =
    name:
    let
      wrap = builtins.readFile "${src}/subprojects/${name}.wrap";
      files = lib.findFirst (lib.hasPrefix "diff_files = ") (throw "Missing diff_files in ${name}.wrap") (
        lib.splitString "\n" wrap
      );
    in
    map (file: "${src}/subprojects/packagefiles/${lib.trim file}") (
      lib.splitString "," (lib.removePrefix "diff_files = " files)
    );
  wlroots = pkgs.wlroots_0_20.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ wrapPatches "wlroots";
  });
  scenefx = (pkgs.scenefx.override { wlroots_0_20 = wlroots; }).overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ wrapPatches "scenefx";
  });
in
pkgs.stdenv.mkDerivation {
  pname = "sinty-compositor";
  inherit src version;

  # Newer Meson rejects the nested ternary that selects the per-test
  # source lists; the patch rewrites it with if/elif.
  patches = [ ../../patches/labwc-test-sources.patch ];

  # The fork's gesture test includes config/rcxml.h, which includes cairo and
  # pango headers, but its Meson test dependency list omits both.
  postPatch = ''
    substituteInPlace t/meson.build \
      --replace-fail \
        $'  wlroots,\n]' \
        $'  wlroots,\n  wayland_server,\n  cairo,\n  pangocairo,\n]'
  '';

  # Strict C11 hides clock_gettime and strtok_r without a feature macro.
  env.NIX_CFLAGS_COMPILE = "-D_DEFAULT_SOURCE";

  nativeBuildInputs = with pkgs; [
    meson
    ninja
    pkg-config
    wayland-scanner
    gettext
    scdoc
  ];

  nativeCheckInputs = [ pkgs.cmocka ];

  buildInputs = with pkgs; [
    wlroots
    # SceneFX is the fork's scene-graph renderer (blur/glass). Its
    # meson wrap would require network downloads, which the sandbox
    # forbids; the patched package above exposes the same scenefx-0.5.pc
    # plus the liquid-glass API the fork now calls.
    scenefx
    wayland
    wayland-protocols
    libxkbcommon
    libxcb
    libglvnd
    libxcb-wm
    libxml2
    glib
    cairo
    pango
    libdrm
    libinput
    pixman
    libpng
    lcms2
    librsvg
    libsfdo
    xwayland
  ];

  mesonFlags = [
    "-Dicc=enabled"
    "-Dxwayland=enabled"
    "-Dsystemd-session=disabled"
    "-Dtest=enabled"
  ];

  doCheck = true;

  meta = {
    description = "Singularity fork of labwc (preview / tiling / blur Wayland protocols)";
    homepage = "https://github.com/singularityos-lab/labwc";
    license = lib.licenses.gpl2Plus;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    mainProgram = "sinty-compositor";
  };
}
