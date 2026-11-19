{ config, lib, ... }:
let
  cfg = config.proxy;
in
{
  imports = [
    ./options.nix
    ./wireguard.nix
    ./traefik.nix
    ./certs.nix
  ];

  # Every service must point at a defined lab.
  assertions = lib.concatMap (
    kind:
    lib.mapAttrsToList (name: svc: {
      assertion = cfg.labs ? ${svc.lab};
      message = "proxy.${kind}.${name}: lab '${svc.lab}' isn't defined in proxy.labs.";
    }) cfg.${kind}
  ) [ "tcp" "udp" "https" "passthrough" ];
}
