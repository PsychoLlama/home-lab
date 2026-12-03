let
  flake = builtins.getFlake (toString ./.);
in

# Each secret is encrypted to the admin key and to the machines that use it.
# A machine uses one by saying so with `secrets.use`, beside the config that
# reads it; that is also where each secret's origin is documented.
builtins.mapAttrs (_: publicKeys: { inherit publicKeys; }) flake.outputs.secrets
