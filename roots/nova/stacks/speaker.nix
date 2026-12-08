# A Bluetooth speaker, played to over the network.
#
# PROTOTYPE: one module while the pieces are proven on rpi4-002.
{ host, define, ... }:

let
  inherit (host) nixos;
in

{
  unit = define.group {
    includes = [
      (nixos.module (
        { pkgs, ... }:
        let
          user = "speaker";

          session = {
            wantedBy = [ "default.target" ];
            unitConfig.ConditionUser = user;
          };
        in
        {
          hardware.bluetooth = {
            enable = true;
            powerOnBoot = true;
          };

          boot.kernelModules = [ "hci_uart" ];

          systemd.services.bluetooth-attach = {
            description = "Onboard Bluetooth radio";
            wantedBy = [ "multi-user.target" ];
            before = [ "bluetooth.service" ];
            bindsTo = [ "dev-ttyAMA1.device" ];
            after = [ "dev-ttyAMA1.device" ];

            path = [
              pkgs.bluez
              pkgs.coreutils
              pkgs.libgpiod
            ];

            serviceConfig = {
              # Power-cycle the chip so it listens at 115200 again. It must
              # wake with RTS released: held, it starts in autobaud mode and
              # answers one command only.
              ExecStartPre = pkgs.writeShellScript "bluetooth-power" ''
                set -eu
                stty -F /dev/ttyAMA1 hupcl
                gpioset --toggle 500ms,0 BT_ON=0
                sleep 0.5
              '';
              ExecStart = "${pkgs.bluez}/bin/btattach -B /dev/ttyAMA1 -P bcm -S 115200";

              ExecStartPost = pkgs.writeShellScript "bluetooth-speed" ''
                set -eu

                for attempt in $(seq 40); do
                  [ -e /sys/class/bluetooth/hci0 ] && break
                  sleep 0.5
                done

                hciconfig hci0 up
                hcitool -i hci0 cmd 0x3f 0x018 0x00 0x00 0xc0 0xc6 0x2d 0x00 > /dev/null
                stty -F /dev/ttyAMA1 3000000
                hcitool -i hci0 cmd 0x04 0x001 | grep -q "01 01 10 00"
              '';

              Restart = "on-failure";
              RestartSec = 5;
            };
          };

          users.users.${user} = {
            isNormalUser = true;
            linger = true;
          };

          security.rtkit.enable = true;

          services.pipewire = {
            enable = true;
            pulse.enable = true;

            # Other machines play to it as a PulseAudio server. Only the
            # tailnet is let in: the firewall keeps the LAN out.
            extraConfig.pipewire-pulse."10-network"."pulse.properties"."server.address" = [
              "unix:native"
              "tcp:4713"
            ];

            # Nobody is ever sat at this machine.
            wireplumber.extraConfig."10-headless"."wireplumber.profiles".main."monitor.bluez.seat-monitoring" =
              "disabled";
          };

          systemd.user.services = {
            pipewire = session;
            pipewire-pulse = session;
            wireplumber = session;
          };
        }
      ))
    ];
  };
}
