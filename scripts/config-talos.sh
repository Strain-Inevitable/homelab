#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(git rev-parse --show-toplevel)"
TALOS_DIR="$REPO_ROOT/struct/talos"
SECRETS_FILE="$TALOS_DIR/generated/secrets.yaml"

if [[ ! -f "$SECRETS_FILE" ]]; then
  echo "Error: $SECRETS_FILE not found. Extract it from an existing controlplane.yaml first." >&2
  exit 1
fi

talosctl gen config homelab https://192.168.0.58:6443 \
  --with-secrets "$SECRETS_FILE" \
  --kubernetes-version 1.36.2 \
  --config-patch @"$TALOS_DIR/patches/base.yaml" \
  --config-patch @"$TALOS_DIR/patches/tpm-encryption.yaml" \
  -o "$TALOS_DIR/generated/" --force

chmod 600 "$TALOS_DIR/generated/"*
echo "Rendered Talos configs in $TALOS_DIR/generated/"
