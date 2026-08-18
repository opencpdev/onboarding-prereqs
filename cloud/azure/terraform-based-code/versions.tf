# =============================================================================
# versions.tf — Terraform + provider version pins (NFR-6).
# Kept OpenTofu-compatible where practical (DL-T6).
# Exact provider versions are INTENDED, not verified against a live registry
# pull yet — confirm/adjust at `terraform init` time (PRD §17 R-3) and commit
# the resulting .terraform.lock.hcl (Tracker A-06).
# =============================================================================
terraform {
  required_version = ">= 1.7.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 3.0"
    }
    azapi = {
      source  = "Azure/azapi"
      version = "~> 2.0"
    }
  }
}
