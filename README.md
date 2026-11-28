## My NixOS lab proxy

A cloud proxy that forwards any traffic to my downstream labs over Wireguard tunnels.

The intent is for this to act as a single entrypoint / DMZ for any publicly exposed services in any of my labs. It does simple TCP/UDP forwarding, can terminates TLS with ACME certs via Cloudflare DNS Challenge, or simply forward HTTPS without terminating TLS.

#### Structure

- `flake.nix`: entry point. Pins nixpkgs (`nixos-26.11`) and sops-nix in `flake.lock`, and defines `nixosConfigurations.nixos-lab-proxy`.
- `configuration.nix`: DigitalOcean setup, `stateVersion`, imports the modules below.
- `site.nix`: **this site's values** (labs, services, domains, SSH keys). Not committed, so the flake takes it as the `site` input (`--override-input site path:./site.nix`, done by `deploy.sh`).
- `site.placeholder.nix`: the locked default for the `site` input. It refuses to build, so forgetting the override can't deploy an empty config.
- `mod/base.nix`: general host setup (ssh, nh, neovim, packages).
- `mod/sops.nix`: sops-nix settings (the module comes from the flake input).
- `mod/proxy/`: the `proxy` module.
  - `options.nix`: the schema, with a description for every option. Start here.
  - `wireguard.nix`: one WireGuard interface per lab.
  - `traefik.nix`: Traefik entrypoints, routers and services generated from `tcp` / `udp` / `https`.
  - `certs.nix`: one Let's Encrypt cert per domain via `security.acme` (Cloudflare DNS-01).
- `build/digital-ocean-image.nix`: `nix-build build/digital-ocean-image.nix` builds a base NixOS image for DigitalOcean.

#### site.nix

`site.nix` is a NixOS module. Mistakes such as a typo in an option name, a wrong type, an unknown lab, a duplicate port, or a domain no cert covers fail the build with a message naming the option.

```nix
{
  users.users.root.openssh.authorizedKeys.keys = [ "ssh-ed25519 ..." ];

  proxy = {
    acmeEmail = "you@example.com";

    # A lab is one WireGuard tunnel. Private key: sops key `wireguard/<lab>/private_key`.
    labs.home = {
      address = "10.65.99.2/29";      # this proxy's tunnel address
      defaultHost = "10.65.10.100";   # default backend for services in this lab
      peer = {
        endpoint = "home.example.com:51820";
        publicKey = "...";
        presharedKey = true;          # optional; sops key `wireguard/<lab>/preshared_key`
        allowedIPs = [ "10.65.10.0/24" "10.65.99.1/32" ];
      };
    };

    # One cert per domain (domain + *.domain). Token: sops key `cloudflare/<account>`.
    cloudflare.personal.domains = [ "domain-a.com" "domain-b.com" ];

    tcp.minecraft = { lab = "home"; port = 25565; };
    udp.factorio  = { lab = "home"; port = 34197; };
    https.blog    = { lab = "home"; domain = "blog.domain-a.com"; port = 8080; };   # TLS terminated here
    passthrough.nas = { lab = "home"; domain = "nas.domain-c.com"; };             # backend terminates TLS (port 443)
  };
}
```

- **New service:** one line under `tcp`, `udp`, `https` or `passthrough`. `passthrough` needs no cert here; the hostname is read from the TLS handshake (SNI) and the still-encrypted stream goes to the backend.
- **New lab:** a `labs.<name>` block, plus `wireguard.<name>.private_key` (and `preshared_key` if used) in `secrets.yaml`.
- **New domain:** add it to a `cloudflare.<account>.domains` list (plus `cloudflare.<account>` in `secrets.yaml` for a new account).

Cert renewals restart Traefik, which drops game connections, so renewals run between 04:00 and 05:00.

#### Editor completion (nixd)

To get completion and hover docs for `proxy.*` in `site.nix`, add this to your editor's nixd settings:

```json
{
  "options": {
    "lab-proxy": {
      "expr": "(builtins.getFlake \"/home/ralphpig/dev/nixos-lab-proxy\").nixosConfigurations.nixos-lab-proxy.options"
    }
  }
}
```

#### Secrets

Stored encrypted in `secrets.yaml` (sops-nix); see `SECRETS.md`.

#### Deploy

`NIXOS_HOST=user@host ./deploy.sh`. The system is built locally from the flake (nixpkgs pinned by `flake.lock`) and copied to the host; nothing is copied to `/etc/nixos`. Extra arguments go to `nixos-rebuild`.

To update nixpkgs and sops-nix: `nix flake update`. To check a build without deploying:

```sh
nix build .#nixosConfigurations.nixos-lab-proxy.config.system.build.toplevel --override-input site path:./site.nix
```
