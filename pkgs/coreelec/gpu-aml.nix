{
  src,
  lib,
  ceBranch,
  drivers,
  ...
}:

let
  mkDriver =
    {
      arch,
      version,
      frontend ? null,
      extraConfig ? { },
    }:
    let
      name = arch + lib.optionalString (frontend != null) "-${frontend}";
    in
    lib.nameValuePair name (
      {
        stdenv,
        kernel,
        kernelModuleMakeFlags,
      }:

      stdenv.mkDerivation {
        pname = "gpu-aml-${name}";
        version = "coreelec-" + (lib.toLower ceBranch) + "-${kernel.modDirVersion}";
        inherit src;

        nativeBuildInputs = kernel.moduleBuildDependencies;
        hardeningDisable = [ "pic" ];

        makeFlags =
          kernelModuleMakeFlags
          ++ [
            "-C"
            "${arch}/${version}/kernel/drivers/gpu/arm"
            "KERNEL_SRC=${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"
            "KCFLAGS=-DCONFIG_MALI_LOW_MEM=0"
          ]
          ++ (lib.mapAttrsToList (k: v: "${k}=${v}") extraConfig);

        installTargets = [ "modules_install" ];
        installFlags = [
          "INSTALL_MOD_PATH=${placeholder "out"}"
          "INSTALL_MOD_DIR=extra"
          "INSTALL_MOD_STRIP=1"
          "DEPMOD=true"
        ];
      }
    );
in
lib.listToAttrs (map mkDriver drivers)
