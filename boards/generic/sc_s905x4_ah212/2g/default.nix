{
  lib,
  ...
}:

{
  imports = [
    ../.
  ];

  hardware.deviceTree = {
    enable = lib.mkDefault true;
    name = lib.mkDefault "sc2_s905x4_2g.dtb";
  };
}
