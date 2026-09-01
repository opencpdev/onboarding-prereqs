# =============================================================================
# .tflint.hcl — tflint config for the Terraform track (M-13).
#
# tflint is a REQUIRED gate: `.pre-commit-config.yaml`'s `terraform_tflint` hook
# exits 127 without the binary and then blocks every commit. Install it with:
#
#   GOBIN=~/.local/bin go install github.com/terraform-linters/tflint@latest
#
# Use `go install`, not the GitHub release zip: this environment's clock has run
# behind GitHub's certificate `notBefore`, which makes the release download fail
# TLS verification ("certificate is not yet valid") while the Go module proxy
# path works. Verified here with tflint 0.64.0 + ruleset.terraform 0.15.0.
#
# Only the BUNDLED terraform ruleset is enabled. The azurerm ruleset is a
# separate plugin that `tflint --init` must fetch over the network, which the
# same TLS problem blocks — and PRD §14 lists `tflint` generically, not the
# azurerm plugin, so nothing in the spec requires it. If it is added later it
# belongs here as a `plugin "azurerm"` block, and R-3-style provider-schema
# verification stays the authoritative check on attribute names either way.
# =============================================================================

config {
  call_module_type = "all"
}

plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

# ---- Rules deliberately disabled, with reasons -----------------------------
#
# Both of these fire across the child modules. Derived by re-running tflint with
# them re-enabled, never hand-counted:
#   - on first run here, before any config or annotations: 18 warnings =
#     8 terraform_required_providers + 7 terraform_required_version + 3
#     terraform_unused_declarations. (8 and not 7 for the first, because
#     modules/access declares BOTH azurerm and azuread.)
#   - with locals.tf's three inline annotations in place and only these two rules
#     re-enabled: 15 = 8 + 7 + 0.
# Two earlier drafts of this comment were wrong: one said 14, hand-counted; the
# other said 0, because the throwaway probe config it derived from was malformed
# HCL and tflint had errored out silently while the surrounding grep reported
# zeros. Re-derive with a VALID config, and check the run actually ran. They want every module to restate provider and
# Terraform version constraints locally. This repo pins them CENTRALLY in
# versions.tf, and CLAUDE.md makes that a hard rule ("pin azurerm/azuread/azapi
# versions and verify (PRD R-3)"), with `.terraform.lock.hcl` committed.
#
# Restating the constraints in seven child modules would create seven more
# places for the pin to drift out of step with the lockfile — the exact failure
# these rules exist to prevent, reintroduced by following them. The modules here
# are not independently published; they are only ever consumed by this root.
rule "terraform_required_providers" {
  enabled = false
}

rule "terraform_required_version" {
  enabled = false
}

# NOTE: `terraform_unused_declarations` is deliberately left ENABLED. The three
# locals it flagged (project / execution / defaults) carry inline
# `# tflint-ignore` annotations in locals.tf instead, each naming the epic that
# consumes it — a per-symbol exception, so a genuinely dead declaration added
# later is still caught.
