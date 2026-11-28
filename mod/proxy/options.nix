# The proxy schema. Values are set in ../../site.nix.
{ lib, ... }:
let
  inherit (lib) mkOption types;

  # Fields every proxied service has.
  backendOptions = {
    lab = mkOption {
      type = types.str;
      example = "home";
      description = "Name of the lab (in `proxy.labs`) whose tunnel the backend is reached through.";
    };
    host = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "10.65.10.50";
      description = "Backend IP. Defaults to the lab's `defaultHost`.";
    };
  };

  # Raw TCP/UDP: a public port forwarded to a backend port.
  portForward = types.submodule (
    { config, ... }:
    {
      options = backendOptions // {
        port = mkOption {
          type = types.port;
          description = "Public port on the proxy.";
        };
        targetPort = mkOption {
          type = types.port;
          default = config.port;
          defaultText = lib.literalExpression "port";
          description = "Port on the backend. Defaults to `port`.";
        };
      };
    }
  );

  # HTTPS: TLS is terminated on the proxy, then forwarded to the backend.
  httpsService = types.submodule {
    options = backendOptions // {
      domain = mkOption {
        type = types.str;
        example = "photos.example.com";
        description = ''
          Hostname to route. Must be covered by a cert from `proxy.cloudflare`:
          either one of its domains, or one label below it (wildcard).
        '';
      };
      port = mkOption {
        type = types.port;
        description = "Port on the backend.";
      };
      pathPrefix = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "/api";
        description = ''
          Only route requests under this path. Several services can share a
          domain with different prefixes; the longest matching rule wins.
        '';
      };
      stripPrefix = mkOption {
        type = types.bool;
        default = false;
        description = "Remove `pathPrefix` from the path before forwarding.";
      };
      backendTls = mkOption {
        type = types.enum [
          "none"
          "verify"
          "insecure"
        ];
        default = "none";
        description = ''
          How to talk to the backend: `none` = plain http, `verify` = https,
          `insecure` = https without verifying the backend's certificate.
        '';
      };
    };
  };

  # TLS passthrough: routed by hostname (SNI), still encrypted; the backend terminates TLS.
  passthroughService = types.submodule {
    options = backendOptions // {
      domain = mkOption {
        type = types.str;
        example = "app.example.com";
        description = ''
          Hostname to route, matched against the TLS SNI. The proxy needs no cert
          for it; the backend serves its own.
        '';
      };
      port = mkOption {
        type = types.port;
        default = 443;
        description = "Port on the backend where it terminates TLS.";
      };
    };
  };

  # A lab is one WireGuard tunnel to one remote network.
  lab = types.submodule (
    { name, ... }:
    {
      options = {
        interface = mkOption {
          type = types.str;
          default = "wg-${name}";
          defaultText = lib.literalExpression ''"wg-<lab name>"'';
          description = "WireGuard interface name (max 15 characters).";
        };
        address = mkOption {
          type = types.str;
          example = "10.65.99.2/29";
          description = "This proxy's address on the tunnel, with prefix length.";
        };
        defaultHost = mkOption {
          type = types.str;
          example = "10.65.10.100";
          description = "Default backend IP for services in this lab.";
        };
        privateKeySecret = mkOption {
          type = types.str;
          default = "wireguard/${name}/private_key";
          defaultText = lib.literalExpression ''"wireguard/<lab name>/private_key"'';
          description = "sops key in secrets.yaml holding this tunnel's private key.";
        };
        peer = {
          endpoint = mkOption {
            type = types.str;
            example = "home.example.com:51820";
            description = "The lab's WireGuard endpoint, host:port.";
          };
          publicKey = mkOption {
            type = types.str;
            description = "The lab's WireGuard public key.";
          };
          presharedKey = mkOption {
            type = types.bool;
            default = false;
            description = ''
              Use a pre-shared key with this peer. Both ends of the tunnel must
              set the same key, or the tunnel won't come up.
            '';
          };
          presharedKeySecret = mkOption {
            type = types.str;
            default = "wireguard/${name}/preshared_key";
            defaultText = lib.literalExpression ''"wireguard/<lab name>/preshared_key"'';
            description = "sops key in secrets.yaml holding the pre-shared key. Only used when `presharedKey` is true.";
          };
          allowedIPs = mkOption {
            type = types.listOf types.str;
            example = [
              "10.65.10.0/24"
              "10.65.99.1/32"
            ];
            description = "Networks reached through this tunnel. Must not overlap with other labs.";
          };
        };
      };
    }
  );

  # One Cloudflare account (API token), and the domains it can issue certs for.
  cloudflareAccount = types.submodule (
    { name, ... }:
    {
      options = {
        tokenSecret = mkOption {
          type = types.str;
          default = "cloudflare/${name}";
          defaultText = lib.literalExpression ''"cloudflare/<account name>"'';
          description = "sops key in secrets.yaml holding the API token (needs Zone:Read + DNS:Edit on every domain).";
        };
        domains = mkOption {
          type = types.listOf types.str;
          default = [ ];
          example = [
            "example.com"
            "example.net"
          ];
          description = ''
            Each domain gets its own cert covering `domain` and `*.domain`.
            Domains are never combined on one cert.
          '';
        };
      };
    }
  );
in
{
  options.proxy = {
    acmeEmail = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "Let's Encrypt account email. Required once any cert is defined.";
    };

    labs = mkOption {
      type = types.attrsOf lab;
      default = { };
      description = "WireGuard tunnels to remote labs.";
    };

    cloudflare = mkOption {
      type = types.attrsOf cloudflareAccount;
      default = { };
      description = "Cloudflare accounts used for DNS-01 certs.";
    };

    tcp = mkOption {
      type = types.attrsOf portForward;
      default = { };
      description = "Raw TCP port forwards.";
    };

    udp = mkOption {
      type = types.attrsOf portForward;
      default = { };
      description = "Raw UDP port forwards.";
    };

    https = mkOption {
      type = types.attrsOf httpsService;
      default = { };
      description = "HTTPS services, with TLS terminated on this proxy.";
    };

    passthrough = mkOption {
      type = types.attrsOf passthroughService;
      default = { };
      description = ''
        TLS passthrough on port 443: forwarded still encrypted, by hostname,
        to a backend that terminates TLS itself.
      '';
    };
  };
}
