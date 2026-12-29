{
  lib,
  ...
}:

{
  imports = [
    ../..
    ../../../common/soc/s905x4
  ];

  boot.loader.xambl = {
    enable = lib.mkDefault true;
    headroom = lib.mkDefault (16 * 1024 * 1024);
  };
}
