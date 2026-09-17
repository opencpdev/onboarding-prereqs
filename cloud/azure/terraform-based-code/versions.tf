# =============================================================================
# versions.tf — Terraform + provider version pins (NFR-6).
# Kept OpenTofu-compatible where practical (DL-T6).
# Provider versions are PINNED here and the pin of record is the committed
# .terraform.lock.hcl. N-03 closed R-3's verification: `tests/schema_verify.py`
# reads the schemas of these exact pinned versions (offline, from the local
# provider mirror, with the lock copied in so `init` honours it) and checks
# every PRD §8 attribute against them, carrying a validated record of the
# names §8 gets wrong. An earlier version of this comment said the versions
# were "INTENDED, not verified against a live registry pull yet — confirm at
# `terraform init` time"; that is no longer true, and under R-30 a comment is
# a claim. The lock itself is committed per Tracker A-06.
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
