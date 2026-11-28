# Stand-in for site.nix, which is gitignored and so invisible to the flake.
# Lets the flake (and editor completion) evaluate options, but refuses to build
# so a deploy without the real site.nix can't wipe the host's config.
{
  assertions = [
    {
      assertion = false;
      message = "site.nix was not passed in. Deploy with ./deploy.sh, or add `--override-input site path:./site.nix`.";
    }
  ];
}
