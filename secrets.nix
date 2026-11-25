let
  flake = builtins.getFlake (toString ./.);

  # Personal key for decrypting/editing secrets locally.
  adminKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHAMADENOb8Pe0kysfLc6BxK2VUiPMt57IOaDYa7J/M5";
in

# Each secret is encrypted to the admin key and to the machines that use it.
# A machine uses one by saying so with `secrets.use`, beside the config that
# reads it; that is also where each secret's origin is documented.
builtins.mapAttrs (_: keys: { publicKeys = [ adminKey ] ++ keys; }) flake.outputs.secrets
