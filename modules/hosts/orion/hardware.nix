{
    self,
    lib,
    ...
}: {
    flake.modules.nixos.orion = {config, ...}: {
        imports = with self.modules.nixos; [network];
        config = {
            my.hardware.network.physicalInterfaces = ["enp34s0"];
            boot.initrd.availableKernelModules = ["xhci_pci" "ahci" "nvme" "usbhid" "usb_storage" "sd_mod"];
            boot.initrd.kernelModules = [];
            boot.kernelModules = ["kvm-amd"];
            boot.extraModulePackages = [];

            my.allowedUnfreePkgNames = [
                "libnpp"
                "libcublas"
            ];

            # TODO: move to disko
            fileSystems."/" = {
                device = "/dev/disk/by-label/NIXROOT";
                fsType = "ext4";
            };

            fileSystems."/boot" = {
                device = "/dev/disk/by-label/NIXBOOT";
                fsType = "vfat";
                options = ["fmask=0077" "dmask=0077"];
            };

            swapDevices = [
                {
                    device = "/var/lib/swapFile";
                    size = 32 * 1024;
                }
            ];

            networking.useDHCP = lib.mkDefault true;
            # networking.interfaces.enp1s0f0.useDHCP = lib.mkDefault true;

            nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
            hardware.cpu.amd.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
        };
    };
}
