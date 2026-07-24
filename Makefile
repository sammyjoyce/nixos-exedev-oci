SHELL := /bin/bash

IMAGE ?= ghcr.io/OWNER/nixos-exedev
TAG ?= 26.05

.PHONY: build closure rootfs bootstrap inspect load push check clean

build:
	nix build .#ociImage --print-build-logs

closure:
	nix build .#nixosClosure --print-build-logs

rootfs:
	nix build .#rootfs --print-build-logs

bootstrap:
	nix build .#initBootstrap --print-build-logs

inspect: build
	nix run nixpkgs#skopeo -- inspect oci-archive:result

load: build
	nix run nixpkgs#skopeo -- copy \
		oci-archive:result \
		docker-daemon:nixos-exedev:$(TAG)

push: build
	nix run nixpkgs#skopeo -- copy \
		oci-archive:result \
		docker://$(IMAGE):$(TAG)

check:
	nix flake check --print-build-logs

clean:
	rm -f result result-*
