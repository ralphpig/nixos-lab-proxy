# Secrets

Secrets live in `secrets.yaml`, encrypted with [sops](https://github.com/getsops/sops) + [age](https://github.com/FiloSottile/age). The encrypted file is safe to commit.

## How it works

- `.sops.yaml` lists the age **public keys** that can decrypt `secrets.yaml`: one per deployer, one for the server.
- Each listed key can decrypt the file on its own.
- The server's key is derived from its SSH host key (`/etc/ssh/ssh_host_ed25519_key`). Its private half never leaves the server.
- On deploy, `secrets.yaml` is copied to the host's Nix store as ciphertext. At activation the server decrypts it to `/run/secrets/<name>` (tmpfs, root-only). Nothing decrypted goes into the Nix store.
- Secrets are declared by the `proxy` module (`mod/proxy/`) from what's in `site.nix`, and used via `config.sops.secrets.<name>.path`.

Secrets the config expects:

| Key | Used for |
|---|---|
| `wireguard/<lab>/private_key` | Each lab's WireGuard private key (`wg genkey`) |
| `wireguard/<lab>/preshared_key` | Each lab's WireGuard pre-shared key (`wg genpsk`), only if `peer.presharedKey = true` |
| `cloudflare/<account>` | Each Cloudflare account's API token (Zone:Read + DNS:Edit on its domains) |

In YAML, `a/b` keys are nested:

```yaml
wireguard:
  home:
    private_key: ...
    preshared_key: ...
  lab2:
    private_key: ...
cloudflare:
  personal: ...
```

The pre-shared key must be set to the same value on the lab's side of the tunnel.

## Set up your own age key (once per deployer)

```sh
mkdir -p ~/.config/sops/age
age-keygen -o ~/.config/sops/age/keys.txt   # prints your public key (age1...)
```

Back up `keys.txt` (e.g. password manager). Never commit it.

## Get the server's age public key

```sh
ssh-keyscan <host> 2>/dev/null | ssh-to-age
```

## Edit secrets

```sh
sops secrets.yaml
```

This decrypts into your editor and re-encrypts on save. Keys for labs and Cloudflare accounts are declared automatically. For any other secret, add a YAML key and declare it in a module:

```nix
sops.secrets.my_new_secret = { };
```

## Add a new deployer

1. The new deployer runs `age-keygen` (above) and sends you their **public** key.
2. Add it to `.sops.yaml` under `keys:` and to the `age:` list in the creation rule.
3. From a machine that can already decrypt, re-encrypt the file:

   ```sh
   sops updatekeys secrets.yaml
   ```

4. Commit `.sops.yaml` and `secrets.yaml`.

They also need SSH access to the host (`NIXOS_HOST`) to run `deploy.sh`.

## Remove a deployer

Remove their key from `.sops.yaml`, run `sops updatekeys secrets.yaml`, and **rotate the secrets** (they may still have old copies of the file and key).

## If the server is reinstalled

A new SSH host key means a new age key. Update the server key in `.sops.yaml`, then run `sops updatekeys secrets.yaml`.

## Never commit

`keys.txt`, `site.nix`, `secrets/`, or any SSH private key.
