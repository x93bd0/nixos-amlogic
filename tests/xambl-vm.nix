{ testers }:
testers.runNixOSTest {
  name = "xambl-space";

  nodes.machine =
    { pkgs, ... }:
    {
      boot.supportedFilesystems = [ "vfat" ];
      environment.systemPackages = [
        pkgs.dosfstools
        pkgs.python3
      ];
    };

  testScript = ''
    machine.succeed(
      "truncate -s 16M /root/boot.img",
      "mkfs.vfat /root/boot.img",
      "mkdir /xambl-boot",
      "mount -o loop /root/boot.img /xambl-boot",
    )

    machine.succeed("XAMBL_BOOT=/xambl-boot PYTHONPATH=${../common/bootloader} python3 ${./test_xambl.py} -v")
  '';
}
