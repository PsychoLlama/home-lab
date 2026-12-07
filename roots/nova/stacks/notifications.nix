# Push notifications, for whatever in the lab has something to say.
{ platform, define, ... }:

let
  inherit (platform.services) notifications;
in

{
  unit = define.group {
    includes = [
      (notifications.unit {
        subdomain = "ntfy";
        metrics = true;

        # The ntfy app on Android offers no post-quantum key exchange
        # (seen 2026-12-07, when the proxy began to insist on one). It
        # only ever arrives through the tailnet.
        classical-tls = true;
      })
    ];
  };
}
