{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.box.networking.tailnet;
in
{
  options.box.networking.tailnet = {
    user = lib.mkOption {
      type = lib.types.str;
      default = "fleet";
      description = ''
        Headscale user this machine registers under. Selects the sops
        preauth key `tailscale/authkey-<user>`. The `fleet` user owns all
        NixOS machines; per-person users are for personally-owned devices.
        Set to "" to disable the module on this host.
      '';
    };
    autoConnect = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Bring the tailnet up at boot.
      '';
    };
    advertiseExitNode = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Offer this machine as an exit node (guild, tr).";
    };
    acceptRoutes = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Accept subnet routes advertised by the routers. An accepted route
        shadows the directly-connected route for its prefix (table 52 wins
        over main), so home-LAN-stationary boxes should disable this: their
        LAN access stays direct and tailnet-independent. Roaming boxes and
        servers that must reach the home LAN keep it enabled.
      '';
    };
    controlServer = lib.mkOption {
      type = lib.types.str;
      default = "https://hs.pco.pink";
      description = ''
        Headscale control plane URL, passed to tailscale as --login-server.
        Without it tailscaled registers against Tailscale's SaaS and any
        headscale-issued preauth key is rejected.
      '';
    };
    advertiseRoutes = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Subnet routes to advertise, e.g. the home LAN on rpi01/rpi02.";
    };
    interface = lib.mkOption {
      type = lib.types.str;
      default = "tailscale0";
      description = ''
        Network interface of the overlay fabric. Tailnet-scoped service
        modules (consul bind and firewall, node-exporter, headscale
        metrics, pihole tailnet DNS) read this instead of hardcoding the
        interface name. Derived from `services.tailscale.interfaceName`;
        override per box only if a box's transport differs.
      '';
    };
    ip = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        This host's 100.x tailnet address. Set on hosts without a home-LAN
        address (guild) so cross-host modules can target them by IP: nginx
        upstreams resolve hostnames once at startup, so a MagicDNS name
        there would race tailscaled at boot.
      '';
    };
    gui = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Install trayscale and let `operator` control tailscaled without root.";
    };
    operator = lib.mkOption {
      type = lib.types.str;
      default = "";
      description = "Linux user allowed to control tailscaled (required when gui = true).";
    };
  };

  config = lib.mkIf (cfg.user != "") {
    assertions = [
      {
        assertion = cfg.gui -> cfg.operator != "";
        message = "box.networking.tailnet.gui requires box.networking.tailnet.operator.";
      }
      {
        assertion = config.services.resolved.enable;
        message = "tailscale (MagicDNS) requires services.resolved.enable — the resolver is configured fleet-wide in services/core/common.nix.";
      }
    ];

    sops.secrets."tailscale/authkey-${cfg.user}" = { };

    # single source of truth for the fabric interface name (see option)
    box.networking.tailnet.interface =
      lib.mkDefault config.services.tailscale.interfaceName;

    services.tailscale = {
      enable = true;
      openFirewall = true;
      authKeyFile = config.sops.secrets."tailscale/authkey-${cfg.user}".path;

      # "server" enables IP forwarding (subnet router / exit node duty);
      # "client"/"both" relax the firewall reverse-path check. Exit nodes get
      # "both": they forward AND accept the home subnet routes.
      useRoutingFeatures =
        if cfg.advertiseRoutes != [ ] then
          "server"
        else if cfg.advertiseExitNode then
          "both"
        else
          "client";

      extraUpFlags =
        [ "--login-server=${cfg.controlServer}" ]
        # Consume the subnet routers' routes, except on the routers themselves.
        # `tailscale up` leaves unspecified prefs untouched, so false must be
        # stated explicitly or a previously accepted route keeps shadowing the
        # directly-connected LAN.
        ++ lib.optionals (cfg.advertiseRoutes == [ ]) [
          "--accept-routes=${lib.boolToString cfg.acceptRoutes}"
        ]
        ++ lib.optionals (cfg.advertiseRoutes != [ ]) [
          "--advertise-routes=${lib.concatStringsSep "," cfg.advertiseRoutes}"
        ]
        ++ lib.optionals cfg.advertiseExitNode [ "--advertise-exit-node" ]
        ++ lib.optionals (cfg.operator != "") [ "--operator=${cfg.operator}" ];

      # Keep crash/log telemetry off tailscale.com — the fleet is self-hosted.
      extraDaemonFlags = [ "--no-logs-no-support" ];
    };

    # https://tailscale.com/kb/1320/performance-best-practices — forwarding
    # hosts (subnet routers, exit nodes) get better UDP throughput when the
    # outbound interface coalesces UDP. ethtool settings reset on reboot,
    # hence the persistent unit; the interface is resolved at boot from the
    # default route.
    systemd.services.tailscale-gro-forwarding =
      lib.mkIf (cfg.advertiseRoutes != [ ] || cfg.advertiseExitNode) {
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = pkgs.writeShellScript "ts-gro-forwarding" ''
            iface=$(${pkgs.iproute2}/bin/ip route get 1.1.1.1 |
              ${pkgs.gawk}/bin/awk '{for (i = 1; i < NF; i++) if ($i == "dev") { print $(i + 1); exit } }')
            exec ${pkgs.ethtool}/bin/ethtool -K "$iface" rx-udp-gro-forwarding on rx-gro-list off
          '';
        };
      };

    systemd.services.tailscaled-autoconnect.wantedBy = lib.mkIf (!cfg.autoConnect) (
      lib.mkForce [ ]
    );

    environment.systemPackages = lib.optionals cfg.gui [ pkgs.trayscale ];
  };
}
