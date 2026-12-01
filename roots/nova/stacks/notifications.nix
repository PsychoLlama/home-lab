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
      })
    ];
  };
}
