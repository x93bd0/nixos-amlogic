{
  pkgs,
  ...
}:

{
  languages.nix = {
    enable = true;
    lsp.enable = true;
  };

  git-hooks.hooks = {
    black.enable = true;
    deadnix.enable = true;
    nixfmt.enable = true;

    nixf-diagnose = {
      enable = true;
    };

    statix = {
      enable = true;
      settings = {
        config = toString (
          (pkgs.formats.toml { }).generate "statix.toml" { disabled = [ "repeated_keys" ]; }
        );
        ignore = [
          ".devenv"
        ];
      };
    };

    check-added-large-files.enable = true;
    check-case-conflicts.enable = true;
    check-symlinks.enable = true;

    commitizen.enable = true;
    editorconfig-checker.enable = true;
  };
}
