#!/usr/bin/env bash
# =============================================================================
# scripts/bootstrap_backend.sh — create the azurerm state storage account +
# container via `az storage` (C-05, R-6). Solves the chicken-and-egg problem:
# the azurerm backend's own storage account must exist before `terraform
# init` can use it, so this bootstraps it out-of-band with plain az CLI
# calls (no Terraform state involved for this step).
#
# No-op (exit 0) when backend.type is not azurerm — nothing to bootstrap.
#
# Usage: bash scripts/bootstrap_backend.sh [path/to/input.yaml]
# =============================================================================
set -euo pipefail
INPUT="${1:-inputs/input.example.yaml}"

TYPE="$(yq -r '.backend.type' "$INPUT")"
if [ "$TYPE" != "azurerm" ]; then
  echo "backend.type is \"$TYPE\", not azurerm — nothing to bootstrap."
  exit 0
fi

RG="$(yq -r '.backend.azurerm.resourceGroup' "$INPUT")"
SA="$(yq -r '.backend.azurerm.storageAccount' "$INPUT")"
CT="$(yq -r '.backend.azurerm.container' "$INPUT")"
LOC="$(yq -r '.config.location' "$INPUT")"

echo "Bootstrapping azurerm backend: rg=$RG sa=$SA container=$CT location=$LOC"

az group create --name "$RG" --location "$LOC" --output none
az storage account create \
  --name "$SA" \
  --resource-group "$RG" \
  --location "$LOC" \
  --sku Standard_LRS \
  --kind StorageV2 \
  --min-tls-version TLS1_2 \
  --allow-blob-public-access false \
  --output none
az storage container create \
  --name "$CT" \
  --account-name "$SA" \
  --auth-mode login \
  --output none

echo "Backend storage account \"$SA\" / container \"$CT\" ready."
