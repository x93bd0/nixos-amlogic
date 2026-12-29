{
  stdenv,
  kernel,
  kernelModuleMakeFlags ? kernel.makeFlags,

  coreelec,
}:

stdenv.mkDerivation rec {
  src = coreelec;

  pname = "wifi-dummy-aml";
  version = "1.0-${kernel.version}";

  sourceRoot = "${src.name}/projects/Amlogic-ce/packages/linux-drivers/amlogic/wifi_dummy-aml/sources";

  nativeBuildInputs = kernel.moduleBuildDependencies;
  hardeningDisable = [ "pic" ];

  makeFlags = kernelModuleMakeFlags ++ [
    "-C"
    "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"
    "M=$(PWD)"
  ];
  buildFlags = [ "modules" ];
  installFlags = [ "INSTALL_MOD_PATH=${placeholder "out"}" ];
  installTargets = [ "modules_install" ];
}
