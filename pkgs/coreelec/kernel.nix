{
  pkgs,
  lib,
  version,
  tag,
  kernel,
  configFile,
  ...
}:

(pkgs.linuxManualConfig {
  pname = "linux-ce";

  inherit version;
  src = kernel;
  configfile = configFile;
  extraMakeFlags = [ "LOCALVERSION=-${tag}" ];
  modDirVersion = "${version}-${tag}";
  allowImportFromDerivation = true;
}).overrideAttrs
  (old: {
    patches = lib.filter (
      p:
      !(
        lib.versionOlder version "5.19" && lib.hasSuffix "randstruct-provide-seed-5.19.patch" (toString p)
      )
    ) (old.patches or [ ]);
  })
