let
  _rec = inp: act: builtins.mapAttrs (_: v: if builtins.isAttrs v then _rec v act else act v) inp;
in
rec {
  boards = {
    generic = {
      sc2_s905x4_ah212 = {
        "2g" = ./boards/generic/sc_s905x4_ah212/2g;
        "4g" = ./boards/generic/sc_s905x4_ah212/4g;
      };
    };
  };

  images = _rec boards (
    module:
    {
      config,
      lib,
      modulesPath,
      ...
    }:
    {
      imports = [
        "${modulesPath}/profiles/minimal.nix"
        "${modulesPath}/installer/sd-card/sd-image.nix"
        module
      ];

      # TODO: Enable builds for non aarch64 targets
      nixpkgs.hostPlatform = "aarch64-linux";

      boot.initrd.allowMissingModules = true;
      boot.loader.efi.efiSysMountPoint = "/boot/firmware";
      fileSystems."/boot/firmware".options = lib.mkForce [ "nofail" ];

      hardware.enableAllHardware = lib.mkForce false;
      sdImage = {
        firmwareSize = lib.mkDefault 512;
        populateFirmwareCommands = ''
          ${config.system.build.installBootLoader} \
            ${config.system.build.toplevel} \
            --boot "$PWD/firmware" \
            --boot-headroom 0 \
            --image
        '';
        populateRootCommands = "";
      };
    }
  );

  installer-images = _rec images (
    module: { modulesPath, ... }: {
      imports = [
        "${modulesPath}/profiles/installation-device.nix"
        module
      ];
    }
  );
}
