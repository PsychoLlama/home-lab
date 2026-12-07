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

    # Signatures. Ed25519 beside ML-DSA-44: forging one takes breaking
    # both.
    key = "ssh-mldsa44-ed25519";

    # Encryption, under 256-bit keys alone: a quantum search halves a
    # key's strength. Each authenticates what it encrypts, so no MAC is
    # negotiated beside it.
    ciphers = [
      "chacha20-poly1305@openssh.com"
      "aes256-gcm@openssh.com"
    ];

    # Never negotiated with those ciphers. Stated so that what sshd
    # offers holds to the same strength throughout.
    macs = [ "hmac-sha2-512-etm@openssh.com" ];
  };

  unit = define.component {
    provides = [
      (nixos.module {
        services.openssh = {
          enable = true;

          # Only the keys stated in Nix let anyone in. A file left in a
          # home directory years ago does not.
          authorizedKeysInHomedir = false;

          # The one key the machine is known by. NixOS would make and
          # serve an RSA and an Ed25519 key beside it.
          hostKeys = [
            {
              type = "mldsa44-ed25519";
              path = "/etc/ssh/ssh_host_mldsa44_ed25519_key";
            }
          ];

          settings = {
            PasswordAuthentication = false;
            KbdInteractiveAuthentication = false;
            KexAlgorithms = algorithms.kex;
            Ciphers = algorithms.ciphers;
            Macs = algorithms.macs;
            HostKeyAlgorithms = algorithms.key;
            PubkeyAcceptedAlgorithms = algorithms.key;
          };
        };
      })
    ];
  };
}
