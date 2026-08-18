# =============================================================================
# locals.tf — yamldecode(input.yaml) -> locals mirroring input.example.yaml's
# top-level sections (PRD §9), plus derived values (B-02). Cross-field
# `precondition` validation gates land in later Tracker items (B-03..B-07).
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

# ---- Derived values (B-02) -------------------------------------------------
locals {
  # aks.outboundType is DERIVED, not authored (DL-6): userDefinedRouting only
  # when egress is enabled (create-time cluster property), else loadBalancer.
  # Never read local.aks.outboundType verbatim — this is the value modules
  # must use.
  outbound_type = local.egress.enabled ? "userDefinedRouting" : "loadBalancer"

  # subnet name -> CIDR, keyed off network.subnets[]. Feeds the CIDR-overlap
  # validation (B-04) and any module that needs a subnet's prefix by name
  # ahead of the network module's own id outputs.
  subnet_cidrs = { for s in local.network.subnets : s.name => s.addressPrefix }
}
