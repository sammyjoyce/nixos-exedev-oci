# NixOS for exe.dev

A reproducible, public OCI image containing a complete NixOS system closure, built specifically for [exe.dev](https://exe.dev).

The image boots NixOS with systemd as PID 1, exposes a persistent Nix store and system profile, and includes the account and metadata exe.dev needs for SSH access and Shelley integration.

[![CI](https://github.com/sammyjoyce/nixos-exedev-oci/actions/workflows/ci.yml/badge.svg)](https://github.com/sammyjoyce/nixos-exedev-oci/actions/workflows/ci.yml)
[![Publish OCI image](https://github.com/sammyjoyce/nixos-exedev-oci/actions/workflows/publish.yml/badge.svg)](https://github.com/sammyjoyce/nixos-exedev-oci/actions/workflows/publish.yml)
[![GHCR](https://img.shields.io/badge/GHCR-nixos--exedev--oci-2496ED?logo=docker)](https://github.com/sammyjoyce/nixos-exedev-oci/pkgs/container/nixos-exedev-oci)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

## Use the published image

Create an exe.dev VM from the public image:

```sh
ssh exe.dev new \
  --name=nixos \
  --image=ghcr.io/sammyjoyce/nixos-exedev-oci:latest
```

Version-pinned image:

```sh
ssh exe.dev new \
  --name=nixos \
  --image=ghcr.io/sammyjoyce/nixos-exedev-oci:26.05
```

Supply a first-boot setup script:

```sh
cat setup.sh | ssh exe.dev new \
  --name=nixos \
  --image=ghcr.io/sammyjoyce/nixos-exedev-oci:latest \
  --setup-script /dev/stdin
```

Connect using the hostname returned by exe.dev, then verify the guest:

```sh
cat /etc/os-release
readlink -f /run/current-system
nix --version
systemctl is-system-running --wait
```

## What is included

- NixOS 26.05 with systemd as PID 1.
- The complete `system.build.toplevel` closure and Nix registration data.
- A persistent, rebuildable `/nix` store and system profile.
- An `exedev` login user with UID/GID 1000 and passwordless sudo.
- `exe.dev/login-user=exedev` and `exe.dev/install-shelley=true` OCI labels.
- Shelley socket activation on `127.0.0.1:9999`.
- One-shot execution of `/exe.dev/setup` as the login user.
- A writable `/etc/nixos/configuration.nix` initialized on first boot.
- Common command-line tools for operating and customizing the guest.

This is a VM root filesystem image, not a conventional single-process application container.

## Reconfigure the VM

The image creates an editable NixOS configuration on first boot:

```sh
sudoedit /etc/nixos/configuration.nix
sudo nixos-rebuild switch
```

For pinned, flake-based management:

```sh
git clone https://github.com/sammyjoyce/nixos-exedev-oci.git
cd nixos-exedev-oci
sudo nixos-rebuild switch --flake .#exe-dev
```

## Build locally

Use an x86-64 Linux host or remote Nix builder with flakes enabled:

```sh
nix build .#ociImage --print-build-logs
```

The `result` symlink points to an uncompressed OCI-layout archive. Inspect it with Skopeo:

```sh
nix run nixpkgs#skopeo -- inspect oci-archive:result
```

Run all flake checks:

```sh
nix flake check --print-build-logs
```

Convenience commands are also available through the Makefile:

```sh
make help
make build
make inspect
make check
```

Additional flake outputs:

```sh
nix build .#nixosClosure
nix build .#rootfs
nix build .#initBootstrap
```

## Publish a custom image

Authenticate to your registry, then copy the OCI archive:

```sh
export IMAGE=ghcr.io/your-user/your-image
export TAG=latest

nix run nixpkgs#skopeo -- copy \
  oci-archive:result \
  "docker://$IMAGE:$TAG"
```

The repository publishing workflow automatically publishes:

- `latest` and `26.05` from `main`.
- `sha-<commit>` for every published commit.
- A version tag for Git tags matching `v*`.

GitHub package visibility is managed separately from repository visibility. After the first publish, ensure the package is public in its GHCR package settings.

## Local smoke test

Load the image into Docker:

```sh
nix run nixpkgs#skopeo -- copy \
  oci-archive:result \
  docker-daemon:nixos-exedev:latest
```

Then start it with the privileges systemd requires:

```sh
docker run --rm --privileged \
  --cgroupns=host \
  -it nixos-exedev:latest
```

This only validates basic startup. exe.dev provides its own VM lifecycle and SSH integration.

## Repository layout

```text
.
├── .github/workflows/
│   ├── ci.yml
│   └── publish.yml
├── bootstrap/exedev-init.c
├── nixos/configuration.nix
├── flake.lock
├── flake.nix
└── Makefile
```

The OCI archive is assembled directly from the NixOS system tarball. A small compatibility layer adds the account database and directories exe.dev needs before NixOS activation completes.

## Scope and compatibility

The project currently targets `x86_64-linux` and emits OCI architecture `amd64`. Keep the Nix system and OCI architecture values aligned when adding another platform.

The in-guest OpenSSH daemon is deliberately disabled because exe.dev supplies the SSH login path configured by the OCI image label.

## Contributing and security

Bug reports and focused pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) before submitting changes.

Please report security issues privately as described in [SECURITY.md](SECURITY.md).

## References

- [exe.dev custom image properties and setup scripts](https://exe.dev/docs/customization)
- [exe.dev private registry authentication](https://exe.dev/docs/private-image)
- [exeuntu reference image](https://github.com/boldsoftware/exeuntu)
- [NixOS Docker image module](https://github.com/NixOS/nixpkgs/blob/nixos-26.05/nixos/modules/virtualisation/docker-image.nix)
- [NixOS Docker container profile](https://github.com/NixOS/nixpkgs/blob/nixos-26.05/nixos/modules/profiles/docker-container.nix)

## License

MIT
