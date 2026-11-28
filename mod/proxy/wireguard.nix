{ config, lib, ... }:
let
  cfg = config.proxy;

  # One WireGuard interface per lab. This proxy always initiates the
  # connection, so it has no fixed listen port and no open firewall port.
  tunnel = name: lab: {
    ips = [ lab.address ];
    privateKeyFile = config.sops.secrets.${lab.privateKeySecret}.path;
    peers = [
      (
        {
          inherit (lab.peer) endpoint publicKey allowedIPs;
          persistentKeepalive = 25;
        }
        // lib.optionalAttrs lab.peer.presharedKey {
          presharedKeyFile = config.sops.secrets.${lab.peer.presharedKeySecret}.path;
        }
      )
    ];
  };

  # Each tunnel's keys, from secrets.yaml. A key change restarts the tunnel.
  secrets =
    name: lab:
    let
      secret = {
        restartUnits = [ "wireguard-${lab.interface}.service" ];
      };
    in
    [ (lib.nameValuePair lab.privateKeySecret secret) ]
    ++ lib.optional lab.peer.presharedKey (lib.nameValuePair lab.peer.presharedKeySecret secret);
in
{
  networking.wireguard.interfaces = lib.mapAttrs' (
    name: lab: lib.nameValuePair lab.interface (tunnel name lab)
  ) cfg.labs;

  sops.secrets = lib.listToAttrs (lib.concatLists (lib.mapAttrsToList secrets cfg.labs));

  assertions = lib.mapAttrsToList (name: lab: {
    assertion = lib.stringLength lab.interface <= 15;
    message = "proxy.labs.${name}: interface name '${lab.interface}' is longer than 15 characters.";
  }) cfg.labs;
}
