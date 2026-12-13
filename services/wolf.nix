{ ... }:
let
  ports = {
    https = 47984;
    http = 47989;
    control = 47999;
    rtsp = 48010;
    video = 48100;
    audio = 48200;
  };
in
{
  config = {

    systemd.tmpfiles.settings."99-wolf.conf" = {
      "/etc/wolf".d = {
        mode = "0775";
      };
    };

    virtualisation.docker.enable = true; # make sure docker is enabled

    virtualisation.oci-containers = {
      backend = "docker"; # wolf uses docker backend
      containers = {
        "wolf" = {
          image = "ghcr.io/games-on-whales/wolf@sha256:1e90e85a0527ea399e239efc9a1331d7fd702045c8540ec8cf0c816fdf090aa8";
          autoStart = true;

          volumes = [
            "/etc/wolf/:/etc/wolf"
            "/var/run/docker.sock:/var/run/docker.sock:rw"
            "/dev/:/dev/:rw"
            "/run/udev:/run/udev:rw"
          ];

          devices = [
            "/dev/dri"
            "/dev/uinput"
            "/dev/uhid"
          ];

          # left overs, bound to host network so these should be ignored
          ports = [
            "${toString ports.https}:${toString ports.https}" # HTTPS
            "${toString ports.http}:${toString ports.http}" # HTTP
            "${toString ports.control}:${toString ports.control}/udp" # Control
            "${toString ports.rtsp}:${toString ports.rtsp}" # RTSP
            "${toString ports.video}:${toString ports.video}/udp" # Video
            "${toString ports.audio}:${toString ports.audio}/udp" # Audio
          ];

          extraOptions = [ "--device-cgroup-rule=c 13:* rmw" "--network=host" ];
        };
      };
    };

    networking.firewall.allowedTCPPorts = [
      ports.https
      ports.http
      ports.rtsp
    ];

    networking.firewall.allowedUDPPorts = [
      ports.control
      ports.video
      ports.audio
    ];

  };
}
