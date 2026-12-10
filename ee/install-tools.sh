#!/bin/sh
# Installs the pinned command-line tools of the execution environment (ADR-0006), each one checked
# against a SHA-256 recorded here. Linux x86_64 only. Change a version: change its URL and its SHA-256.
set -eu
case "${1:-}" in -h|--help) echo "usage: $0: install tofu, oc, openshift-install, helm and aws-cli into /usr/local (image build only)"; exit 0 ;; esac
[ "$(uname -m)" = x86_64 ] || { echo "only x86_64 is supported" >&2; exit 1; }

TOFU_VERSION=1.13.11
TOFU_SHA256=a1a6709a90d0e83a8ad8108df9a1aeec7e9d33127670e5a4ccbe244125a79e44
OCP_VERSION=4.22.24
OC_SHA256=b7144f6c7a73eaecf31279baeda31acf82afa1785b967e08f6857cc5cefbe4de
OPENSHIFT_INSTALL_SHA256=8a848fb432604348cb1bbb81b39ba5611d807779c87fcbf8324c276a458d92b6
HELM_VERSION=3.22.2
HELM_SHA256=ceb5ab7ba9f8e973a79c23fe68b5932dbf4f943cb2de0679aaf54e68794a9ffd
# AWS publishes a PGP signature, not a SHA-256: this one was computed when the version was chosen (2026-12-10).
AWSCLI_VERSION=2.35.6
AWSCLI_SHA256=d0f7ec7d325c5e24ea63dce6aebea72e9326eb18cf83727a71c0a81359e5da04

MIRROR=https://mirror.openshift.com/pub/openshift-v4/clients/ocp/$OCP_VERSION
work=$(mktemp -d)
cd "$work"

fetch() { # url sha256 file
  curl -sSfL -o "$3" "$1"
  echo "$2  $3" | sha256sum -c -
}

fetch "https://github.com/opentofu/opentofu/releases/download/v$TOFU_VERSION/tofu_${TOFU_VERSION}_linux_amd64.tar.gz" "$TOFU_SHA256" tofu.tar.gz
tar -xzf tofu.tar.gz -C /usr/local/bin tofu

fetch "$MIRROR/openshift-client-linux-amd64-rhel9-$OCP_VERSION.tar.gz" "$OC_SHA256" oc.tar.gz
tar -xzf oc.tar.gz -C /usr/local/bin oc kubectl

fetch "$MIRROR/openshift-install-linux-$OCP_VERSION.tar.gz" "$OPENSHIFT_INSTALL_SHA256" openshift-install.tar.gz
tar -xzf openshift-install.tar.gz -C /usr/local/bin openshift-install

fetch "https://get.helm.sh/helm-v$HELM_VERSION-linux-amd64.tar.gz" "$HELM_SHA256" helm.tar.gz
tar -xzf helm.tar.gz --strip-components=1 -C /usr/local/bin linux-amd64/helm

fetch "https://awscli.amazonaws.com/awscli-exe-linux-x86_64-$AWSCLI_VERSION.zip" "$AWSCLI_SHA256" awscli.zip
unzip -q awscli.zip
./aws/install --install-dir /usr/local/aws-cli --bin-dir /usr/local/bin

chmod 0755 /usr/local/bin/helm /usr/local/bin/tofu /usr/local/bin/oc /usr/local/bin/kubectl /usr/local/bin/openshift-install
cd /
rm -rf "$work"
