#!/usr/bin/env bash
set -e

if [[ -z "${NIXOS_HOST:-}" ]]; then
  echo "NIXOS_HOST environment variable must be set (user@host.domain.com)" >&2
  exit 1
fi

# Secrets are NOT synced: secrets.yaml is sops-encrypted and committed, and is
# decrypted on the host with its SSH host key. site.nix holds non-secret config only.
rsync -rv \
  --delete \
  --chmod=D700,F600 \
  --exclude='/.git/' \
  --exclude='/secrets/' \
  --rsync-path="sudo rsync" \
  ./ ${NIXOS_HOST}:/etc/nixos/

nixos-rebuild \
  --sudo \
  -I nixos-config=./configuration.nix \
  --target-host "${NIXOS_HOST}" \
  switch "$@"
