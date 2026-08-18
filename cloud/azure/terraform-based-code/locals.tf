# =============================================================================
# locals.tf — yamldecode(input.yaml) -> locals mirroring input.example.yaml's
# top-level sections (PRD §9). Cross-field validation (precondition gates) and
# derived values (e.g. outbound_type from egress.enabled) land in later
# Tracker items (B-02..B-07); this is deliberately just the decode + the
# section-level split, per B-01's scope.
# =============================================================================
locals {
  cfg = yamldecode(file(var.input_file))

  project     = local.cfg.project
  backend_cfg = local.cfg.backend
  config      = local.cfg.config
  execution   = local.cfg.execution
  defaults    = local.cfg.defaults

  network      = local.cfg.network
  identity     = local.cfg.identity
  egress       = local.cfg.egress
  aks          = local.cfg.aks
  bastion      = local.cfg.bastion
  access       = local.cfg.access
  dns_resolver = local.cfg.dnsResolver
}
