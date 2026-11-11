// =============================================================================
// inputs/schema.cue — structural/type schema for input.yaml (PRD §9, §14 T6).
// Run via: cue vet inputs/schema.cue inputs/*.yaml
//
// This is a FAST, DECLARATIVE gate ahead of validation.tf's `precondition`
// semantic checks (B-03..B-08) — it catches wrong types / malformed
// structure / missing required top-level sections, not cross-field business
// rules (CIDR overlap, cross-references, lifecycle conflicts, etc. — those
// stay in validation.tf, since CUE has no access to Terraform's evaluated
// locals). Per-level detail fields are OPTIONAL (`?`) because a disabled
// level may be authored as nothing but `{enabled: false}` (see
// input.minimal.yaml's bastion/access/egress/dnsResolver blocks). `enabled`
// itself is deliberately REQUIRED on every level: CUE has no way to require
// a struct KEY be present in the document when every field inside it is
// optional (an absent key and an empty-but-valid struct are indistinguishable
// to unification) — requiring `enabled` is the practical way to still catch
// a fully-missing level section, since every fixture authors it that way.
// (DL-16 technically allows a level authored via `lifecycle` alone with no
// `enabled` at all — validation.tf's preconditions remain the authoritative
// semantic layer; this is a deliberate simplification of the fast CUE gate.)
// =============================================================================

package inputs

// ITEM SCOPE GETS ITS OWN, NARROWER FRAGMENT (O-01 round-1 finding 3).
// DL-16 says the fragment is "reused at any scope"; as built, item scope admits
// `create`/`delete` and rejects `deployed`, which is a LEVEL-scope FACT that
// nothing reads at item scope. Granting the full fragment and then rejecting it
// at plan time would ship a key `cue vet` accepts and the plan refuses -- the
// inverse of the E-1 defect (a key accepted and silently ignored) and just as
// dishonest. Rejecting it HERE means the operator hears about it at `task lint`
// instead of at plan.
// The retain/conflict limit stays a PRECONDITION rather than a schema rule,
// because it is a constraint on VALUES (`create:false` with `delete` unstated),
// which is where level scope expresses conflict too.
#ItemLifecycle: {
	create?: bool
	delete?: bool
}

#Lifecycle: {
	create?: bool
	delete?: bool
	// E-2. create/delete are INTENT; `deployed` is a FACT -- do the level's
	// resources exist in Azure right now. Optional and defaulting to false, so
	// every pre-E-2 config keeps meaning exactly what it said.
	deployed?: bool
}

#Subnet: {
	name:          string
	addressPrefix: string
	delegation?:   string

	// R-39 / O-01: DL-16 says the lifecycle fragment is "reused at any scope",
	// and until now it was granted to the 7 LEVELS and to no item type. Item
	// scope admits `present` and `decommission` only -- `retain` and `conflict`
	// are rejected by a precondition, because every retain surface (task retain,
	// the report section, the plan-time advisory) is LEVEL-addressed and an item
	// resolving to retain would be a silent destroy.
	lifecycle?: #ItemLifecycle
}

#RoleAssignment: {
	role:     string
	assignee: string
	scope:    string

	// R-39 / O-01: DL-16 says the lifecycle fragment is "reused at any scope",
	// and until now it was granted to the 7 LEVELS and to no item type. Item
	// scope admits `present` and `decommission` only -- `retain` and `conflict`
	// are rejected by a precondition, because every retain surface (task retain,
	// the report section, the plan-time advisory) is LEVEL-addressed and an item
	// resolving to retain would be a silent destroy.
	lifecycle?: #ItemLifecycle
}

#AksRbacRoleAssignment: {
	role:          string
	groupObjectId: string

	// R-39 / O-01: DL-16 says the lifecycle fragment is "reused at any scope",
	// and until now it was granted to the 7 LEVELS and to no item type. Item
	// scope admits `present` and `decommission` only -- `retain` and `conflict`
	// are rejected by a precondition, because every retain surface (task retain,
	// the report section, the plan-time advisory) is LEVEL-addressed and an item
	// resolving to retain would be a silent destroy.
	lifecycle?: #ItemLifecycle
}

#ConditionalAccess: {
	enabled:     bool
	policyName?: string
	// K-03/DL-8 (adversarial-review finding 3): Entra accepts three states, but
	// this program deliberately admits only the two NON-ENFORCING ones.
	// "enabled" would enforce the compliant-device requirement and is a
	// documented lockout risk (NG-4); CLAUDE.md's hard rule states report-only
	// flatly, and policy/access.rego denies an enforced policy outright — so
	// allowing it here would only produce a late, contradictory gate failure.
	// Made unreachable by configuration instead.
	state?: "enabledForReportingButNotEnforced" | "disabled"
	includeGroupObjectId?: string
	targetAppId?:          string
}

#Autoscaler: {
	enabled:   bool
	minCount?: int
	maxCount?: int
}

#Addons: {
	monitoring?:             bool
	azureMonitorMetrics?:    bool
	// I-09: required by azurerm's oms_agent.log_analytics_workspace_id when
	// monitoring=true — no resource creates this workspace in the current
	// §8.4 mapping (PRD §16: "reference an existing one or provision it —
	// not in the current mapping"), so an operator must reference an
	// existing Log Analytics workspace out-of-band, same convention as
	// config.sshPublicKeyPath. NOT enforced by a hard validation.tf
	// precondition (deliberately, to avoid breaking every other fixture's
	// monitoring:true default with an unrelated new requirement) —
	// monitoring=true with this unset produces no oms_agent block at all,
	// surfaced as a non-blocking advisory (validation.tf's
	// check "aks_oms_agent_requires_workspace", the same B-07/DL-T3
	// advisory-check pattern already used for the apiserver-subnet-size
	// warning), not a silent gap.
	logAnalyticsWorkspaceId?: string
}

// ---- top-level sections — all required as KEYS (every level block appears,
// even if just `{enabled: false}`); their internals are typed but optional.
project: {
	name:  string
	stack: string
}

backend: {
	type: "azurerm" | "local"
	azurerm?: {
		resourceGroup?:  string
		storageAccount?: string
		container?:      string
		key?:            string
	}
	local?: {
		path?: string
	}
}

config: {
	prefix:           string
	location:         string
	subscriptionId:   string
	resourceGroup:    string
	sshPublicKeyPath: string
}

execution: {
	humanInteraction: bool
	confirmDestroy:   bool
}

defaults: {
	// ROUND-1 FINDING 7: `#Lifecycle &` is LOAD-BEARING, not decoration. This was
	// an open inline struct, so `defaults.lifecycle.deployd: true` (typo) passed
	// `cue vet` with rc=0 while the identical typo at the LEVEL tier was rejected.
	// After E-2 that asymmetry is dangerous in one direction specifically: a
	// silently-dropped `deployed: true` resolves to false, which is exactly the
	// value that hides standing, billing resources.
	lifecycle: #Lifecycle & {
		create: bool
		delete: bool
		// OPTIONAL on purpose: making it required would reject every existing
		// input.yaml, and "absent" already has a defined meaning (not deployed).
		deployed?: bool
	}
}

network: {
	enabled:    bool
	lifecycle?: #Lifecycle
	vnet?: {
		name?: string
		addressPrefixes?: [...string]
	}
	subnets?: [...#Subnet]
}

identity: {
	enabled:           bool
	lifecycle?:        #Lifecycle
	controlPlaneUami?: string
	kubeletUami?:      string
	roleAssignments?: [...#RoleAssignment]
}

egress: {
	enabled:           bool
	lifecycle?:        #Lifecycle
	firewallName?:     string
	firewallPublicIp?: string
	routeTable?:       string
	associateSubnets?: [...string]
}

aks: {
	enabled:            bool
	lifecycle?:         #Lifecycle
	name?:              string
	dnsPrefix?:         string
	kubernetesVersion?: string
	nodeCount?:         int
	nodeVmSize?:        string
	maxPods?:           int
	zones?: [...int]
	tier?:                    string
	networkPlugin?:           string
	networkPluginMode?:       string
	networkDataplane?:        string
	podCidr?:                 string
	serviceCidr?:             string
	dnsServiceIp?:            string
	nodeSubnet?:              string
	apiServerSubnet?:         string
	privateCluster?:          bool
	privateDnsZone?:          string
	disableLocalAccounts?:    bool
	enableAzureRbac?:         bool
	enableWorkloadIdentity?:  bool
	enableOidcIssuer?:        bool
	useUserAssignedIdentity?: bool
	aadAdminGroupObjectIds?: [...string]
	autoscaler?:           #Autoscaler
	upgradeChannel?:       string
	nodeOsUpgradeChannel?: string
	addons?:               #Addons
	// E-1. Azure names four outbound types; this stack maps two, and an
	// unknown value must fail at `cue vet` rather than at apply time. The
	// key stays OPTIONAL: omitted, the value derives from the egress intent;
	// written, it is CROSS-CHECKED against that derivation by validation.tf
	// and must agree. It never overrides.
	outboundType?: "loadBalancer" | "userDefinedRouting"
}

bastion: {
	enabled:          bool
	lifecycle?:       #Lifecycle
	name?:            string
	publicIp?:        string
	// J-03: Standard or Premium only — Basic/Developer do not support the
	// native-client tunneling the DL-7 node-SSH-over-Bastion path depends on.
	sku?:             "Standard" | "Premium"
	enableTunneling?: bool
}

access: {
	enabled:    bool
	lifecycle?: #Lifecycle
	aksRbacRoleAssignments?: [...#AksRbacRoleAssignment]
	conditionalAccess?: #ConditionalAccess
}

dnsResolver: {
	enabled:              bool
	lifecycle?:           #Lifecycle
	name?:                string
	inboundEndpointName?: string
	inboundSubnet?:       string
}
