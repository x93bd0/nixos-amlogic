import json
from dataclasses import dataclass
from pathlib import Path
from subprocess import PIPE
from typing import Any, NamedTuple, Self

from .helpers import run


class SystemIdentifier(NamedTuple):
    profile: str | None
    generation: int
    specialisation: str | None


def get_profiles() -> list[str]:
    system_profiles = Path("/nix/var/nix/profiles/system-profiles/")
    if system_profiles.is_dir():
        return [
            x.name for x in system_profiles.iterdir() if not x.name.endswith("-link")
        ]
    else:
        return []


def get_generations(
    nix_path: str, profile: str | None = None
) -> list[SystemIdentifier]:
    gen_list = run(
        [
            f"{nix_path}/bin/nix-env",
            "--list-generations",
            "-p",
            "/nix/var/nix/profiles/%s"
            % ("system-profiles/" + profile if profile else "system"),
        ],
        stdout=PIPE,
    ).stdout

    gen_lines = gen_list.split("\n")
    gen_lines.pop()

    return [
        SystemIdentifier(
            profile=profile, generation=int(line.split()[0]), specialisation=None
        )
        for line in gen_lines
    ]


@dataclass
class BootSpec:
    # BootSpec (org.nixos.bootspec.v1)
    system: str

    init: Path
    initrd: Path

    kernel: Path
    kernelParams: list[str]

    label: str
    toplevel: Path

    extraInitrdPaths: list[Path]

    # NixOS specialisations (org.nixos.specialisation.v1)
    specialisations: dict[str, "BootSpec"]

    # BootSpec (org.nixos.bootspec.v1)
    initrdSecrets: str | None = None

    # xambl (dev.x93bd.xambl.v1)
    deviceTree: Path | None = None

    @staticmethod
    def from_raw(data: dict[str, Any]) -> Self:
        specialisations = {
            k: BootSpec.from_raw(v)
            for k, v in data.get("org.nixos.specialisation.v1", {}).items()
        }

        xamblExt = data.get("dev.x93bd.xambl.v1", {})
        deviceTree = xamblExt.get("deviceTree", None)

        if deviceTree:
            deviceTree = Path(deviceTree)

        # TODO: Extra initrd
        main_data = data.get("org.nixos.bootspec.v1")
        for attr in ("kernel", "initrd", "toplevel"):
            if attr in main_data:
                main_data[attr] = Path(main_data[attr])

        return BootSpec(
            **main_data,
            specialisations=specialisations,
            deviceTree=deviceTree,
            extraInitrdPaths=[],
        )


def get_system_dir(sysid: SystemIdentifier) -> Path:
    if sysid.profile:
        d = Path(
            f"/nix/var/nix/profiles/system-profiles/{sysid.profile}-{sysid.generation}-link"
        )
    else:
        d = Path(f"/nix/var/nix/profiles/system-{sysid.generation}-link")

    if sysid.specialisation:
        return d / "specialisation" / sysid.specialisation
    return d


def get_bootspec(profile: str | None, generation: int) -> BootSpec | None:
    system_dir = get_system_dir(SystemIdentifier(profile, generation, None))
    boot_json_path = (system_dir / "boot.json").resolve()

    if not boot_json_path.is_file():
        return None

    with boot_json_path.open("r") as f:
        try:
            bootspec_json = json.load(f)
        except ValueError:
            return None

    return BootSpec.from_raw(bootspec_json)
