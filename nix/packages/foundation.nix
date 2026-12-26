{ pkgs, src }:
let
  inherit (pkgs.stdenv.hostPlatform) system;
  cpu = pkgs.stdenv.hostPlatform.parsed.cpu.name;
  sdk = pkgs.stdenv.mkDerivation rec {
    pname = "foundation-sdk";
    version = "1.7.2";
    src = pkgs.fetchurl {
      url = "https://github.com/mirkobrombin/foundation-lang/releases/download/v${version}/foundation-${version}-linux-${cpu}.tar.gz";
      sha256 =
        {
          x86_64-linux = "015a29c2b918268017fa89a9536eaa708832cc20bb4ff00d9fc690f0dcec2fe2";
          aarch64-linux = "8d136ead836fc14beda12d59d2b6d31a61db4c7c701ecc612efb3f166dbbecab";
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
  registry =
    pkgs.runCommand "singularity-foundation-registry"
      {
        nativeBuildInputs = [
          sdk
          pkgs.cacert
          pkgs.gitMinimal
          pkgs.curl
        ];
        outputHashMode = "recursive";
        outputHashAlgo = "sha256";
        outputHash = "sha256-J2fEYCpBGeKB1ca8pHy1BvEwY5v63RgTYXCuzBgd+ww=";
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
