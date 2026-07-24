{
  description = "A NixOS system closure packaged as an OCI image for exe.dev";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs =
    { nixpkgs, ... }:
    let
      system = "x86_64-linux";
      ociArchitecture = "amd64";
      imageName = "nixos-exedev";
      imageVersion = "26.05";
      created = "1970-01-01T00:00:01Z";

      pkgs = import nixpkgs { inherit system; };

      nixos = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [ ./nixos/configuration.nix ];
      };

      rootfs = nixos.config.system.build.tarball;

      initBootstrap = pkgs.pkgsStatic.stdenv.mkDerivation {
        pname = "exedev-init";
        version = "1";
        src = ./bootstrap/exedev-init.c;
        dontUnpack = true;

        buildPhase = ''
          runHook preBuild
          $CC -Os -static -s -Wall -Wextra -Werror \
            -o exedev-init "$src"
          runHook postBuild
        '';

        installPhase = ''
          runHook preInstall
          install -D -m 0755 exedev-init "$out/bin/init"
          runHook postInstall
        '';
      };

      baseConfig = pkgs.writeText "nixos-exedev-oci-config.json" (
        builtins.toJSON {
          architecture = ociArchitecture;
          os = "linux";
          inherit created;
          config = {
            User = "0:0";
            WorkingDir = "/home/exedev";
            Env = [
              "HOME=/root"
              "LANG=C.UTF-8"
              "NIX_REMOTE=daemon"
              "PATH=/run/current-system/sw/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/exe.dev/bin"
              "EXEDEV=1"
            ];
            # exe.dev recognizes an image command named `init` and execs it as
            # PID 1. Use NixOS's own root-level init path for that handshake.
            Cmd = [ "/init" ];
            StopSignal = "SIGRTMIN+3";
            ExposedPorts = {
              "8000/tcp" = { };
              "9999/tcp" = { };
            };
            Labels = {
              "exe.dev/login-user" = "exedev";
              "exe.dev/install-shelley" = "true";
              "org.opencontainers.image.title" = imageName;
              "org.opencontainers.image.source" =
                "https://github.com/sammyjoyce/nixos-exedev-oci";
              "org.opencontainers.image.licenses" = "MIT";
              "org.opencontainers.image.vendor" = "Sam Joyce";
              "org.opencontainers.image.description" =
                "NixOS ${imageVersion} system closure for exe.dev";
              "org.opencontainers.image.version" = imageVersion;
            };
          };
          rootfs = {
            type = "layers";
            diff_ids = [ ];
          };
          history = [ ];
        }
      );

      ociImage = pkgs.runCommand "${imageName}-${imageVersion}.oci.tar" {
        nativeBuildInputs = with pkgs; [
          coreutils
          findutils
          gnugrep
          gnutar
          gzip
          jq
          xz
          zstd
        ];
      } ''
        set -euo pipefail
        shopt -s nullglob

        mkdir -p work/scaffold layout/blobs/sha256

        # The NixOS Docker profile emits one compressed root filesystem tarball.
        rootfsArchives=(
          ${rootfs}/tarball/*.tar
          ${rootfs}/tarball/*.tar.xz
          ${rootfs}/tarball/*.tar.gz
          ${rootfs}/tarball/*.tar.zst
        )
        if [ "''${#rootfsArchives[@]}" -ne 1 ]; then
          echo "expected exactly one NixOS rootfs archive under ${rootfs}/tarball" >&2
          printf 'found: %s\n' "''${rootfsArchives[@]:-<none>}" >&2
          exit 1
        fi

        rootfsArchive="''${rootfsArchives[0]}"
        case "$rootfsArchive" in
          *.tar)     cat "$rootfsArchive" > work/rootfs.tar ;;
          *.tar.xz)  xz -dc "$rootfsArchive" > work/rootfs.tar ;;
          *.tar.gz)  gzip -dc "$rootfsArchive" > work/rootfs.tar ;;
          *.tar.zst) zstd -dc "$rootfsArchive" > work/rootfs.tar ;;
          *)
            echo "unsupported rootfs compression: $rootfsArchive" >&2
            exit 1
            ;;
        esac

        # Preserve the NixOS rootfs tar byte-for-byte as layer 1. Layer 2 adds
        # only paths exe.dev may need before systemd's first activation pass.
        install -d \
          work/scaffold/etc \
          work/scaffold/exe.dev \
          work/scaffold/home/exedev/.config/shelley \
          work/scaffold/home/exedev/.local/bin \
          work/scaffold/usr/local/bin \
          work/scaffold/var/lib/systemd/linger
        install -m 0755 ${initBootstrap}/bin/init \
          work/scaffold/usr/local/bin/init
        : > work/scaffold/var/lib/systemd/linger/exedev

        # exe.dev starts its injected SSH service before NixOS activation.
        # Provide the login identity up front; activation replaces these with
        # the complete declarative NixOS account database during boot.
        cat > work/scaffold/etc/passwd <<'EOF'
        root:x:0:0:System administrator:/root:${pkgs.bashInteractive}/bin/bash
        sshd:x:105:65534:OpenSSH privilege separation:/run/sshd:${pkgs.shadow}/bin/nologin
        exedev:x:1000:1000:exe.dev user:/home/exedev:${pkgs.bashInteractive}/bin/bash
        nobody:x:65534:65534:Unprivileged account:/var/empty:${pkgs.shadow}/bin/nologin
        EOF
        cat > work/scaffold/etc/group <<'EOF'
        root:x:0:
        wheel:x:1:exedev
        exedev:x:1000:
        nogroup:x:65534:
        EOF
        cat > work/scaffold/etc/shadow <<'EOF'
        root:!:1::::::
        sshd:!:1::::::
        exedev:!:1::::::
        nobody:!:1::::::
        EOF
        chmod 0644 work/scaffold/etc/passwd work/scaffold/etc/group
        chmod 0640 work/scaffold/etc/shadow

        tar \
          --sort=name \
          --mtime='@1' \
          --owner=0 \
          --group=0 \
          --numeric-owner \
          --format=gnu \
          -C work/scaffold \
          -cf work/scaffold.tar \
          .

        rootfsDiffID="$(sha256sum work/rootfs.tar | cut -d' ' -f1)"
        scaffoldDiffID="$(sha256sum work/scaffold.tar | cut -d' ' -f1)"

        gzip -n -6 < work/rootfs.tar > work/rootfs.tar.gz
        gzip -n -9 < work/scaffold.tar > work/scaffold.tar.gz

        rootfsDigest="$(sha256sum work/rootfs.tar.gz | cut -d' ' -f1)"
        scaffoldDigest="$(sha256sum work/scaffold.tar.gz | cut -d' ' -f1)"
        rootfsSize="$(stat -c '%s' work/rootfs.tar.gz)"
        scaffoldSize="$(stat -c '%s' work/scaffold.tar.gz)"

        jq \
          --arg rootfsDiffID "sha256:$rootfsDiffID" \
          --arg scaffoldDiffID "sha256:$scaffoldDiffID" \
          --arg created ${pkgs.lib.escapeShellArg created} \
          --arg version ${pkgs.lib.escapeShellArg imageVersion} \
          '.rootfs.diff_ids = [$rootfsDiffID, $scaffoldDiffID]
           | .history = [
               {
                 created: $created,
                 created_by: ("NixOS " + $version + " system closure"),
                 comment: "system.build.tarball"
               },
               {
                 created: $created,
                 created_by: "exe.dev compatibility scaffold"
               }
             ]' \
          ${baseConfig} \
          | jq -cS . > work/config.json

        configDigest="$(sha256sum work/config.json | cut -d' ' -f1)"
        configSize="$(stat -c '%s' work/config.json)"

        jq -cnS \
          --arg configDigest "sha256:$configDigest" \
          --argjson configSize "$configSize" \
          --arg rootfsDigest "sha256:$rootfsDigest" \
          --argjson rootfsSize "$rootfsSize" \
          --arg scaffoldDigest "sha256:$scaffoldDigest" \
          --argjson scaffoldSize "$scaffoldSize" \
          --arg title ${pkgs.lib.escapeShellArg imageName} \
          --arg version ${pkgs.lib.escapeShellArg imageVersion} \
          '{
            schemaVersion: 2,
            mediaType: "application/vnd.oci.image.manifest.v1+json",
            config: {
              mediaType: "application/vnd.oci.image.config.v1+json",
              digest: $configDigest,
              size: $configSize
            },
            layers: [
              {
                mediaType: "application/vnd.oci.image.layer.v1.tar+gzip",
                digest: $rootfsDigest,
                size: $rootfsSize,
                annotations: {
                  "org.opencontainers.image.title": "nixos-rootfs.tar.gz"
                }
              },
              {
                mediaType: "application/vnd.oci.image.layer.v1.tar+gzip",
                digest: $scaffoldDigest,
                size: $scaffoldSize,
                annotations: {
                  "org.opencontainers.image.title": "exe-dev-scaffold.tar.gz"
                }
              }
            ],
            annotations: {
              "org.opencontainers.image.title": $title,
              "org.opencontainers.image.version": $version
            }
          }' > work/manifest.json

        manifestDigest="$(sha256sum work/manifest.json | cut -d' ' -f1)"
        manifestSize="$(stat -c '%s' work/manifest.json)"

        cp work/config.json "layout/blobs/sha256/$configDigest"
        cp work/rootfs.tar.gz "layout/blobs/sha256/$rootfsDigest"
        cp work/scaffold.tar.gz "layout/blobs/sha256/$scaffoldDigest"
        cp work/manifest.json "layout/blobs/sha256/$manifestDigest"

        jq -cnS \
          --arg manifestDigest "sha256:$manifestDigest" \
          --argjson manifestSize "$manifestSize" \
          --arg architecture ${pkgs.lib.escapeShellArg ociArchitecture} \
          --arg refName ${pkgs.lib.escapeShellArg imageVersion} \
          '{
            schemaVersion: 2,
            mediaType: "application/vnd.oci.image.index.v1+json",
            manifests: [
              {
                mediaType: "application/vnd.oci.image.manifest.v1+json",
                digest: $manifestDigest,
                size: $manifestSize,
                platform: {
                  architecture: $architecture,
                  os: "linux"
                },
                annotations: {
                  "org.opencontainers.image.ref.name": $refName
                }
              }
            ]
          }' > layout/index.json

        printf '%s\n' '{"imageLayoutVersion":"1.0.0"}' > layout/oci-layout

        tar \
          --sort=name \
          --mtime='@1' \
          --owner=0 \
          --group=0 \
          --numeric-owner \
          --format=gnu \
          -C layout \
          -cf "$out" \
          oci-layout index.json blobs
      '';
    in
    {
      nixosConfigurations.exe-dev = nixos;

      packages.${system} = {
        default = ociImage;
        inherit initBootstrap ociImage rootfs;
        nixosClosure = nixos.config.system.build.toplevel;
      };

      checks.${system} = {
        initBootstrap = initBootstrap;
        nixos = nixos.config.system.build.toplevel;
        inherit ociImage;
      };

      devShells.${system}.default = pkgs.mkShell {
        packages = with pkgs; [
          jq
          skopeo
        ];
      };
    };
}
