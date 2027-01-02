{ pkgs, src }:
let
  inherit (pkgs.stdenv.hostPlatform) system;
  cpu = pkgs.stdenv.hostPlatform.parsed.cpu.name;
  bootstrap = pkgs.stdenv.mkDerivation rec {
    pname = "foundation-sdk";
    version = "1.7.5";
    src = pkgs.fetchurl {
      url = "https://github.com/mirkobrombin/foundation-lang/releases/download/v${version}/foundation-${version}-linux-${cpu}.tar.gz";
      sha256 =
        {
          x86_64-linux = "290184f417b1d93678af1f51617ebe4e6815c9da0fe615a6e150dcf697a3e57a";
          aarch64-linux = "45d08e05138ab539ccef8fcf0faf1bf1b66ef082807b3b15836ac6007b0ecad8";
        }
        .${system};
    };
    nativeBuildInputs = [ pkgs.autoPatchelfHook ];
    buildInputs = [
      pkgs.stdenv.cc.cc.lib
      pkgs.zlib
    ];
    runtimeDependencies = [ pkgs.openssl.out ];
    dontStrip = true;
    installPhase = ''
      mkdir -p "$out"
      cp -r . "$out"
    '';
  };

  llvm = pkgs.llvmPackages_21;
  # Match upstream's compiler bootstrap. The desktop uses Forge on both platforms.
  compilerBackend = if pkgs.stdenv.hostPlatform.isx86_64 then "forge" else "c";
  sdk = llvm.stdenv.mkDerivation {
    pname = "foundation-sdk";
    version = "1.7.6";
    src = pkgs.fetchFromGitHub {
      owner = "mirkobrombin";
      repo = "foundation-lang";
      # Pin the commit behind v1.7.6 because the tag has moved.
      rev = "876aac807de8d147e731e414fddbd3edfdc2e2c9";
      hash = "sha256-w3VLm9dIYvaj+WGIdof8lgT2ajsALZcnVWcIwe8dJSc=";
    };
    nativeBuildInputs = [
      pkgs.cmake
      pkgs.ninja
      llvm.llvm.dev
      llvm.clang
    ];
    buildInputs = with pkgs; [
      zlib
      zstd
      libxml2
      libffi
      ncurses
    ];
    cmakeFlags = [
      "-DFOUNDATION_BOOTSTRAP_COMPILER=${bootstrap}/bin/foundationc"
      "-DFOUNDATION_COMPILER_BACKEND=${compilerBackend}"
      "-DFOUNDATION_SELFHOST_CLANG=${llvm.clang}/bin/clang"
      "-DFOUNDATION_WARNINGS_AS_ERRORS=OFF"
      "-DLLVM_DIR=${llvm.llvm.dev}/lib/cmake/llvm"
      "-DBUILD_TESTING=OFF"
    ];
    preConfigure = ''export HOME="$TMPDIR"'';
    ninjaFlags = [ "foundation_selfhost_bootstrap" ];
    # Install just the compiler and runtime needed to build the desktop.
    installPhase = ''
      runHook preInstall
      mkdir -p "$out"/{bin,libexec/foundation,runtime}
      cp foundationc "$out/bin/"
      ln -s foundationc "$out/bin/foundationc-selfhost"
      cp libexec/foundation/foundation-llvm.so "$out/libexec/foundation/"
      cp -r ../foundation ../std "$out/"
      cp -r ../runtime/{src,include,js,local} runtime/{native,bitcode} "$out/runtime/"
      runHook postInstall
    '';
    dontStrip = true;
  };

  registry =
    pkgs.runCommand "singularity-foundation-registry"
      {
        nativeBuildInputs = [
          bootstrap
          pkgs.cacert
          pkgs.gitMinimal
          pkgs.curl
        ];
        outputHashMode = "recursive";
        outputHashAlgo = "sha256";
        outputHash = "sha256-RQN0HBk8aZ/kksKG30jkyRLQbahQrO/9rE6lglNcQpc=";
      }
      ''
        export HOME="$TMPDIR" FOUNDATION_HOME="$TMPDIR/cache"
        export SSL_CERT_FILE="${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
        mkdir -p "$out"
        find ${src}/subprojects -name foundation.lock -exec awk \
          '$1 == "package" && $5 == "registry" { print $2, $3, $4 }' {} + | sort -u > packages
        xargs -P 6 -n 3 bash -ec '
          dir="$out/$1/$2"
          mkdir -p "$out/$1"
          foundation registry download "$1" "$2" -o "$dir"
          test "$(foundationc package digest "$dir")" = "$3"
        ' fetch < packages
      '';
in
{
  inherit sdk registry;
}
