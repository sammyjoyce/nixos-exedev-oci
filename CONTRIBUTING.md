# Contributing

Thanks for helping improve the NixOS image for exe.dev.

## Before opening a pull request

1. Keep changes focused and explain any exe.dev-specific compatibility assumptions.
2. Format Nix files with `nixfmt-rfc-style`.
3. Run the project checks on an x86-64 Linux Nix builder:

   ```sh
   nix run nixpkgs#nixfmt-rfc-style -- --check flake.nix nixos/configuration.nix
   nix flake check --print-build-logs
   nix run nixpkgs#skopeo -- inspect oci-archive:result
   ```

4. Avoid committing generated OCI archives or Nix `result` symlinks.

## Pull requests

Describe:

- what changed and why;
- whether the boot, account, setup-script, or Shelley contracts changed;
- the validation performed;
- any migration or image-tag implications.

Changes to the published image should preserve a usable pinned tag and should not silently break existing exe.dev VMs.
