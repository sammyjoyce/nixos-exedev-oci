# NixOS OCI image for exe.dev

This flake packages a complete NixOS 26.05 system closure as an OCI image archive for exe.dev. It is a systemd-based VM root filesystem, not a conventional single-process application container.

## Included

- NixOS `system.build.toplevel`, its complete `/nix/store` closure, and Nix path-registration data.
- A static `/usr/local/bin/init` bootstrap named for exe.dev's init dispatcher.
- An `exedev` login user at UID/GID 1000 with passwordless sudo.
- OCI labels `exe.dev/login-user=exedev` and `exe.dev/install-shelley=true`.
- Shelley socket activation on `127.0.0.1:9999`.
- One-shot execution of `/exe.dev/setup` as `exedev`.
- A writable `/etc/nixos/configuration.nix` created on first boot.
- Outputs for the OCI archive, raw NixOS rootfs tarball, system closure, and init bootstrap.

## Build

Use a Linux x86-64 Nix builder with flakes enabled:

```sh
nix flake lock
nix build .#ociImage --print-build-logs
```

`result` is an uncompressed OCI-layout tar archive. Inspect it with Skopeo:

```sh
nix run nixpkgs#skopeo -- inspect oci-archive:result
```

Other outputs:

```sh
nix build .#nixosClosure
nix build .#rootfs
nix build .#initBootstrap
```

Run all build checks:

```sh
nix flake check --print-build-logs
```

## Push to a registry

For GHCR or another registry, authenticate first and copy the OCI archive:

```sh
export IMAGE=ghcr.io/OWNER/nixos-exedev
export TAG=26.05

nix run nixpkgs#skopeo -- copy \
  oci-archive:result \
  "docker://$IMAGE:$TAG"
```

The included GitHub Actions workflow builds the image and publishes the `26.05` and `latest` tags to GHCR when run manually or when a `v*` Git tag is pushed.

## Create an exe.dev VM

For a public image:

```sh
ssh exe.dev new \
  --name=nixos \
  --image=ghcr.io/OWNER/nixos-exedev:26.05
```

For a private GHCR image, use a classic personal access token with package-read permission:

```sh
ssh exe.dev new \
  --name=nixos \
  --image=ghcr.io/OWNER/nixos-exedev:26.05 \
  --registry-auth="OWNER:$GHCR_READ_TOKEN"
```

Supply a first-boot setup script:

```sh
cat setup.sh | ssh exe.dev new \
  --name=nixos \
  --image=ghcr.io/OWNER/nixos-exedev:26.05 \
  --setup-script /dev/stdin
```

Verify the VM:

```sh
ssh nixos.exe.xyz 'cat /etc/os-release'
ssh nixos.exe.xyz 'readlink -f /run/current-system'
ssh nixos.exe.xyz 'nix --version'
ssh nixos.exe.xyz 'systemctl is-system-running --wait || true'
```

## Reconfigure the running VM

The Docker-container profile includes Nix path registration and establishes the system profile. On first boot this project also copies its source configuration into a regular writable file:

```sh
ssh nixos.exe.xyz
sudoedit /etc/nixos/configuration.nix
sudo nixos-rebuild switch
```

For pinned flake-based management, clone this project inside the VM and run:

```sh
sudo nixos-rebuild switch --flake .#exe-dev
```

The static init bootstrap prefers `/nix/var/nix/profiles/system/init`, then falls back to the image's `/init`, so subsequent starts use the current system generation. The NixOS Docker profile also updates `/init` when switching configurations.

## Local smoke test

Load the archive into Docker:

```sh
nix run nixpkgs#skopeo -- copy \
  oci-archive:result \
  docker-daemon:nixos-exedev:26.05
```

Then run systemd with the required privileges:

```sh
docker run --rm --privileged \
  --cgroupns=host \
  -it nixos-exedev:26.05
```

This is only a smoke test; exe.dev supplies its own runtime and VM lifecycle.

## Customize

Edit `nixos/configuration.nix` to add packages, services, users, or application configuration. The in-guest OpenSSH daemon is deliberately disabled because exe.dev supplies the SSH login path configured by the OCI label.

The project currently targets `x86_64-linux` and emits OCI architecture `amd64`. Keep the Nix system and OCI architecture values in sync if targeting another architecture.

## Layout

```text
.
├── .github/workflows/publish.yml
├── bootstrap/exedev-init.c
├── flake.nix
├── Makefile
└── nixos/configuration.nix
```

The OCI archive is assembled directly from NixOS's system tarball. The original rootfs tar stream becomes the first layer, preserving store paths and metadata; a second small layer adds the static init bootstrap and directories exe.dev may need before systemd activation.

## Upstream references

- exe.dev custom image properties and setup scripts: <https://exe.dev/docs/customization>
- exe.dev private registry authentication: <https://exe.dev/docs/private-image>
- exeuntu reference image: <https://github.com/boldsoftware/exeuntu>
- NixOS Docker image module: <https://github.com/NixOS/nixpkgs/blob/nixos-26.05/nixos/modules/virtualisation/docker-image.nix>
- NixOS Docker container profile: <https://github.com/NixOS/nixpkgs/blob/nixos-26.05/nixos/modules/profiles/docker-container.nix>
