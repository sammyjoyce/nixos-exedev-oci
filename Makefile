SHELL := /usr/bin/env bash

IMAGE ?= ghcr.io/sammyjoyce/nixos-exedev-oci
TAG ?= latest

.DEFAULT_GOAL := help

.PHONY: help build closure rootfs bootstrap check inspect load push clean

help:
	@printf '%s\n' \
		'build      Build the OCI archive' \
		'check      Evaluate and build all flake checks' \
		'inspect    Inspect the built archive with Skopeo' \
		'load       Load the image into the local Docker daemon' \
		'push       Push IMAGE:TAG with Skopeo' \
		'closure    Build the NixOS system closure' \
		'rootfs     Build the raw NixOS root filesystem tarball' \
		'bootstrap  Build the exe.dev init bootstrap' \
		'clean      Remove local Nix result symlinks'

build:
	nix build .#ociImage --print-build-logs

closure:
	nix build .#nixosClosure --print-build-logs

rootfs:
	nix build .#rootfs --print-build-logs

bootstrap:
	nix build .#initBootstrap --print-build-logs

check:
	nix flake check --print-build-logs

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

clean:
	rm -f result result-*
