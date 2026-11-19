{
  ...
}:

{
  imports = [
    ./secrets.nix
    ./services/wireguard.nix
    ./services/traefik.nix
  ];
}
