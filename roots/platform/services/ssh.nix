# Remote login: OpenSSH, by key alone, speaking only what is expected to
# hold against a quantum computer.
{
  host,
  self,
  define,
  ...
}:

let
  ssh = self;
  inherit (host) nixos;
  inherit (ssh.vars) algorithms;
in

{
  vars.algorithms = {
    # Key exchange. Each pairs X25519 with a post-quantum KEM, so a
    # recorded session stays closed while either half holds.
    kex = [
      "mlkem768x25519-sha256"
      "sntrup761x25519-sha512"
    ];
  };

  unit = define.component {
    provides = [
      (nixos.module {
        services.openssh = {
          enable = true;

          # Only the keys stated in Nix let anyone in. A file left in a
          # home directory years ago does not.
          authorizedKeysInHomedir = false;

          settings = {
            PasswordAuthentication = false;
            KbdInteractiveAuthentication = false;
            KexAlgorithms = algorithms.kex;
          };
        };
      })
    ];
  };
}
