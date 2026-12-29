import configparser
import hashlib
import json
import os
import shutil
import sys
from argparse import Namespace
from pathlib import Path

from .bootspec import (
    BootSpec,
    SystemIdentifier,
    get_bootspec,
    get_generations,
    get_profiles,
)
from .helpers import atomic_copy


def cleanup(remove: list[Path]):
    for path in remove:
        path.unlink()


def install_bootloader(args: Namespace) -> None:
    bl_path = args.boot / "xambl"

    files = {"kernel": {}, "initrd": {}, "dtb": {}}
    for path in files:
        (bl_path / path).mkdir(parents=True, exist_ok=True)
    (bl_path / "skip").mkdir(parents=True, exist_ok=True)

    default_config = Path(args.default_config)
    default_entry_id: str | None = None

    if args.image:
        spec = json.loads((default_config / "boot.json").read_text())
        found = [(SystemIdentifier(None, 1, None), BootSpec.from_raw(spec))]
    else:
        found = [
            (gen, get_bootspec(gen.profile, gen.generation))
            for profile in (None, *get_profiles())
            for gen in sorted(
                get_generations(args.nix, profile),
                key=lambda g: g.generation,
                reverse=True,
            )[: args.profile_limit]
        ]

    entries = []
    configs = {}

    for gen, bootspec in found:
        if bootspec is None:
            print(
                f"warning: skipping generation {gen.generation} as its"
                "bootspec file can't be processed",
                file=sys.stderr,
            )

            continue

        for name, spec in ((None, bootspec), *bootspec.specialisations.items()):
            is_default = Path(spec.init).parent == default_config
            id = (
                (
                    f"{args.distribution} {gen.generation}"
                    + (f" {gen.profile}" if gen.profile else "")
                    + (f" {name}" if name else "")
                )
                .replace(" ", "_")
                .lower()
            )

            if is_default:
                default_entry_id = id

            if id in configs:
                sys.exit(
                    "error: clashing configuration ids found! can't continue"
                    "without manual intervention - exiting"
                )

            config_files = {}
            good = True

            for spec_attr, fattr in (
                (
                    "kernel",
                    "kernel",
                ),
                (
                    "initrd",
                    "initrd",
                ),
                ("deviceTree", "dtb"),
            ):
                filedb = files[fattr]
                file = getattr(spec, spec_attr)
                if not file:
                    continue

                if not file.exists():
                    good = False
                    print(
                        f"error: given {spec_attr} ({file}) is non-existant on "
                        "the filesystem - skipping entry"
                    )
                    break

                with open(file, "rb") as f:
                    digest = hashlib.file_digest(f, "sha256").hexdigest()

                config_files[fattr] = Path("xambl") / fattr / digest
                if digest not in filedb:
                    filedb[digest] = file

            if not good:
                continue

            configs[id] = {
                "label": f"{args.distribution} {gen.generation}{' [' + gen.profile + ']' if gen.profile else ''}{' (' + name + ')' if name else ''}"[
                    :256
                ],
                "cmdline": f"init={spec.init} " + " ".join(spec.kernelParams),
                **config_files,
            }

            entries.append(id)

    if not configs:
        sys.exit(
            "error: no system generations found in /nix/var/nix/profiles, "
            "refusing to remove all boot loader entries"
        )

    # No sort for now
    # entries.sort()
    configs["menu"] = {
        "timeout": (
            0
            if not args.timeout or args.timeout <= 0
            else " ".join([str(args.timeout - x) for x in range(args.timeout)])
        ),
        "entries": " ".join(entries),
    }

    if default_entry_id:
        configs["menu"]["default"] = default_entry_id

    bootini = configparser.ConfigParser(interpolation=None)
    bootini.read_dict(configs)

    configini = configparser.ConfigParser(interpolation=None)
    yesOrNo = lambda b: "yes" if b else "no"
    configini.read_dict(
        {
            "install": {
                "vendorBootArgs": yesOrNo(args.vendor_boot_args),
                "fallbackToVendorBoot": yesOrNo(args.fallback_to_vendor),
                "persistent": yesOrNo(args.persistent),
                "rebootOnFailure": yesOrNo(args.reboot_on_failure),
            }
        }
    )

    # Load old bootini
    oldbootini = configparser.ConfigParser(interpolation=None)
    if (bl_path / "boot.ini").exists():
        oldbootini.read(bl_path / "boot.ini")

    # Create the install instructions
    # `copy_list` serves as a list of tuples of `(source, target)`
    # `remove_list` serves as a list of `target` to remove.
    # `corrupt_list` serves the same purpose as `remove_list`
    copy_list: list[(Path, Path)] = []
    copy_bytes: int = 0
    remove_list: list[Path] = []
    remove_bytes: int = 0
    corrupt_list: list[Path] = []
    corrupt_bytes: int = 0

    # By default, copy the bootloader regardless of the filesystem state.
    copy_bytes += (args.bootloader / "onboarder.img").stat().st_size
    copy_list.append((args.bootloader / "onboarder.img", args.boot / "aml_autoscript"))

    copy_bytes += (args.bootloader / "loader.img").stat().st_size
    copy_list.append((args.bootloader / "loader.img", bl_path / "loader"))

    for kind, kind_files in files.items():
        path = bl_path / kind
        # Decide what to do with the files that are already on the filesystem.
        for entry in path.iterdir():
            # If a file it's on the filesystem but it isn't to be installed,
            # remove it.
            if entry.name not in kind_files:
                remove_list.append(entry)
                remove_bytes += entry.stat().st_size
                continue

            # If it is to be installed, check that it's contents aren't
            # corrupted.
            source = kind_files.pop(entry.name)
            with open(entry, "rb") as f:
                digest = hashlib.file_digest(f, "sha256").hexdigest()

            # In case of corruption, trigger a removal and copy the good one.
            if digest != entry.name:
                copy_list.append((source, entry))
                copy_bytes += source.stat().st_size
                corrupt_list.append(entry)
                corrupt_bytes += entry.stat().st_size
                continue

        # Copy all the remaining files
        for to_path, source in kind_files.items():
            copy_list.append((source, path / to_path))
            copy_bytes += source.stat().st_size

    # Destructive section
    # TODO: boot.ini can be rendered useless by a failed installation.
    # TODO: --strict flag that disallows installation if there isn't enough
    #       space, even when there is after deletion of corrupt/tb_removed
    #       files.

    # Check for space
    free_bytes = shutil.disk_usage(bl_path).free
    if free_bytes < copy_bytes + args.boot_headroom:
        # Check if space is enough if we delete the corrupt and old files
        if free_bytes + remove_bytes + corrupt_bytes < copy_bytes + args.boot_headroom:
            sys.exit(
                "error: no disk space left - installing would render the "
                "device unbootable"
            )

        print("warn: boot drive is almost full - cleaning up early for space")
        cleanup(remove_list + corrupt_list)

        free_bytes = shutil.disk_usage(bl_path).free
        if free_bytes < copy_bytes + args.boot_headroom:
            sys.exit("error: could not free space properly - exiting")

        remove_list = []

    # Start copying the files.
    (bl_path / args.install_id).touch()
    for source, target in copy_list:
        atomic_copy(source, target)

    # Remove old skip markers
    for marker in (bl_path / "skip").glob("*"):
        name = marker.name
        unchanged = (
            name in configs
            and oldbootini.has_section(name)
            and dict(oldbootini[name]) == dict(bootini[name])
        )

        if not unchanged:
            marker.unlink()

    tmp = bl_path / "boot.ini.tmp"
    with open(tmp, "w") as f:
        bootini.write(f)
        f.flush()
        os.fsync(f.fileno())

    os.replace(tmp, bl_path / "boot.ini")

    tmp = bl_path / "config.ini.tmp"
    with open(tmp, "w") as f:
        configini.write(f)
        f.flush()
        os.fsync(f.fileno())

    os.replace(tmp, bl_path / "config.ini")

    os.sync()

    # Remove leftover files.
    cleanup(remove_list)
