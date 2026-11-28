# The sops-nix module itself comes from the flake input (see flake.nix).
{ ... }:

{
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
