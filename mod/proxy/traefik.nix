{ config, lib, ... }:
let
  cfg = config.proxy;

  # A service's backend IP: its own `host`, or its lab's `defaultHost`.
  backendHost = svc: if svc.host != null then svc.host else cfg.labs.${svc.lab}.defaultHost;

  # Port 443 is needed for terminated HTTPS and for passthrough.
  hasHttps = cfg.https != { } || cfg.passthrough != { };

  # Settings shared by every service.
  common = {
    enable = true;
    staticConfigOptions = {
      log.level = "INFO";
      accessLog = { };
      api = {
        dashboard = false;
        insecure = false;
      };
    };
  };

  # Drop request headers whose names alias another header (X_Forwarded_For,
  # X.Real.Ip, ...). Some backends (PHP, CGI, nginx) read them as the header they
  # alias, which would let a client spoof the headers Traefik sets.
  aliasHeadersStrategy = "delete";

  # HTTPS setup, only included when there are https services.
  # Certs come from security.acme (see certs.nix), not from Traefik's own ACME.
  httpsBase = {
    staticConfigOptions.entryPoints = {
      # Port 80 only redirects to 443.
      web = {
        address = ":80";
        http.redirections.entryPoint = {
          to = "websecure";
          scheme = "https";
        };
        http.aliasHeadersStrategy = aliasHeadersStrategy;
      };
      # TLS on for every router here; the cert is picked by hostname (SNI).
      websecure = {
        address = ":443";
        http.tls = { };
        http.aliasHeadersStrategy = aliasHeadersStrategy;
      };
    };
    dynamicConfigOptions.http.serversTransports.insecure.insecureSkipVerify = true;
  };

  # Raw TCP: its own entrypoint on `port`, forwarded as-is.
  tcpForward = name: svc: {
    staticConfigOptions.entryPoints.${name} = {
      address = ":${toString svc.port}/tcp";
      # No effect on raw TCP (nothing is parsed as HTTP); set only so Traefik
      # doesn't warn about every TCP entrypoint at startup.
      http.aliasHeadersStrategy = aliasHeadersStrategy;
    };
    dynamicConfigOptions.tcp = {
      routers.${name} = {
        entryPoints = [ name ];
        rule = "HostSNI(`*`)"; # the only valid rule for non-TLS TCP
        service = name;
      };
      services.${name}.loadBalancer.servers = [
        { address = "${backendHost svc}:${toString svc.targetPort}"; }
      ];
    };
  };

  # Raw UDP: same idea, but UDP routers have no rule.
  udpForward = name: svc: {
    staticConfigOptions.entryPoints.${name}.address = ":${toString svc.port}/udp";
    dynamicConfigOptions.udp = {
      routers.${name} = {
        entryPoints = [ name ];
        service = name;
      };
      services.${name}.loadBalancer.servers = [
        { address = "${backendHost svc}:${toString svc.targetPort}"; }
      ];
    };
  };

  # HTTPS: TLS ends here, then the request goes to the backend over http(s).
  httpsRoute =
    name: svc:
    let
      scheme = if svc.backendTls == "none" then "http" else "https";
      rule =
        "Host(`${svc.domain}`)"
        + lib.optionalString (svc.pathPrefix != null) " && PathPrefix(`${svc.pathPrefix}`)";
    in
    {
      # Only emit `middlewares` when there is one: Traefik rejects the whole
      # dynamic config file if it contains an empty `[http.middlewares]` table.
      dynamicConfigOptions.http = {
        routers.${name} = {
          entryPoints = [ "websecure" ];
          inherit rule;
          service = name;
        }
        // lib.optionalAttrs svc.stripPrefix {
          middlewares = [ "${name}-strip" ];
        };
        services.${name}.loadBalancer = {
          servers = [ { url = "${scheme}://${backendHost svc}:${toString svc.port}"; } ];
        }
        // lib.optionalAttrs (svc.backendTls == "insecure") {
          serversTransport = "insecure";
        };
      }
      // lib.optionalAttrs svc.stripPrefix {
        middlewares."${name}-strip".stripPrefix.prefixes = [ svc.pathPrefix ];
      };
    };

  # TLS passthrough: matched by hostname (SNI) on 443 and forwarded still
  # encrypted. TCP routers are checked before HTTP routers, so these win for
  # their hostname and everything else on 443 falls through to `https`.
  tlsPassthrough = name: svc: {
    dynamicConfigOptions.tcp = {
      routers.${name} = {
        entryPoints = [ "websecure" ];
        rule = "HostSNI(`${svc.domain}`)";
        tls.passthrough = true;
        service = name;
      };
      services.${name}.loadBalancer.servers = [
        { address = "${backendHost svc}:${toString svc.port}"; }
      ];
    };
  };

  # Hostnames claimed on 443, for the duplicate-hostname check.
  passthroughDomains = lib.mapAttrsToList (_: svc: svc.domain) cfg.passthrough;
  httpsDomains = lib.mapAttrsToList (_: svc: svc.domain) cfg.https;

  # "25565/tcp", "34197/udp", ... for the duplicate-port check.
  publicPorts =
    lib.optionals hasHttps [
      "80/tcp"
      "443/tcp"
    ]
    ++ lib.mapAttrsToList (_: svc: "${toString svc.port}/tcp") cfg.tcp
    ++ lib.mapAttrsToList (_: svc: "${toString svc.port}/udp") cfg.udp;

  entryPointNames =
    lib.optionals hasHttps [
      "web"
      "websecure"
    ]
    ++ lib.attrNames cfg.tcp
    ++ lib.attrNames cfg.udp;
in
{
  services.traefik = lib.mkMerge (
    [ common ]
    ++ lib.optional hasHttps httpsBase
    ++ lib.mapAttrsToList tcpForward cfg.tcp
    ++ lib.mapAttrsToList udpForward cfg.udp
    ++ lib.mapAttrsToList httpsRoute cfg.https
    ++ lib.mapAttrsToList tlsPassthrough cfg.passthrough
  );

  networking.firewall.allowedTCPPorts =
    lib.optionals hasHttps [
      80
      443
    ]
    ++ lib.mapAttrsToList (_: svc: svc.port) cfg.tcp;
  networking.firewall.allowedUDPPorts = lib.mapAttrsToList (_: svc: svc.port) cfg.udp;

  assertions = [
    {
      assertion = lib.allUnique publicPorts;
      message = "proxy: two services use the same public port: ${toString publicPorts}";
    }
    {
      # tcp/udp service names become Traefik entrypoint names, which share one namespace.
      assertion = lib.allUnique entryPointNames;
      message = "proxy: tcp/udp service names must be unique and not 'web' or 'websecure': ${toString entryPointNames}";
    }
    {
      # tcp and passthrough both become Traefik TCP routers, which share one namespace.
      assertion = lib.allUnique (lib.attrNames cfg.tcp ++ lib.attrNames cfg.passthrough);
      message = "proxy: a tcp and a passthrough service have the same name.";
    }
    {
      assertion = lib.allUnique passthroughDomains;
      message = "proxy.passthrough: a hostname is used twice: ${toString passthroughDomains}";
    }
    {
      assertion = lib.intersectLists passthroughDomains httpsDomains == [ ];
      message = "proxy: hostname(s) in both https and passthrough: ${toString (lib.intersectLists passthroughDomains httpsDomains)}";
    }
  ];
}
