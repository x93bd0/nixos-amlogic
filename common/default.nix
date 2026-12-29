{
  config,
  pkgs,
  lib,
  ...
}@args:

let
  inherit (lib) types mkOption mkEnableOption;
  sources = import ../pkgs/coreelec/sources.nix args;
  cfg = config.hardware.amlogic;
  kbundle = sources.${cfg.kernel.version};
in
{
  imports = [
    ./bootloader/default.nix
  ];

  options.hardware.amlogic = {
    enable = mkEnableOption "AMLogic hardware support";

    kernel.version = mkOption {
      type = types.nullOr (types.enum (lib.attrNames sources));
      default = null;
    };

    kernel.package = mkOption {
      type = types.package;
    };

    gpu-aml = {
      enable = mkEnableOption "gpu-aml kernel module";

      drivers = mkOption {
        type = types.listOf types.str;
        default = [ ];
      };
    };

    wifi-dummy.enable = mkEnableOption "wifi-dummy kernel module for SDIO/PCIe power-cycling";
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      (lib.mkIf (cfg.kernel.version != null) {
        hardware.amlogic.kernel.package = kbundle.kernel;

        boot.kernelPackages = lib.mkDefault (pkgs.linuxPackagesFor cfg.kernel.package);
      })

      (lib.mkIf (cfg.wifi-dummy.enable && cfg.kernel.version != null) {
        boot.kernelModules = [ "wifi_dummy" ];

        boot.extraModulePackages = [
          (kbundle.wifi-dummy config.boot.kernelPackages.callPackage)
        ];
      })

      (lib.mkIf (cfg.gpu-aml.enable && cfg.kernel.version != null) {
        boot.extraModulePackages = map (
          driver: config.boot.kernelPackages.callPackage kbundle.gpu-aml.${driver} { }
        ) cfg.gpu-aml.drivers;
      })
    ]
  );
}
