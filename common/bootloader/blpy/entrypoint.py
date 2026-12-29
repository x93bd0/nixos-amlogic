import argparse
import ctypes
import os
import sys
from pathlib import Path

from .installer import install_bootloader

libc = ctypes.CDLL("libc.so.6")


def entrypoint() -> None:
    parser = argparse.ArgumentParser(
        description="Update <DISTRIBUTION>-related xAMLogic boot files"
    )

    parser.add_argument(
        "bootloader",
        metavar="BOOTLOADER-SCRIPT",
        help="Path to the bootloader script",
        type=Path,
    )

    parser.add_argument(
        "default_config",
        metavar="DEFAULT-CONFIG",
        help="The default <DISTRIBUTION> config to boot",
        type=Path,
    )

    parser.add_argument(
        "-n",
        "--nix",
        metavar="NIX-PATH",
        help="Path to current Nix utilities",
        type=Path,
        required=True,
    )

    parser.add_argument(
        "-d",
        "--distribution",
        metavar="DISTRIBUTION",
        help="The name of the distro to be displayed on the boot menu and while installing",
        type=str,
        default="NixOS",
    )

    parser.add_argument(
        "-t",
        "--timeout",
        metavar="TIMEOUT",
        help="Time to wait before booting the default entry in milliseconds - due to hardware restrictions, any non positive (less or equal than 0) will disable boot entry selection",
        type=int,
    )

    parser.add_argument(
        "-m",
        "--boot",
        metavar="BOOT-MOUNTPOINT",
        help="Path to the partition that holds boot files",
        default="/boot",
        type=Path,
    )

    parser.add_argument(
        "--profile-limit",
        metavar="PROFILE-CONFIGURATION-LIMIT",
        help="Limit configurations per profile",
        default=None,
        type=int,
    )

    parser.add_argument(
        "--boot-headroom",
        metavar="BOOT-HEADROOM-BYTES",
        help="Always leave <BOOT-HEADROOM-BYTES> bytes free",
        default=1024 * 1024 * 1024,
        type=int,
    )

    parser.add_argument(
        "--install-id",
        metavar="INSTALL-ID",
        help="Bootloader Install ID for allowing the onboarder to locate the bootloader's boot partition",
    )

    parser.add_argument("--vendor-boot-args", action="store_true")

    parser.add_argument("--fallback-to-vendor", action="store_true")

    parser.add_argument("--persistent", action="store_true")

    parser.add_argument("--reboot-on-failure", action="store_true")

    parser.add_argument("--image", action="store_true")

    args = parser.parse_args()

    try:
        install_bootloader(args)

    finally:
        # Since fat32 provides little recovery facilities after a crash,
        # it can leave the system in an unbootable state, when a crash/outage
        # happens shortly after an update. To decrease the likelihood of this
        # event sync the efi filesystem after each update.
        rc = libc.syncfs(os.open(f"{args.boot}", os.O_RDONLY))
        if rc != 0:
            print(
                f"could not sync {args.boot}: {os.strerror(rc)}",
                file=sys.stderr,
            )
