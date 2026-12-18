{ config, inputs, ... }:
{
  imports = [
    ./hardware-configuration.nix
  ];

  boot = {
    loader = {
      systemd-boot.enable = true;
      efi.canTouchEfiVariables = true;
      timeout = 30; # large t/o to make sure we get a screen on boot at home
    };
    supportedFilesystems = [ "nfs" ];
  };

  networking = {
    hostName = "homebox";
    networkmanager = {
      enable = true;
      wifi.powersave = false;
      ensureProfiles = {
        secrets.entries = [
          {
            file = config.sops.secrets."network/secrets/home-wifi/psk".path;
            key = "psk";
            matchId = "home-wifi";
            matchSetting = "802-11-wireless-security";
            matchType = "802-11-wireless";
          }
        ];
        profiles = {
          home-wifi = {
            connection = {
              id = "home-wifi";
              type = "wifi";
              autoconnect = false;
            };
            wifi = {
              mode = "infrastructure";
              ssid = inputs.nix-secrets.network.home-wifi.ssid;
            };
            wifi-security = {
              key-mgmt = "wpa-psk";
            };
            ipv6 = {
              addr-gen-mode = "stable-privacy";
              method = "auto";
            };
          };
          wired = {
            connection = {
              id = "wired";
              permissions = "";
              type = "802-3-ethernet";
              interface-name = "eno1";
            };
          };
        };
      };
    };
  };

  services.consul.server.enable = false;
  services.node-exporter.enabledCollectors = [
    "systemd"
    "drm"
  ];

  box.networking = {
    lanInterface = "eno1";
    tailnet = {
      gui = true;
      operator = "canozokur";
      # stationary on the home LAN: the accepted subnet route would shadow
      # the directly-connected route and tunnel LAN traffic
      acceptRoutes = false;
    };
  };
  box.build.remoteBuilders = [
    {
      host = "guild";
      systems = [ "aarch64-linux" ];
    }
  ];
  box.desktop = {
    hyprlandGPU = [ "AQ_DRM_DEVICES,/dev/dri/card1" ];
    waybarTemperaturePath = "/sys/devices/pci0000:00/0000:00:18.3/hwmon/hwmon2/temp1_input";
  };

  hardware.graphics.enable = true;
  # this one has an AMD card
  services.lact.enable = true;
  hardware.amdgpu.overdrive.enable = true;
  # bluetooth config
  hardware.bluetooth.enable = true;
  hardware.bluetooth.settings.General = {
    FastConnectable = true;
    Experimental = true;
    KernelExperimental = true;
  };
  hardware.bluetooth.powerOnBoot = true;

  # USB controller wedges and dies ("xHCI host controller not responding, assume dead")
  # trying to disable autosuspend, let's see if that fixes the issue
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="pci", ATTR{vendor}=="0x1022", ATTR{device}=="0x43f7", ATTR{power/control}="on"
  '';

  virtualisation.spiceUSBRedirection.enable = true;

  security.pam.loginLimits = [
    {
      domain = "@users";
      item = "rtprio";
      type = "-";
      value = 1;
    }
  ];

  system.stateVersion = "25.05";
}
