# Certs are issued by NixOS's security.acme (lego + Let's Encrypt), one per
# domain, each with its Cloudflare account's token. Traefik just serves them.
{ config, lib, ... }:
let
  cfg = config.proxy;

  allDomains = lib.concatMap (account: account.domains) (lib.attrValues cfg.cloudflare);

  # One cert per domain: `domain` + `*.domain`. Never several domains on one cert.
  domainCert = account: domain: {
    inherit domain;
    extraDomainNames = [ "*.${domain}" ];
    dnsProvider = "cloudflare";
    credentialFiles.CLOUDFLARE_DNS_API_TOKEN_FILE = config.sops.secrets.${account.tokenSecret}.path;
    group = "traefik"; # so Traefik can read the key
    # Traefik doesn't notice renewed cert files, so restart it after a renewal.
    reloadServices = [ "traefik.service" ];
  };

  certsForAccount =
    name: account: map (domain: lib.nameValuePair domain (domainCert account domain)) account.domains;

  # Point Traefik at the files each cert's unit writes.
  traefikCert =
    domain:
    let
      dir = config.security.acme.certs.${domain}.directory;
    in
    {
      certFile = "${dir}/fullchain.pem";
      keyFile = "${dir}/key.pem";
    };

  # A wildcard only covers one level: *.example.com covers a.example.com, not a.b.example.com.
  coveredBy =
    certDomain: domain:
    domain == certDomain || builtins.match "[^.]+\\.${lib.escapeRegex certDomain}" domain != null;
in
{
  security.acme = lib.mkIf (allDomains != [ ]) {
    acceptTerms = true;
    defaults = {
      email = cfg.acmeEmail;
      dnsResolver = "1.1.1.1:53";
      # Renewals restart Traefik (dropping connections), so keep them in 04:00-05:00.
      renewInterval = "*-*-* 04:00:00";
      renewJitter = "1h";
    };
    certs = lib.listToAttrs (lib.concatLists (lib.mapAttrsToList certsForAccount cfg.cloudflare));
  };

  sops.secrets = lib.mapAttrs' (
    name: account:
    lib.nameValuePair account.tokenSecret {
      restartUnits = map (domain: "acme-order-renew-${domain}.service") account.domains;
    }
  ) (lib.filterAttrs (_: account: account.domains != [ ]) cfg.cloudflare);

  services.traefik.dynamicConfigOptions = lib.mkIf (allDomains != [ ]) {
    tls.certificates = map traefikCert allDomains;
  };

  assertions = [
    {
      assertion = allDomains == [ ] || cfg.acmeEmail != null;
      message = "proxy.acmeEmail must be set when proxy.cloudflare defines any domains.";
    }
    {
      assertion = lib.allUnique allDomains;
      message = "proxy.cloudflare: a domain is listed under more than one account: ${toString allDomains}";
    }
  ]
  ++ lib.mapAttrsToList (name: svc: {
    assertion = lib.any (certDomain: coveredBy certDomain svc.domain) allDomains;
    message = "proxy.https.${name}: no cert covers '${svc.domain}'. Add its domain to proxy.cloudflare.<account>.domains (wildcards cover one level only).";
  }) cfg.https;
}
