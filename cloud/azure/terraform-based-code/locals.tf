# =============================================================================
# locals.tf — yamldecode(input.yaml) -> locals mirroring input.example.yaml's
# top-level sections (PRD §9), plus derived values (B-02). Cross-field
# `precondition` validation gates land in later Tracker items (B-03..B-07).
# =============================================================================
locals {
  cfg = yamldecode(file(var.input_file))

  # Read by the Taskfile with `yq` (project.stack -> `terraform workspace`), never
  # by Terraform itself. Kept so the config contract is visible in one place; M-01.
  # tflint-ignore: terraform_unused_declarations
  project     = local.cfg.project
  backend_cfg = local.cfg.backend
  config      = local.cfg.config
  # humanInteraction/confirmDestroy are consumed by scripts/approve.sh and the
  # per-item approval flow (PRD §10 U6-U8), which land in Epic M — not by any
  # resource here yet.
  # tflint-ignore: terraform_unused_declarations
  execution = local.cfg.execution
  # lifecycle.{create,delete} defaults are consumed by lifecycle.tf, which lands
  # in Epic O (O-01). No lifecycle.tf exists at any level yet.
  # tflint-ignore: terraform_unused_declarations
  defaults = local.cfg.defaults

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

  # R-32: subnet name -> delegation (null when the subnet has none). Same shape
  # and same guarantees as subnet_cidrs above — `network.subnets` is required by
  # inputs/schema.cue, so neither needs a `try()` around the comprehension.
  # Feeds the DL-9 delegation precondition in validation.tf: Azure requires the
  # DNS-resolver inbound endpoint's subnet to be delegated to
  # Microsoft.Network/dnsResolvers, which nothing validated before R-32.
  subnet_delegations = { for s in local.network.subnets : s.name => try(s.delegation, null) }
}

# ---- CIDR arithmetic helpers (B-04) -----------------------------------------
# Terraform has no native IP<->integer conversion or CIDR-overlap function.
# This builds [start,end] inclusive integer ranges per octet arithmetic, using
# cidrhost(cidr, 0) for the network address and cidrhost(cidr, -1) for the
# last address (Terraform counts negative hostnums from the end of the
# range). validation.tf's preconditions compare these ranges for containment
# (subnet inside vnet) and overlap (subnet vs subnet, pod vs service, etc.) —
# see PRD R-7: pairwise CIDR overlap is awkward in pure HCL, but tractable
# this way rather than punting entirely to terraform test.
locals {
  cidr_vnet_ranges = [
    for p in try(local.network.vnet.addressPrefixes, []) : {
      cidr  = p
      valid = can(cidrhost(p, 0)) && can(cidrhost(p, -1))
      start = can(cidrhost(p, 0)) ? sum([for i, o in split(".", cidrhost(p, 0)) : tonumber(o) * pow(256, 3 - i)]) : -1
      end   = can(cidrhost(p, -1)) ? sum([for i, o in split(".", cidrhost(p, -1)) : tonumber(o) * pow(256, 3 - i)]) : -1
    }
  ]

  cidr_subnet_ranges = [
    for s in try(local.network.subnets, []) : {
      name  = s.name
      cidr  = s.addressPrefix
      valid = can(cidrhost(s.addressPrefix, 0)) && can(cidrhost(s.addressPrefix, -1))
      start = can(cidrhost(s.addressPrefix, 0)) ? sum([for i, o in split(".", cidrhost(s.addressPrefix, 0)) : tonumber(o) * pow(256, 3 - i)]) : -1
      end   = can(cidrhost(s.addressPrefix, -1)) ? sum([for i, o in split(".", cidrhost(s.addressPrefix, -1)) : tonumber(o) * pow(256, 3 - i)]) : -1
    }
  ]

  cidr_pod_cidr       = try(local.aks.podCidr, "")
  cidr_service_cidr   = try(local.aks.serviceCidr, "")
  cidr_dns_service_ip = try(local.aks.dnsServiceIp, "")

  cidr_pod_range = {
    valid = local.cidr_pod_cidr != "" && can(cidrhost(local.cidr_pod_cidr, 0)) && can(cidrhost(local.cidr_pod_cidr, -1))
    start = (local.cidr_pod_cidr != "" && can(cidrhost(local.cidr_pod_cidr, 0))) ? sum([for i, o in split(".", cidrhost(local.cidr_pod_cidr, 0)) : tonumber(o) * pow(256, 3 - i)]) : -1
    end   = (local.cidr_pod_cidr != "" && can(cidrhost(local.cidr_pod_cidr, -1))) ? sum([for i, o in split(".", cidrhost(local.cidr_pod_cidr, -1)) : tonumber(o) * pow(256, 3 - i)]) : -1
  }

  cidr_service_range = {
    valid = local.cidr_service_cidr != "" && can(cidrhost(local.cidr_service_cidr, 0)) && can(cidrhost(local.cidr_service_cidr, -1))
    start = (local.cidr_service_cidr != "" && can(cidrhost(local.cidr_service_cidr, 0))) ? sum([for i, o in split(".", cidrhost(local.cidr_service_cidr, 0)) : tonumber(o) * pow(256, 3 - i)]) : -1
    end   = (local.cidr_service_cidr != "" && can(cidrhost(local.cidr_service_cidr, -1))) ? sum([for i, o in split(".", cidrhost(local.cidr_service_cidr, -1)) : tonumber(o) * pow(256, 3 - i)]) : -1
  }

  cidr_dns_service_ip_valid = local.cidr_dns_service_ip != "" && can(cidrhost("${local.cidr_dns_service_ip}/32", 0))
  cidr_dns_service_ip_int   = local.cidr_dns_service_ip_valid ? sum([for i, o in split(".", local.cidr_dns_service_ip) : tonumber(o) * pow(256, 3 - i)]) : -1
}

# ---- advisory-check helpers (B-07) ------------------------------------------
# Feeds the `check {}` blocks in validation.tf — soft, non-blocking warnings
# only (DL-T3); nothing here ever fails a plan/apply.
locals {
  # apiServerSubnet's prefix length, when it references a real subnet.
  aks_apiserver_subnet_prefix_len = (
    try(local.aks.apiServerSubnet, "") != "" && contains(keys(local.subnet_cidrs), try(local.aks.apiServerSubnet, ""))
  ) ? tonumber(split("/", local.subnet_cidrs[local.aks.apiServerSubnet])[1]) : null

  # Last known-current AKS minor version, as of authoring this check — NOT
  # live data (no data source available offline); bump this periodically.
  aks_latest_known_minor = 36

  aks_configured_minor = try(tonumber(split(".", local.aks.kubernetesVersion)[1]), null)
}
