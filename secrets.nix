{
  ...
}:

let
  # Pinned so the build is reproducible and the fetched code is verified.
  sops-nix = fetchTarball {
    url = "https://github.com/Mic92/sops-nix/archive/89a234ce2daf6e568a7d4b4fe250afdd23d84e20.tar.gz";
    sha256 = "05wfngv0x0q219m87m6y97lgfscaa3pjqmxixb11fni3sc33hlb6";
  };
in
{
  imports = [ "${sops-nix}/modules/sops" ];

  sops = {
    # Encrypted file, safe to commit. Edit with: sops secrets.yaml
    defaultSopsFile = ./secrets.yaml;
    # Decryption key is derived from the host's SSH ed25519 key (see .sops.yaml).
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
    age.generateKey = false;

    # Decrypted at activation to /run/secrets (tmpfs, root-only), never in the Nix store.
    secrets.wireguard_private_key = {
      restartUnits = [ "wireguard-wg0.service" ];
    };
  };
}
