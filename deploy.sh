#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${NIXOS_HOST:-}" ]]; then
  echo "NIXOS_HOST environment variable must be set (user@host.domain.com)" >&2
  exit 1
fi

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ ! -f "$here/site.nix" ]]; then
  echo "$here/site.nix not found (see README.md)" >&2
  exit 1
fi

# Built locally from the flake (pinned by flake.lock), then copied to the host.
# site.nix is gitignored, so it's passed in as the `site` input.
# secrets.yaml stays encrypted in the closure; the host decrypts it with its SSH host key.
nixos-rebuild switch \
  --flake "$here#nixos-lab-proxy" \
  --override-input site "path:$here/site.nix" \
  --target-host "$NIXOS_HOST" \
  --sudo \
  "$@"
