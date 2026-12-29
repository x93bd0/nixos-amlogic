{
  lib,
  ...
}:

{
  hardware.amlogic = {
    enable = lib.mkDefault true;
    kernel.version = lib.mkDefault "coreelec_5_15";

    gpu-aml = {
      enable = lib.mkDefault true;
      drivers = lib.mkDefault [ "bifrost" ];
    };
  };
}
