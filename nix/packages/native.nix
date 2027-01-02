{ pkgs, src }:
let
  gestureRuntime = import ./gesture-runtime.nix { inherit pkgs; };
in
{
  loginui = pkgs.stdenv.mkDerivation {
    pname = "singularity-loginui";
    version = "0.1.0";
    src = "${src}/subprojects/singularity-loginui";
    nativeBuildInputs = with pkgs; [
      meson
      ninja
      pkg-config
    ];
    buildInputs = with pkgs; [
      cairo
      pango
      gdk-pixbuf
      glib
      wayland
      libxkbcommon
    ];
    postPatch = ''
      substituteInPlace src/image.c --replace-fail \
        /opt/local/share/backgrounds/singularity/default.png \
        "${
          builtins.path {
            path = "${src}/subprojects/singularity-wallpapers/default.png";
            name = "singularity-wallpaper.png";
          }
        }"
    '';
    doCheck = true;
  };
  # The shell and Files embed the plugins but discover them via these manifests.
  plugins = pkgs.runCommand "singularity-plugins" { } ''
    cd ${src}/subprojects/singularity-plugins
    STAGE="$TMPDIR" sh -eu ${src}/subprojects/packaging/build/recipes/singularity-plugins.sh
    mv "$TMPDIR/usr" "$out"
  '';
  gestures = pkgs.stdenv.mkDerivation {
    pname = "singularity-gestures";
    version = "0.1.0";
    src = "${src}/subprojects/singularity-gestures";
    nativeBuildInputs = with pkgs; [
      meson
      ninja
      pkg-config
      wayland-scanner
    ];
    buildInputs = with pkgs; [
      cairo
      pango
      glib
      wayland
      wayland-protocols
      libxkbcommon
      gst_all_1.gstreamer
      gst_all_1.gst-plugins-base
    ];
    mesonFlags = [ "-Dlab=false" ];
    postPatch = ''
      cp -r ${gestureRuntime}/. runtime/
    '';
    doCheck = true;
    preCheck = ''
      # MediaPipe's tcmalloc needs the CPU topology missing in the sandbox.
      cc -shared -fPIC -o shim.so ${./tcmalloc-sys-shim.c} -ldl
      echo "0-$(($(nproc) - 1))" > tcmalloc-sys-cpu-possible
      export LD_PRELOAD="$PWD/shim.so"
      export LD_LIBRARY_PATH="${pkgs.libglvnd}/lib"
    '';
    postCheck = "unset LD_PRELOAD LD_LIBRARY_PATH";
  };
  speech = pkgs.buildGoModule {
    pname = "sinty-speechd";
    version = "unstable-${src.shortRev or "local"}";
    src = "${src}/subprojects/sinty-speechd";
    vendorHash = "sha256-NzMd4nCycgpNRFxdnWADTKzf5rMETJAZ38An4Ij2nVY=";
    env.CGO_ENABLED = 0;
    postInstall = ''
      mkdir -p "$out/libexec/sinty-speech" "$out/share/dbus-1/services"
      mv "$out/bin/sinty-speechd" "$out/libexec/"
      ln -s ../sinty-speechd "$out/libexec/sinty-speech/speech-dispatcher"
      substitute packaging/dev.sinty.Speech1.service "$out/share/dbus-1/services/dev.sinty.Speech1.service" \
        --replace-fail /usr/libexec "$out/libexec"
    '';
  };
}
