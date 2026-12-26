{
  pkgs,
  nixpkgs,
  src,
}:

let
  # Apply the compositor fork's patches to the same wlroots in both
  # consumers. The Meson fallback would fetch these projects at build time.
  patch = name: "${src}/subprojects/packagefiles/${name}.patch";
  wlroots = pkgs.wlroots_0_20.overrideAttrs (old: {
    patches =
      (old.patches or [ ])
      ++ map patch [
        "wlroots-six-hotplug"
        "wlroots-wayland-pointer-lock"
        "wlroots-layer-shell-bounds"
      ];
  });
  scenefx = (pkgs.scenefx.override { wlroots_0_20 = wlroots; }).overrideAttrs (old: {
    patches =
      (old.patches or [ ])
      ++ map patch [
        "scenefx-liquid"
        "scenefx-software-sync"
        "scenefx-blur-clip-region"
        "scenefx-offscreen-allocator"
        "scenefx-effects-alloc-once"
        "scenefx-atmosphere"
      ];
  });
in
pkgs.stdenv.mkDerivation {
  pname = "sinty-compositor";
  version = "0-unstable-2026-12-25";

  inherit src;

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
    librsvg
    libsfdo
    xwayland
  ];

  mesonFlags = [
    "-Dxwayland=enabled"
    "-Dsystemd-session=disabled"
    "-Dtest=enabled"
  ];

  doCheck = true;

  meta = {
    description = "Singularity fork of labwc (preview / tiling / blur Wayland protocols)";
    homepage = "https://github.com/singularityos-lab/labwc";
    license = nixpkgs.lib.licenses.gpl2Plus;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    mainProgram = "sinty-compositor";
  };
}
