{ pkgs, src }:

pkgs.buildGoModule {
  pname = "vetro";
  version = "0-unstable-2026-10-12";
  inherit src;

  vendorHash = "sha256-BKIYil3eWmwqIUf/46LY426uBN7qrVaqWX3YvODj8gc=";

  # Names that already start with "Singularity" are fully-qualified GObject
  # type names; return them unchanged instead of prefixing "Gtk".
  postPatch = ''
    substituteInPlace internal/domain/vetro/utils.go \
      --replace-fail \
        $'\treturn gtkClassPrefix + name' \
        $'\tif strings.HasPrefix(name, "Singularity") {\n\t\treturn name\n\t}\n\treturn gtkClassPrefix + name'
  '';

  meta = {
    description = "Declarative GTK4 UI transpiler";
    homepage = "https://github.com/singularityos-lab/vetro";
    license = pkgs.lib.licenses.mit;
  };
}
