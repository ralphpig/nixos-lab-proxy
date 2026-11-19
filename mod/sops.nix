{ ... }:

let
  # Not pinned: always the latest sops-nix master (cached by Nix for ~1 hour).
  sops-nix = fetchTarball "https://github.com/Mic92/sops-nix/archive/master.tar.gz";
in
{
  imports = [ "${sops-nix}/modules/sops" ];

  sops = {
    # Encrypted file, safe to commit. Edit with: sops secrets.yaml
    defaultSopsFile = ../secrets.yaml;
    # Decryption key is derived from the host's SSH ed25519 key (see .sops.yaml).
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
    age.generateKey = false;

    # Decrypted at activation to /run/secrets (tmpfs, root-only), never in the Nix store.
    # Individual secrets are declared by the proxy module (WireGuard keys, Cloudflare tokens).
  };
}
