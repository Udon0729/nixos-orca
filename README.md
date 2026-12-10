# nixos-orca

Packages [Orca](https://github.com/stablyai/orca) for NixOS and tracks its official AppImage releases by version and hash. Orca is not in nixpkgs ([stablyai/orca#20128](https://github.com/stablyai/orca/issues/20128)).

Supported system: `x86_64-linux` only.

## Requirements

- Nix flakes enabled: `nix.settings.experimental-features = [ "nix-command" "flakes" ];`
- For `services.orca-server`: `networking.firewall.enable = true;` (the module relies on it to keep the port on one interface), and a normal user with a home directory (`isNormalUser = true;`). Root and system users are rejected.

## Outputs

| Output | Contents |
| --- | --- |
| `packages.x86_64-linux.default` | Orca, including `orca-ide`, `orca-ide-desktop`, the desktop entry, and icons. |
| `nixosModules.default` | `programs.orca.enable = true;` installs the app. `services.orca-server.enable = true;` runs the always-on runtime (requires `user`). |
| `checks.x86_64-linux.vm` | Boots an X session in a VM and checks that the Orca window appears. |
| `checks.x86_64-linux.server` | Three server VMs and one client VM exercise startup, listen address, firewall, restarts, and pairing. |
| `checks.x86_64-linux.package` | Builds the Orca package. |
| `checks.x86_64-linux.existing-config` | Evaluation check for adding the module to an existing configuration, including settings that must be rejected. |
| `examples/host` | Example NixOS configuration for an ACEMAGIC Matrix Mini M1. |

## Use in an existing configuration

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nixos-orca = {
      url = "github:Udon0729/nixos-orca";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { nixpkgs, nixos-orca, ... }:
    {
      nixosConfigurations.myhost = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          nixos-orca.nixosModules.default
          ./configuration.nix
        ];
      };
    };
}
```

`programs.orca.enable` installs the desktop app; `services.orca-server.enable` runs the always-on runtime (requires `user`). Either works alone.

`programs.orca.package` overrides the package (default: `pkgs.callPackage ./package.nix { }`, the same definition as `packages.x86_64-linux.default`). `services.orca-server.package` defaults to `programs.orca.package`.

## Command names

Linux already has an `orca` command: the GNOME screen reader. GNOME, Plasma, COSMIC, and others enable `services.orca` by default, so another `orca` conflicts.

This flake follows the names used by Orca's official `.deb`:

| Command | Purpose |
| --- | --- |
| `orca-ide` | Orca CLI. Replace `orca ...` in upstream docs with `orca-ide ...` on Linux. |
| `orca-ide-desktop` | Launches the desktop app. The "Orca" desktop entry runs this. |
| `orca` | Not installed by default. |

Inside terminals opened by Orca, Orca puts its own `orca` first in `PATH`, so agents can use `orca ...` as on macOS.

To install the short command in your normal shell, disable the screen reader too:

```nix
programs.orca.shortCommand.enable = true;
services.orca.enable = false;
```

Enabling both fails at build time.

## Install on a NixOS machine

The example targets an ACEMAGIC Matrix Mini M1 (Ryzen 7 7735HS, Radeon 680M). It enables Orca, the server runtime, Tailscale, GNOME, the latest kernel, amdgpu, redistributable firmware and AMD microcode, fwupd, power-profiles-daemon, systemd-boot, NetworkManager, and a Japanese locale.

1. Boot the NixOS installer, partition the disk, and mount it at `/mnt`. If you keep Windows 11, mount the existing EFI partition at `/mnt/boot`.
2. Copy the example:

   ```sh
   nix-shell -p git --run 'git clone https://github.com/Udon0729/nixos-orca'
   cd nixos-orca
   sudo mkdir -p /mnt/etc/nixos
   sudo cp examples/host/flake.nix examples/host/configuration.nix /mnt/etc/nixos/
   ```

3. Generate `hardware-configuration.nix` on the machine. It is not in the repository; evaluation fails without it.

   ```sh
   sudo nixos-generate-config --root /mnt --show-hardware-config \
     | sudo tee /mnt/etc/nixos/hardware-configuration.nix
   ```

4. Edit `/mnt/etc/nixos/configuration.nix`: change the user `owner` (in `users.users` and `services.orca-server.user`) and the hostname `matrix-mini`. If you rename the host, also update `nixosConfigurations.matrix-mini` in `examples/host/flake.nix` and the `--flake ...#matrix-mini` argument below.
5. Install:

   ```sh
   sudo nixos-install --flake /mnt/etc/nixos#matrix-mini
   ```

6. Reboot, log in, and start "Orca" from the application list.

Do not change `system.stateVersion` after installation.

## Always-on Orca runtime

`services.orca-server` makes this machine an Orca entry point. Orca on a phone or Mac connects to this runtime, so projects, terminals, and agents keep running here even when the Mac sleeps.

- Runs `orca-ide serve --supervise` as a systemd **user** unit, `orca-server.service`, for the configured user. It does not run as root.
- Enables lingering for that user, so the unit starts at boot without a login.
- Stores state in `~/.local/state/orca-server` (mode 700), separate from the desktop app profile in `~/.config`.
- Opens the port only on `interface` (default `tailscale0`). Requires `networking.firewall.enable = true;`.
- Orca itself rejects sources other than localhost, LAN, and Tailscale (`--refuse-public`).

| Option | Default | Description |
| --- | --- | --- |
| `enable` | `false` | Enable the service. |
| `package` | `programs.orca.package` | Orca package used for the runtime. |
| `user` | required | Normal user that owns the runtime. Must have a home directory. |
| `interface` | `"tailscale0"` | Only interface where the firewall opens `port`. If `bindAddress` is unset, the server waits for and binds to this interface's IPv4 address. |
| `bindAddress` | `null` | Literal IPv4 address on `interface`. Used in pairing links, and for binding when `mobilePairing` is off. |
| `port` | `6768` | TCP port. |
| `mobilePairing` | `false` | Enable phone pairing and `orca-server pair`. |
| `openFirewall` | `true` | Open `port` on `interface` only. |

`mobilePairing` changes how Orca listens (an Orca behavior):

| `mobilePairing` | Listener | Pairing |
| --- | --- | --- |
| `false` | one address (`interface` or `bindAddress`) | Stop the unit and run `orca-server serve` once in a terminal. Phones cannot pair. |
| `true` | `0.0.0.0` | `orca-server pair` works at any time. The firewall still limits reachability to `interface`. |

`examples/host` sets `mobilePairing = true`. `orca-server` is a wrapper around `orca-ide` that targets the service profile; run it as the service user.

### Tailscale first-time setup

`examples/host` enables Tailscale. Do not commit an auth key. Authenticate once on the machine:

```sh
sudo tailscale up
tailscale ip -4
```

`orca-server.service` waits for an IPv4 address on `tailscale0` (or for `bindAddress`), and with `mobilePairing` also waits for the port to be free. If another program holds the port, the journal shows `waiting for port`. Check with:

```sh
systemctl --user status orca-server
orca-server status --json
```

For automation, set `services.tailscale.authKeyFile = "/path/to/key";`.

### Pair a phone or Mac

A pairing link grants access to the runtime. Treat it like a password.

With the phone on Tailscale, show a QR code on the machine and scan it with **Pair** in Orca Mobile:

```sh
orca-server pair --mobile --address "$(tailscale ip -4)"
```

For a Mac, create a link on the machine:

```sh
orca-server pair --address "$(tailscale ip -4)"
```

Open **Settings → Remote Orca Servers → Add Server** in Orca on the Mac and paste the link, or use the CLI:

```sh
orca environment add --name nixos --pairing-code 'orca://pair?...'
orca status --environment nixos --json
```

With `mobilePairing = false`, stop the unit and run the server once manually:

```sh
systemctl --user stop orca-server
orca-server serve --refuse-public --port 6768 --bind "$(tailscale ip -4)" --pairing-address "$(tailscale ip -4)"
systemctl --user start orca-server
```

Register the printed link on the Mac, then stop the manual process. The grant survives restarts.

Agent credentials live on the server:

```sh
orca-server account add --agent claude
orca-server account list
```

Put agent CLIs (e.g. `claude`) in the NixOS system profile or the user profile. The unit's `PATH` includes `/run/wrappers/bin`, `/etc/profiles/per-user/owner/bin`, and `/run/current-system/sw/bin`.

### After updating Orca

`nixos-rebuild switch` does not restart user units. Run `systemctl --user restart orca-server` (or reboot) to use the new Orca. Orca logs that terminals survive a restart (`terminals survive an orcad restart: yes`); restarting while agents are running is not covered by this repository's tests.

### Crash loop

Orca's supervisor restarts the runtime, and systemd restarts the unit if the whole unit exits. After 6 failures in 15 minutes, however, Orca stops restarting. The brake survives reboots and Orca updates. The journal shows `Not starting: Orca serve failed 6 times in 15 minutes`. Fix the cause, then:

```sh
systemctl --user stop orca-server
rm ~/.local/state/orca-server/serve-supervisor-brake.json
systemctl --user start orca-server
```

### Remote compute servers

To reach an existing runtime on a compute server, either add the server to the service user's `~/.ssh/config` and use it as an SSH target, or pair its runtime with `orca-server environment add`. Neither path is verified end-to-end here. Do not stop, update, or roll back an existing runtime on a compute server.

## Updates

Orca in the Nix store cannot update itself; updates arrive through this flake.

1. `.github/workflows/update.yml` checks stablyai/orca every 6 hours.
2. `scripts/update-pin.sh` rewrites the version, URL, and hash in `sources.json`.
3. The same job runs `nix flake check` (package build and VM tests) and evaluates `examples/host`.
4. Only if everything passes, the `sources.json` commit is pushed to `main`. On failure, `main` stays unchanged and GitHub emails the failure.

The workflow uses only `GITHUB_TOKEN`. Pull requests created with `GITHUB_TOKEN` do not trigger CI, so it pushes tested commits directly instead of opening a PR.

On the machine:

```sh
cd /etc/nixos
sudo nix flake update nixos-orca
sudo nixos-rebuild switch --flake .#matrix-mini
```

To run `nix flake update` daily, copy `templates/update-flake-lock.yml` to `.github/workflows/` in your system-config repository. It evaluates every host and pushes `flake.lock` if all hosts evaluate; then the machine only needs `git pull` and `nixos-rebuild switch`.

GitHub disables scheduled workflows in public repositories after 60 days without activity. While Orca keeps releasing, update commits count as activity. If it stops, use **Actions → update → Enable workflow**, or `gh workflow enable update.yml -R Udon0729/nixos-orca`. Trigger a run with `gh workflow run update.yml -R Udon0729/nixos-orca`.

## Rollback

```sh
sudo nixos-rebuild switch --rollback
```

You can also pick an earlier generation from the boot menu.

To pin a specific version, use a past commit of this repository (`git log -- sources.json`):

```sh
sudo nix flake update nixos-orca --override-input nixos-orca github:Udon0729/nixos-orca/<commit>
sudo nixos-rebuild switch --flake .#matrix-mini
```

## Local checks

| Task | Command |
| --- | --- |
| Run all checks (needs x86_64-linux and KVM) | `nix flake check -L` |
| Evaluate the example host (works on macOS) | `./scripts/eval-example-host.sh` |
| Pin the latest release | `./scripts/update-pin.sh` |
| Pin a specific release | `./scripts/update-pin.sh v1.4.271` |
| Update this flake's nixpkgs | Run `nix flake update` on a branch and open a PR |

`scripts/update-pin.sh` needs `gh`, `jq`, and `python3`. On macOS, `nix flake check` skips the `x86_64-linux` checks.

The module builds the package with the host's `pkgs`. The nixpkgs in this repository's `flake.lock` is used only by CI and the `packages` output.

## Known limitations

- A private repository requires Nix `access-tokens`; otherwise fetching the flake fails with 404.
- Orca runs inside a bubblewrap FHS environment, and processes started from its terminals run there too. Setuid commands such as `sudo` do not work there (inferred from `buildFHSEnv`, not verified).
- Do not use "Register Orca CLI" in the app. It links `~/.local/bin/orca-ide` to the Nix store, which does not work outside the FHS environment. The CLI is already available as `orca-ide`.
- The in-app update check only reports that a new version exists. Updates are applied through this flake.
- `services.orca-server` and the desktop app use separate profiles. To see the same projects in the desktop app, pair it with this machine's runtime.

## License

Orca itself is MIT-licensed. The packaging is based on [FelipeMalacarne/orca-flake](https://github.com/FelipeMalacarne/orca-flake) (MIT) but does not depend on it.
