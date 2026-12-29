{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (lib)
    escapeShellArg
    mkEnableOption
    mkOption
    types
    ;

  arch = pkgs.stdenv.hostPlatform.linuxArch;
  cfg = config.boot.loader.xambl;
  efi = config.boot.loader.efi;

  replaceVars =
    scr:
    pkgs.substitute {
      src = scr;
      substitutions = lib.concatLists (
        lib.mapAttrsToList (name: value: [
          "--replace-quiet"
          "#__${name}__#"
          value
        ]) cfg.hooks
      );
    };

  builtScripts = pkgs.runCommand "bootloader-scripts" { nativeBuildInputs = [ pkgs.ubootTools ]; } ''
    mkdir $out
    mkimage -A ${arch} -T script -C none -d ${replaceVars ./onboarder.scr} $out/onboarder.img
    mkimage -A ${arch} -T script -C none -d ${replaceVars ./loader.scr} $out/loader.img
  '';

  installer = pkgs.runCommand "xambl-installer" { } ''
    mkdir $out
    cp -r ${./blpy} $out/blpy
    cp ${./install.py} $out/install.py
  '';

  bootBuilder = pkgs.writeShellScript "install-xambl" ''
    set -euo pipefail
    exec ${lib.getExe pkgs.python3} ${installer}/install.py \
      --nix ${escapeShellArg config.nix.package.out} \
      --distribution ${escapeShellArg config.system.nixos.distroName} \
      --timeout ${escapeShellArg cfg.timeout} \
      --boot ${escapeShellArg efi.efiSysMountPoint} \
      --boot-headroom ${escapeShellArg cfg.headroom} \
      --install-id ${escapeShellArg cfg.installId} \
      ${
        lib.optionalString (
          cfg.configurationLimit != null
        ) "--profile-limit ${escapeShellArg cfg.configurationLimit}"
      } \
      ${lib.optionalString cfg.persistent "--persistent"} \
      ${lib.optionalString cfg.fallbackToVendorBoot "--fallback-to-vendor"} \
      ${lib.optionalString cfg.enableVendorBootArgs "--vendor-boot-args"} \
      ${lib.optionalString cfg.rebootOnFailure "--reboot-on-failure"} \
      ${builtScripts} \
      "$@"
  '';

  mkFlag =
    desc:
    mkOption {
      type = types.bool;
      default = false;
      description = desc;
    };

  mkInvFlag = desc: (mkFlag desc) // { default = true; };

  persistentDisclaimer = ''

    Note that this option does not take effect if
    `boot.loader.xambl.persistent` is false or if it's the first boot,
    as the original u-boot will do it by default.
  '';
in
{
  # meta.maintainers = with lib.maintainers; [ x93bd ];

  options.boot.loader.xambl = {
    enable = mkEnableOption "XAMBootLoader";

    persistent = mkFlag ''
      Whether to replace U-Boot `bootcmd` for allowing reboots without using
      the RESET button.

      Note that it is a potentially destructive action, so, it is disabled
      by default.
    '';

    headroom = mkOption {
      type = types.int;
      default = 1024 * 1024 * 1024;
      description = ''
        A constant space to be left empty on the boot device.
      '';
    };

    configurationLimit = mkOption {
      type = types.nullOr types.int;
      default = 10;
      description = ''
        Maximum number of latest generations in the boot menu.
        Useful to prevent boot partition running out of disk space.

        `null` means no limit i.e. all generations
        that have not been garbage collected yet.
      '';
    };

    timeout = mkOption {
      type = types.int;
      default = 1000;
      description = ''
        Delay boot by at least `(77 bytes / uartBytesPerSecond) * timeout`
        seconds.

        Note that increasing this number will increase the boot partition size
        by `48 KiB` with a timeout of `10000` (roughly 0.8385 seconds in
        theory) and by 5.8MiB with a timeout of `100000` (roughly 8.385 seconds
        in theory).

        This is due to the lack of a working `sleep` command.
      '';
    };

    fallbackToVendorBoot = mkInvFlag (
      ''
        Fallback to vendor boot automatically if booting into this system
        fails.
      ''
      + persistentDisclaimer
    );

    enableVendorBootArgs = mkInvFlag (
      ''
        By default, vendor U-Boot runs `run storeargs`, which will load their
        default kernel cmdline into `bootargs`.

        Enable this if you want to keep that behaviour.
      ''
      + persistentDisclaimer
    );

    rebootOnFailure = mkFlag (
      ''
        Automatically reboot if none of the boot options (NixOS generations or
        vendor boot) work.

        If this is disabled, the U-Boot console will be opened after failure.
      ''
      + persistentDisclaimer
    );

    installId = mkOption {
      # TODO: limit it to valid FAT filenames
      type = types.str;
      description = ''
        Random ID for identifying the installation. If the default is kept,
        XAMBL won't be able to discern between two different installations of
        itself (e.g. when booting from a SD Card while an USB is connected).
      '';

      default = "non-random-id";
    };

    hooks = mkOption {
      description = ''
        Configure the U-Boot loader and onboarder script without modifying the
        module's source code.
      '';
      default = { };
      type = types.submodule {
        options =
          lib.genAttrs
            [
              "MARKER"
              "PRE_ONBOARDING"
              "INSTALL"
              "PRE_LOADER"
              "POST_LOADER"
              "LOADER_PRELUDE"
              "LOADER_LOAD"
              "LOADER_ERROR"
              "LOADER_PREBOOT"
              "LOADER_POSTBOOT"
            ]
            (
              name:
              mkOption {
                type = types.lines;
                default = "";
                description = "U-Boot commands substituted for `#__${name}__#`.";
              }
            );
      };
    };
  };

  config = lib.mkIf cfg.enable {
    boot = {
      bootspec.extensions."dev.x93bd.xambl.v1" = {
        deviceTree = lib.mkIf config.hardware.deviceTree.enable (
          lib.mkDefault "${config.hardware.deviceTree.package}/${config.hardware.deviceTree.name}"
        );
      };

      loader = {
        grub.enable = lib.mkDefault false;
        xambl.hooks.MARKER = "setenv xambl_marker \"${cfg.installId}\"";
        # TODO
        supportsInitrdSecrets = false;
      };
    };

    system = {
      build.installBootLoader = bootBuilder;
      boot.loader.id = "xambl";

      checks = lib.optional config.hardware.deviceTree.enable (
        pkgs.runCommand "xambl-check-dtb" { } ''
          dtb=${lib.escapeShellArg config.boot.bootspec.extensions."dev.x93bd.xambl.v1".deviceTree}
          if [ ! -f "$dtb" ]; then
            echo "device tree $dtb does not exist" >&2
            exit 1
          fi
          touch "$out"
        ''
      );
    };

    systemd.services.xambl-successful-boot = {
      description = "Removes `<EFI>/xambl/skip/<GEN>` entries after a succesful boot";
      wantedBy = [ "multi-user.target" ];
      requires = [ "boot-complete.target" ];
      after = [ "boot-complete.target" ];
      unitConfig.RequiresMountsFor = efi.efiSysMountPoint;
      serviceConfig.Type = "oneshot";

      script = ''
        entry=
        read -ra args < /proc/cmdline
        for arg in "''${args[@]}"; do
          case $arg in
            xambl.entry=*) entry=''${arg#*=} ;;
          esac
        done

        if [[ -z "$entry" ]]; then
          echo "No xambl.entry on the kernel command line" >&2
          exit 1
        fi

        target="${efi.efiSysMountPoint}/xambl/skip/$entry"
        if [[ -e "$target" ]]; then
          rm "$target"
        else
          echo "Skip marker was already removed."
        fi
      '';
    };

    assertions = [
      {
        assertion = pkgs.stdenv.hostPlatform.isAarch;
        message = "boot.loader.xambl only supports ARM systems";
      }
    ];
  };
}
