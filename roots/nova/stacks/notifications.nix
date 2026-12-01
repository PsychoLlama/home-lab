# Push notifications, for whatever in the lab has something to say.
{ platform, define, ... }:

let
  inherit (platform.services) ntfy;
in

{
  unit = define.group {
    includes = [
      (ntfy.unit {
        subdomain = "ntfy";
        metrics = true;
      })
    ];
  };
}
