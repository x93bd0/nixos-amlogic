# nixos-amlogic
NixOS modules, packages and profiles for running the system on AMLogic SBCs.

> [!WARNING]
> This project is in a very early phase of development. Keep a way to recover your device, ideally with a serial console attached, before trying it. Whatever you do with your device and its consequences are up to you.

This is an unofficial project, not affiliated with Amlogic, CoreELEC or the NixOS Foundation.

## Layout
This project is divided into modules (common functionality, opt-ins, etcetera), packages (kernels, drivers and other utilities) and profiles (located in `boards/`; they're [nixos-hardware][nixos-hardware]-like).

It also provides a custom bootloader ([XAMBL](./common/bootloader), a chain-loaded bootloader from the vendor U-Boot)  that boards use by default, which supports NixOS generations, profiles and specialisations.

## Supported boards
| Board Name | Path | Notes |
| - | - | - |
| Generic S905x4 (sc2_s905x4_ah212) | `boards/generic/sc_s905x4_ah212/2g` and `boards/generic/sc_s905x4_ah212/4g` | GPU's not working in any kernel; reference board for the bootloader |

# Installation
## Building an SD image
This works much like installing CoreELEC. The image already contains your configuration, so there is no separate installation step.

Create a configuration.nix, replacing <commit> and <hash>, and importing your board's profile:

```nix
{ ... }:

let
  nixos-amlogic = import (builtins.fetchTarball {
    url = "https://github.com/x93bd0/nixos-amlogic/archive/<commit>.tar.gz";
    sha256 = "<hash>";
  });
in
{
  imports = [
    nixos-amlogic.images.generic.sc2_s905x4_ah212."2g"
  ];

  # Optional: select a different kernel.
  # hardware.amlogic.kernel.version = "coreelec_5_4";

  # Add your users, SSH keys and services here.
}
````

Build it on an aarch64 machine, or on another machine with binfmt emulation enabled:

### Flashing

The image is in result/sd-image/. Replace /dev/sdX with your SD card. This erases the card.

```sh
zstdcat result/sd-image/*.img.zst | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync
```

### First boot
1. Insert the card with the board powered off.
2. Hold the recovery (reset) button while applying power, so the vendor U-Boot runs aml_autoscript.
3. Release the button once XAMBL starts.

Depending on the config, there will be a serial console. For more information about its speeds, check the board's README.

## Kernels
Set hardware.amlogic.kernel.version to one of these:

| Value | Kernel | Notes |
| - | - | - |
| `coreelec_4_9` | 4.9.269 | Unlikely to work with current systemd (UNTESTED) |
| `coreelec_5_4` | 5.4.210 | (UNTESTED) |
| `coreelec_5_15` | 5.15.196 | |
| `coreelec_6_12` | 6.12.69 | Also `coreelec_latest` |

These are vendor kernels maintained by CoreELEC and may lack security fixes. If you want to try mainline, you can disable them by setting `null` as the version.

## Motivation
I couldn't find any port for these boards that combined bootloader support, multiple kernel selection, drivers and a strong NixOS foundation, so I decided to create one.

## License
MIT. See [LICENSE](./LICENSE). Kernels and drivers fetched at build time keep their own licenses.

Thanks to the [CoreELEC Team](https://coreelec.org), whose kernel work this builds on.

[nixos-hardware]: https://github.com/NixOS/nixos-hardware
