import configparser
import json
import os
import random
import shutil
import tempfile
import unittest
from argparse import Namespace
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from blpy import installer

# Set by the VM test to a small FAT filesystem.
SMALL_FS = os.environ.get("XAMBL_BOOT")
MiB = 1024 * 1024


class InstallTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        boot = tempfile.TemporaryDirectory(dir=SMALL_FS)
        self.addCleanup(boot.cleanup)
        self.boot = Path(boot.name)
        bl = tempfile.TemporaryDirectory()
        self.addCleanup(bl.cleanup)
        bootsrc = Path(bl.name)
        (bootsrc / "onboarder.img").touch()
        (bootsrc / "loader.img").touch()
        self.bootsrc = bootsrc

    def entries(self, ini):
        return ini["menu"]["entries"].split()

    def marker(self, name="nixos_1"):
        path = self.boot / "xambl" / "skip" / name
        path.touch()
        return path

    def break_generations(self, *broken):
        original = self.specialised_spec

        def spec(n, *args):
            result = original(n, *args)
            if n in broken:
                result.initrd.unlink()
            return result

        return mock.patch.object(self, "specialised_spec", spec)

    def spec(self, n, size=1024, dtb=False):
        top = self.root / f"system-{n}"
        top.mkdir(exist_ok=True)

        for name in ("kernel", "initrd") + (("dtb",) if dtb else ()):
            text = f"{name} {n}"
            (top / name).write_text(text.ljust(size) if name == "kernel" else text)

        return SimpleNamespace(
            init=str(top / "init"),
            kernelParams=["quiet", "x=100%"],
            kernel=top / "kernel",
            initrd=top / "initrd",
            deviceTree=top / "dtb" if dtb else None,
            specialisations={},
        )

    def specialised_spec(self, n, size=1024, dtb=False, names=()):
        main = self.spec(n, size, dtb)
        for name in names:
            # Its own directory, so that its init path and files differ.
            main.specialisations[name] = self.spec(f"{n}-{name}", size, dtb)
        return main

    def install(self, *numbers, size=0, dtb=False, names=(), **overrides):
        specs = {n: self.specialised_spec(n, size, dtb, names) for n in numbers}
        gens = [SimpleNamespace(profile=None, generation=n) for n in numbers]

        args = Namespace(
            nix=Path("/dev/null"),
            boot=self.boot,
            bootloader=self.bootsrc,
            default_config=str(self.root / f"system-{numbers[-1]}"),
            distribution="NixOS",
            timeout=0,
            boot_headroom=64 * 1024,
            fallback_to_vendor=True,
            vendor_boot_args=True,
            persistent=True,
            reboot_on_failure=True,
            install_id="test-id",
            image=False,
            profile_limit=None,
        )

        vars(args).update(overrides)

        with mock.patch.multiple(
            installer,
            get_profiles=list,
            get_generations=lambda nix=None, profile=None: list(gens),
            get_bootspec=lambda profile, n: specs[n],
        ):
            installer.install_bootloader(args)

        return self.read_ini()

    def read_ini(self):
        ini = configparser.ConfigParser(interpolation=None)
        ini.read(self.boot / "xambl" / "boot.ini")
        return ini

    def kernels(self):
        return list((self.boot / "xambl" / "kernel").iterdir())

    def fill_boot(self, leave):
        free = shutil.disk_usage(self.boot).free
        (self.boot / "filler").write_bytes(bytes(free - leave))

    def test_writes_entries_and_files(self):
        ini = self.install(1, 2)
        self.assertEqual(ini["menu"]["default"], "nixos_2")
        self.assertIn("init=", ini["nixos_1"]["cmdline"])
        for entry in ("nixos_1", "nixos_2"):
            for attr in ("kernel", "initrd"):
                self.assertTrue((self.boot / ini[entry][attr]).is_file())

    def test_specialisations(self):
        ini = self.install(1, names=("gaming",))
        self.assertIn("nixos_1_gaming", ini)
        self.assertEqual(ini["menu"]["default"], "nixos_1")
        self.assertEqual(len(self.kernels()), 2)

    def test_device_tree(self):
        ini = self.install(1, dtb=True)
        self.assertEqual((self.boot / ini["nixos_1"]["dtb"]).read_text(), "dtb 1")

    def test_second_run_is_stable(self):
        first = self.install(1)
        second = self.install(1)
        self.assertEqual(first, second)
        self.assertEqual(len(self.kernels()), 1)

    def test_repairs_corrupt_file(self):
        self.install(1)
        [kernel] = self.kernels()
        kernel.write_text("garbage")
        self.install(1)
        self.assertEqual(kernel.read_text(), "kernel 1")

    def test_removes_stale_files(self):
        self.install(1, 2)
        self.install(2)
        [kernel] = self.kernels()
        self.assertEqual(kernel.read_text(), "kernel 2")

    @unittest.skipUnless(SMALL_FS, "needs a small filesystem")
    def test_cleans_up_early_when_nearly_full(self):
        self.install(1, size=4 * MiB)
        self.fill_boot(leave=MiB)
        self.install(2, size=4 * MiB)
        [kernel] = self.kernels()
        self.assertTrue(kernel.read_text().startswith("kernel 2"))

    @unittest.skipUnless(SMALL_FS, "needs a small filesystem")
    def test_refuses_when_it_cannot_fit(self):
        before = self.install(1, size=4 * MiB)
        self.fill_boot(leave=MiB)
        with self.assertRaisesRegex(SystemExit, "no disk space"):
            self.install(2, size=8 * MiB)
        [kernel] = self.kernels()
        self.assertTrue(kernel.read_text().startswith("kernel 1"))
        self.assertEqual(before, self.read_ini())

    @unittest.skipUnless(SMALL_FS, "needs a small filesystem")
    def test_rotates_many_generations(self):
        self.install(*range(1, 9), size=MiB)
        self.fill_boot(leave=MiB // 2)
        ini = self.install(*range(5, 13), size=MiB)
        self.assertEqual(len(self.kernels()), 8)
        self.assertEqual(ini["menu"]["default"], "nixos_12")
        self.assertNotIn("nixos_4", ini)

    def test_newest_first_by_number(self):
        ini = self.install(1, 9, 10)
        self.assertEqual(self.entries(ini), ["nixos_10", "nixos_9", "nixos_1"])

    def test_profile_limit(self):
        ini = self.install(1, 2, 3, profile_limit=2)
        self.assertEqual(self.entries(ini), ["nixos_3", "nixos_2"])
        self.assertEqual(len(self.kernels()), 2)

    def test_marker_follows_its_entry(self):
        self.install(1)
        marker = self.marker()
        self.install(1, 2)
        self.assertTrue(marker.exists())
        self.install(2)
        self.assertFalse(marker.exists())

    def test_changed_entry_loses_marker(self):
        self.install(1)
        marker = self.marker()
        self.install(1, size=2048)
        self.assertFalse(marker.exists())

    def test_failed_install_keeps_marker_and_menu(self):
        before = self.install(1)
        marker = self.marker()
        with self.assertRaisesRegex(SystemExit, "no disk space"):
            self.install(2, boot_headroom=1 << 60)
        self.assertTrue(marker.exists())
        self.assertEqual(before, self.read_ini())

    def test_skips_generation_with_missing_file(self):
        with self.break_generations(2):
            ini = self.install(2, 1)
        self.assertEqual(self.entries(ini), ["nixos_1"])

    def test_refuses_when_nothing_is_bootable(self):
        before = self.install(1)
        with self.break_generations(2), self.assertRaises(SystemExit):
            self.install(2)
        self.assertEqual(before, self.read_ini())

    def test_config_flags(self):
        self.install(1, persistent=False, reboot_on_failure=False)
        config = configparser.ConfigParser(interpolation=None)
        config.read(self.boot / "xambl" / "config.ini")
        self.assertEqual(config["install"]["persistent"], "no")
        self.assertEqual(config["install"]["rebootonfailure"], "no")
        self.assertEqual(config["install"]["fallbacktovendorboot"], "yes")

    def test_installs_scripts_and_id(self):
        (self.bootsrc / "onboarder.img").write_text("onboarder")
        (self.bootsrc / "loader.img").write_text("loader")
        self.install(1)
        self.assertEqual((self.boot / "aml_autoscript").read_text(), "onboarder")
        self.assertEqual((self.boot / "xambl" / "loader").read_text(), "loader")
        self.assertTrue((self.boot / "xambl" / "test-id").exists())

    def test_timeout_countdown(self):
        ini = self.install(1, timeout=3)
        self.assertEqual(ini["menu"]["timeout"], "3 2 1")

    def test_image_mode(self):
        top = self.root / "system-7"
        top.mkdir()
        boot_spec = {
            "system": "aarch64-linux",
            "init": str(top / "init"),
            "initrd": str(top / "initrd"),
            "kernel": str(top / "kernel"),
            "kernelParams": ["quiet"],
            "label": "test",
            "toplevel": str(top),
        }
        (top / "boot.json").write_text(json.dumps({"org.nixos.bootspec.v1": boot_spec}))
        ini = self.install(7, image=True)
        self.assertEqual(self.entries(ini), ["nixos_1"])
        self.assertEqual(ini["menu"]["default"], "nixos_1")


if __name__ == "__main__":
    unittest.main()
