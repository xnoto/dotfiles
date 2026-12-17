# dotfiles

Managed with [chezmoi](https://www.chezmoi.io/).

## Prerequisites

- chezmoi installed
- pre-commit installed
- age key at one of:
  - **Linux**: `~/.config/sops/age/keys.txt`
  - **macOS**: `~/Library/Application Support/sops/age/keys.txt`
- Fedora i3 desktop packages: `maim`, `slop`, `xclip`, `copyq`,
  `liberation-sans-fonts`, `liberation-mono-fonts`, and
  `liberation-serif-fonts`

## Usage

```bash
# Install pre-commit hooks (first-time only)
pre-commit install
pre-commit install --hook-type commit-msg

# Initialize chezmoi with this repo as source
make setup

# Preview a rendered apply without modifying $HOME
make

# Apply dotfiles to $HOME
make install

# Validate templates, linting, and secret decryption
make check

# Preview changes before applying
chezmoi diff --source=/path/to/this/repo
```

| Target | Behavior |
|--------|----------|
| `make` / `make build` | Render an apply as a dry-run without modifying `$HOME` |
| `make setup` / `make init` | Securely install a missing identity, then initialize chezmoi |
| `make install` | Apply dotfiles to `$HOME` |
| `make check` / `make test` | Run pre-commit hooks and verify age decryption |

## Platform handling

- **macOS**: Uses `.zprofile`, AeroSpace config; excludes `.bashrc.d/` and i3
- **Linux**: Uses `.bash_profile` → `.bashrc` → `.bashrc.d/`, i3 config; excludes `.zprofile` and AeroSpace

The Linux i3 session loads Xft settings directly from `~/.Xresources`, so font
rendering does not depend on a GNOME or KDE settings daemon. GTK 2/3/4 and
fontconfig use the Liberation family, while i3, dmenu, Alacritty, and Dunst
keep their purpose-built bitmap font configuration. Screenshot
bindings use X11-native `maim`: `Print` selects an area, `Shift+Print` captures
the desktop, and `Ctrl+Print` copies an area to the clipboard. CopyQ starts with
i3 and provides clipboard history through its clickable system tray icon.

## Container CPU budgets

The target is **two CPUs per runtime**, shared by its containers, not two
per container. With one VM or slice per runtime, the two budgets add up
to four CPUs. Each additional VM has its own budget. Explicit cgroup
parent overrides can bypass a slice. Applying dotfiles does not restart
services, resize VMs or change system files.

### macOS

- Podman: the [containers.conf](https://www.mankier.com/5/containers.conf)
  drop-in defaults new machines to two vCPUs. Check existing machines with
  `podman machine inspect`; resizing depends on the VM provider.
- Docker Desktop: set **Settings → Resources → Advanced → CPU limit** to
  **2** and apply when ready. Desktop owns its settings file.

### Fedora

Use systemd with cgroup v2 and the CPU controller enabled. A slice quota of
`200%` gives its descendants two CPUs worth of time, not CPU pinning.

- Rootless Podman: check the parent of a running container's libpod scope
  in the user manager. If it is `user.slice` and **only Podman workloads**
  use that slice, set `podmanUserSliceQuota = true` in the existing
  `[data]` section of the local chezmoi TOML configuration (create the
  section if absent). This opts in to a user-manager drop-in on the next
  apply. The quota covers **everything** in that slice, including future
  non-Podman workloads. Leave it off for a shared slice. Other parents
  bypass this quota. To undo, remove the installed
  `~/.config/systemd/user/user.slice.d/90-podman-cpu.conf` as well as the
  opt-in; ignoring a file does not remove it.
- Rootful Docker Engine with the systemd driver: an administrator must
  create `/etc/systemd/system/dockercontainers.slice` with the contents
  below and merge `"cgroup-parent": "dockercontainers.slice"` into
  `/etc/docker/daemon.json`. Check for conflicting daemon flags first.
  Limiting only `docker.service` does not cap container scopes.

  ```ini
  [Slice]
  CPUQuota=200%
  ```

Reload the relevant systemd manager after changes. Schedule any Docker
daemon restart and container recreation separately. Verify actual scope
placement and check the parent slice's `cpu.max`: quota divided by period
should equal 2 (for example, `200000 100000`). Existing containers may
retain their previous parent.

## Secrets

Secrets are encrypted with age. The encrypted file `encrypted_secrets.yaml.age` is decrypted at apply time using the platform-specific key path configured in `.chezmoi.toml.tmpl`. `make setup` creates a missing identity atomically with owner-only permissions. Secret-rendering targets use the `private_` attribute. Most shell tokens remain unexported and are injected only into their command wrappers: `ghorg` receives its clone token and `opencode_web` receives its web password. `GITHUB_MCP_TOKEN` is consumed by the mcp-gateway `bin/github` launcher after it sources `~/.shellenv`. The Cloudflare Access client ID and secret are an intentional exception: they are exported so supported agent CLIs can use them. Templates reference secrets via `include "encrypted_secrets.yaml.age" | decrypt`.

## AWS profiles

- `makeitwork` — Make IT Work Cloud AWS access. Use this profile for SOPS AWS KMS operations after the KMS recipient is configured, for example `AWS_PROFILE=makeitwork sops -e -i secrets.yaml`.

## Linting

Pre-commit hooks handle:
- Trailing whitespace and EOF fixes
- YAML validation
- Shellcheck for bash scripts
- Conventional Commits enforcement
- Chezmoi template validation
- Chezmoi doctor checks

## CI

GitHub Actions runs the full pre-commit suite on Linux and macOS using an ephemeral age identity and non-production fixture secrets. The rendered `~/.shellenv` is additionally sourced under `sh`, `zsh`, and `bash` to keep it portable across the macOS and Fedora shells. CI actions and validation tools are pinned to immutable versions or commits. External archives and checkouts have their own update and integrity policies in `.chezmoiexternal.toml.tmpl`; inspect that mapping before relying on an external source as pinned or checksummed.

## Credits

### Fonts

This repository includes the following third-party fonts:

- **Fixedsys Excelsior** (`FSEX.ttf`)
  - Source: https://github.com/kika/fixedsys
  - Original author: Darien Valentine
  - License: [CC0 1.0 Universal (Public Domain Dedication)](https://creativecommons.org/publicdomain/zero/1.0/)
  - Description: A TrueType bitmap font with programming ligatures, based on the classic Fixedsys typeface.

- **The Ultimate Oldschool PC Font Pack** (`Px437_IBM_VGA_*`)
  - Source: https://int10h.org/oldschool-pc-fonts/
  - Author: VileR
  - License: [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)
  - Description: Pixel-perfect reproductions of classic IBM VGA text mode fonts from DOS-era.
