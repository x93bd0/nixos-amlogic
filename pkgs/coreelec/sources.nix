{
  pkgs,
  lib,
  ...
}:

let
  inherit (pkgs) fetchFromGitHub runCommand;
  buildSrcNe =
    version: src: bl30:
    runCommand "linux-${version}-src" { } ''
      mkdir -p $out
      cp -r ${src}/. $out/
      chmod -R u+w $out

      header=$out/drivers/bootloader/gpio_data.h
      cpu_version=$out/include/linux/amlogic/media/registers/cpu_version.h

      cat << EOF > "$header"
      typedef struct bl30_gpio {
        char name[16];
        uint32_t number;
      } bl30_gpio_t;

      typedef struct bl30_gpios_soc {
        enum meson_cpuid_type_e cpuid;
        bl30_gpio_t gpio[256];
      } bl30_gpios_soc_t;

      bl30_gpios_soc_t bl30_gpios[] = {
      EOF

      for soc_dir in ${bl30}/demos/amlogic/n200/include/*; do
        [ -e "$soc_dir/gpio-data.h" ] || continue

        soc_type=$(basename "$soc_dir")
        id="MESON_CPU_MAJOR_ID_''${soc_type^^}"
        grep -qw "$id" "$cpu_version" || continue

        {
          echo "  { $id, {"
          awk '/^#define\s*GPIO._/ { printf("    { \"%s\", %d },\n", $2, $3) }' \
            "$soc_dir/gpio-data.h"
          echo "  }},"
        } >> "$header"
      done

      echo "};" >> "$header"
      grep -q MESON_CPU_MAJOR_ID_ "$header" || exit 1
    '';

  buildSrcNo =
    version: src: bl30: drivers:
    runCommand "linux-${version}-src" { } ''
      # copy the original kernel source
      mkdir -p $out
      cp -r ${src}/. $out/
      chmod -R u+w $out

      # copy the drivers overlay
      mkdir -p $out/common_drivers
      cp -r ${drivers}/. $out/common_drivers
      chmod -R u+w $out/common_drivers

      # set up `gpio_data.h` from BL30
      header=$out/common_drivers/drivers/bootloader/gpio_data.h
      cpu_version=$out/common_drivers/include/linux/amlogic/media/registers/cpu_version.h

      cat << EOF > "$header"
      typedef struct bl30_gpio {
        char *name;
        uint32_t number;
      } bl30_gpio_t;

      typedef struct bl30_gpios_soc {
        enum meson_cpuid_type_e cpuid;
        bl30_gpio_t gpio[256];
      } bl30_gpios_soc_t;

      bl30_gpios_soc_t bl30_gpios[] = {
      EOF

      for soc_dir in ${bl30}/src_ao/demos/amlogic_n200/include/* \
                     ${bl30}/rtos_sdk/soc/riscv/*; do
        [ -e "$soc_dir/gpio-data.h" ] || continue

        soc_type=$(basename "$soc_dir")
        id="MESON_CPU_MAJOR_ID_''${soc_type^^}"
        grep -qw "$id" "$cpu_version" || continue

        {
          echo "  /* soc $soc_type */"
          echo "  { $id, {"
          awk '/^#define\s*GPIO._/ { printf("    { \"%s\", %d },\n", $2, $3) }' \
            "$soc_dir/gpio-data.h"
          echo "  }},"
        } >> "$header"
      done

      echo "};" >> "$header"

      # fail loudly if nothing was generated
      grep -q MESON_CPU_MAJOR_ID_ "$header" || {
        echo "no BL30 GPIO tables found" >&2
        exit 1
      }
    '';

  versions = rec {
    coreelec_4_9 = {
      version = "4.9.269";
      ceBranch = "Amlogic-ng";

      coreelec = fetchFromGitHub {
        owner = "CoreELEC";
        repo = "CoreELEC";
        rev = "967b99d556ee635b4b1277fbde95e5d098c7c4f3";
        hash = "sha256-5w42VeXBG+n2fwcSAqPgNMwAJHj2AWrRR3bxKsPiW50=";
      };

      kernel = fetchFromGitHub {
        owner = "CoreELEC";
        repo = "linux-amlogic";
        rev = "50c8e8154c5aba3c7cd8438d04dd5fdd51733e41";
        hash = "sha256-2E8j1TJTnblz23Z8ukJSc5tWnJkSP89BLdA0njgvBSI=";
      };

      # TODO: Configure gpu-aml for this kernel version - left undone as it is too old.
    };

    coreelec_5_4 = rec {
      version = "5.4.210";
      ceBranch = "Amlogic-ne";

      coreelec = fetchFromGitHub {
        owner = "CoreELEC";
        repo = "CoreELEC";
        rev = "967b99d556ee635b4b1277fbde95e5d098c7c4f3";
        hash = "sha256-5w42VeXBG+n2fwcSAqPgNMwAJHj2AWrRR3bxKsPiW50=";
      };

      bl30 = fetchFromGitHub {
        owner = "CoreELEC";
        repo = "bl30";
        rev = "02fffaea206644f493e8477bf03ce77e49df58b8";
        hash = "sha256-pvMM2RnPAhcMmnbaNecy8jUkeuNQ3red5/PT5wJ65rY=";
      };

      kernel = buildSrcNe version (fetchFromGitHub {
        owner = "CoreELEC";
        repo = "linux-amlogic";
        rev = "a3aaaa5b0e646dcd8cf4a23d6b8d66a5292840eb";
        hash = "sha256-N2tBtSKfOqSi0Sb+NjmrwoBWsDz8rTkk7MJey8LZ7XA=";
      }) bl30;

      gpu-aml = {
        src = fetchFromGitHub {
          owner = "CoreELEC";
          repo = "gpu-aml";
          rev = "ecf394cb42126b08da5b2abbbc3e07ae10850024";
          hash = "sha256-y3Z3RcUYG2jaBlCJOnZWxrhMad+9bGdmhXiBd9Bh9wc=";
        };

        drivers = [
          {
            arch = "bifrost";
            version = "r37p1";
          }
          {
            arch = "valhall";
            version = "r41p0";
          }
        ];
      };
    };

    coreelec_5_15 = rec {
      version = "5.15.196";
      subVersion = "20260306";
      ceBranch = "Amlogic-no";

      coreelec = fetchFromGitHub {
        owner = "CoreELEC";
        repo = "CoreELEC";
        rev = "539894ce4563170b55318e41e55b3b30eb2e7c2b"; # coreelec-22 as of today
        hash = "sha256-07SVy2RnIpgUNOhfOLHMGdhpSAbq4gcgcSTW31cRHy0=";
      };

      bl30 = fetchFromGitHub {
        owner = "CoreELEC";
        repo = "bl30";
        rev = "e08015a6b17fda21260c7a9c8bfd3c98ee2a61c1";
        hash = "sha256-yW/JtgjIOPJ27JtS3l18TeEy2T41rMPyvvkPeWh0u3g=";
      };

      drivers = fetchFromGitHub {
        owner = "CoreELEC";
        repo = "common_drivers";
        rev = "${version}_20260225";
        hash = "sha256-snPpYTPLbEStxTxXxP3Y9/WxFJekprT6UvrLsyE7L7k=";
      };

      kernel = buildSrcNo version (fetchFromGitHub {
        owner = "CoreELEC";
        repo = "linux-amlogic";
        rev = "${version}_${subVersion}";
        hash = "sha256-+hQcf/OhKcTda1JbRhLjkm4ofTrpd12MiDz7YCJnPWc=";
      }) bl30 drivers;

      gpu-aml = {
        src = fetchFromGitHub {
          owner = "CoreELEC";
          repo = "gpu-aml";
          rev = "8deb0c1665bfc20fb97e43650510edf3d86b0c00";
          hash = "sha256-B2AjBKz5mvPDr+2DQjd12b0dcXaejYkbEl0jcKNX/ZU=";
        };

        drivers = [
          {
            arch = "bifrost";
            version = "r44p0";

            extraConfig = {
              CONFIG_MALI_DEVFREQ = "n";
              CONFIG_MALI_CSF_SUPPORT = "n";
            };
          }
          {
            arch = "valhall";
            version = "r44p0";
            frontend = "jm";

            extraConfig = {
              CONFIG_MALI_DEVFREQ = "y";
              CONFIG_MALI_CSF_SUPPORT = "n";
            };
          }
          {
            arch = "valhall";
            version = "r44p0";
            frontend = "csf";

            extraConfig = {
              CONFIG_MALI_DEVFREQ = "y";
              CONFIG_MALI_CSF_SUPPORT = "y";
            };
          }
        ];
      };
    };

    coreelec_6_12 = rec {
      version = "6.12.69";
      subVersion = "202606";
      ceBranch = "Amlogic-no";

      coreelec = fetchFromGitHub {
        owner = "CoreELEC";
        repo = "CoreELEC";
        rev = "9a76cdcdd4bacf1dca6cf99f1824a6d83be667ba";
        hash = "sha256-/KVX8aN4t1TKoLwz5xtkrlegFqlIhifSLrAdOKHX9Dk=";
      };

      bl30 = fetchFromGitHub {
        owner = "CoreELEC";
        repo = "bl30";
        rev = "e08015a6b17fda21260c7a9c8bfd3c98ee2a61c1";
        hash = "sha256-yW/JtgjIOPJ27JtS3l18TeEy2T41rMPyvvkPeWh0u3g=";
      };

      drivers = fetchFromGitHub {
        owner = "CoreELEC";
        repo = "common_drivers";
        rev = "0dabb45a54ba32f2d5a6476e371a92312d467f6a";
        hash = "sha256-vbkHudNpTt7DdBAm0OlyFzKA969LikHaODKlR01gDcA=";
      };

      kernel = buildSrcNo version (fetchFromGitHub {
        owner = "CoreELEC";
        repo = "linux-amlogic";
        rev = "9f983221184cffbdfe82e05a2136861aebf76bda";
        hash = "sha256-NRdwfb61TMLSyIw5SEZO34aZG+zJP91KIamS/k3Zfz8=";
      }) bl30 drivers;

      gpu-aml = {
        src = fetchFromGitHub {
          owner = "CoreELEC";
          repo = "gpu-aml";
          rev = "4446e1ab275fbde0e10cea4f415d8f15370e4117";
          hash = "sha256-Zqhah1uJdrZ5LwmOEUy+8guBp06qTRgzEXAijiYdYlg=";
        };

        drivers = [
          {
            arch = "bifrost";
            version = "r54p1";

            extraConfig = {
              CONFIG_MALI_DEVFREQ = "n";
              CONFIG_MALI_CSF_SUPPORT = "n";
            };
          }
          {
            arch = "valhall";
            version = "r54p1-12eac0";
            frontend = "jm";

            extraConfig = {
              CONFIG_MALI_DEVFREQ = "y";
              CONFIG_MALI_CSF_SUPPORT = "n";
            };
          }
          {
            arch = "valhall";
            version = "r54p1";
            frontend = "csf";

            extraConfig = {
              CONFIG_MALI_DEVFREQ = "y";
              CONFIG_MALI_CSF_SUPPORT = "y";
            };
          }
        ];
      };
    };

    coreelec_latest = coreelec_6_12;
  };
in
lib.mapAttrs (_: v: rec {
  ce = v.coreelec;

  kernel = import ./kernel.nix {
    inherit pkgs lib;
    inherit (v) version kernel;

    tag = lib.concatStringsSep "-" (lib.optional (v ? subVersion) v.subVersion ++ [ v.ceBranch ]);
    configFile = "${ce}/projects/Amlogic-ce/devices/${v.ceBranch}/linux/linux.aarch64.conf";
  };

  wifi-dummy = callPackage: callPackage ./wifi-dummy.nix { coreelec = ce; };

  gpu-aml =
    if v ? gpu-aml then
      import ./gpu-aml.nix {
        inherit pkgs lib;
        inherit (v.gpu-aml) src drivers;
        inherit (v) ceBranch;
      }
    else
      throw "This CoreELEC kernel does not have a gpu-aml release tied to it";
}) versions
