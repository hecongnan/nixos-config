{ config, pkgs, ... }:
{
  # Enable full GPU acceleration stack for the RTX 4060 Laptop GPU.
  hardware.graphics = {
    enable = true;
    enable32Bit = true;
    extraPackages = with pkgs; [
      nvidia-vaapi-driver
    ];
  };

  # Switch from the fallback nouveau driver to the official NVIDIA driver
  # (open kernel module is recommended for Ada Lovelace / RTX 40 series).
  services.xserver.videoDrivers = [ "nvidia" ];

  hardware.nvidia = {
    modesetting.enable = true;
    open = true;
    powerManagement.enable = true;
    nvidiaSettings = true;
    package = config.boot.kernelPackages.nvidiaPackages.stable;
  };

  # Mitigate excessive VRAM retention by the NVIDIA driver under Niri (Wayland).
  environment.etc."nvidia/nvidia-application-profiles-rc.d/50-limit-free-buffer-pool-in-niri.json" = {
    text = builtins.toJSON {
      rules = [
        {
          pattern = {
            feature = "procname";
            matches = "niri";
          };
          profile = "Limit Free Buffer Pool On Wayland Compositors";
        }
      ];
      profiles = [
        {
          name = "Limit Free Buffer Pool On Wayland Compositors";
          settings = [
            {
              key = "GLVidHeapReuseRatio";
              value = 0;
            }
          ];
        }
      ];
    };
  };

  # Enable VA-API (NVDEC) hardware video decoding and NVIDIA GLX routing.
  environment.sessionVariables = {
    LIBVA_DRIVER_NAME = "nvidia";
    NVD_BACKEND = "direct";
    __GLX_VENDOR_LIBRARY_NAME = "nvidia";
  };

  # Enable system-level KMS capture wrapper for gpu-screen-recorder (NVENC).
  programs.gpu-screen-recorder.enable = true;

  # GPU verification & inspection utilities (vulkaninfo, vainfo, glxinfo/eglinfo).
  environment.systemPackages = with pkgs; [
    libva-utils
    vulkan-tools
    mesa-demos
  ];
}
