{
  description = "NixOS lab proxy";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # This site's values. site.nix is gitignored, so a git flake can't see it;
    # deploy.sh overrides this with `--override-input site path:./site.nix`.
    # The locked default is a placeholder that fails the build if used.
    site = {
      url = "path:./site.placeholder.nix";
      flake = false;
    };
  };

  outputs =
    {
      nixpkgs,
      sops-nix,
      site,
      ...
    }:
    {
      nixosConfigurations.nixos-lab-proxy = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          sops-nix.nixosModules.sops
          ./configuration.nix
          "${site}"
        ];
      };
    };
}
