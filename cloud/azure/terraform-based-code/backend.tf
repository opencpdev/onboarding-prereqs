# =============================================================================
# backend.tf — PARTIAL backend configuration (DL-T1, C-01).
#
# HCL backend blocks cannot read variables, so only the block's declared TYPE
# lives in version control here; every setting (resource_group_name,
# storage_account_name, container_name, key — or local's path) is supplied at
# `terraform init` time via -backend-config, assembled by the `init` Taskfile
# task from input.yaml's `backend.*` section (read with `yq`, since Terraform
# itself has no way to read that YAML for backend purposes).
#
# Terraform ALSO cannot parameterize the backend's TYPE (azurerm vs local) —
# only settings WITHIN whatever type is already declared here. This file is
# committed with azurerm as the default/primary backend (DL-11); the `init`
# task REWRITES this file in place (regenerating the block with the right
# label) whenever `backend.type: local` is selected, before running
# `terraform init -reconfigure`. This is a real, well-known Terraform
# limitation — not a shortcut. See inputs/backend.hcl.example and the `init`
# task in Taskfile.yml.
# =============================================================================
terraform {
  backend "azurerm" {}
}
