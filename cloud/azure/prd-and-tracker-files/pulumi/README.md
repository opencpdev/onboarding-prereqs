# opencp-iac — planning package (start here)

This folder holds the plans for building the **Azure prerequisites** that a private AKS cluster needs before it can host the openCP-dev control plane. Nothing here is code yet — these are the design documents that Claude Code CLI will build from.

> **In one sentence:** we are going to use **Pulumi (Python)** to create an Azure network, identities, and a **private AKS cluster** that only approved people, on approved laptops, can reach — with nothing exposed to the public internet.

---

## 1. The goal, in plain English

We want a Kubernetes cluster (AKS) where:

- **Nothing is public.** The cluster's control API and its worker machines have no public address.
- **Only our team can reach it.** Access is limited to one specific Entra (Azure AD) group.
- **Only trusted devices.** Even the right person on the wrong laptop is blocked.
- **You still reach it easily and privately** — through Azure Bastion, without a VPN or a jumpbox VM.

```mermaid
graph LR
    U["You / your team<br/>(approved group, approved laptop)"]
    B["Azure Bastion<br/>(private tunnel)"]
    K["Private AKS cluster<br/>(no public address)"]
    U -->|"secure private tunnel"| B --> K

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef pivot fill:#CC5500,stroke:#4A2F17,color:#FFFFFF,stroke-width:2px;
    class U,B normal; class K pivot;
```

---

## 2. What actually gets built (the pieces)

Think of it as **7 building blocks**, called "levels." Each one is a small, self-contained job. Some are required; some are optional and off by default.

| # | Level | Plain-English job | Required? |
|---|---|---|---|
| 1 | **network** | The address space: a resource group, a virtual network (VNet), and subnets (rooms inside the network). | ✅ Required |
| 2 | **identity** | Two "robot accounts" (managed identities) the cluster uses to operate Azure on your behalf — no passwords. | ✅ Required |
| 3 | **egress** | A firewall that controls what the cluster is allowed to talk to *outbound*. | ⬜ Optional |
| 4 | **aks** | The private Kubernetes cluster itself — the centerpiece everything leads to. | ✅ Required |
| 5 | **bastion** | The secure private "front door" you tunnel through to reach the cluster. | ✅ (on by default) |
| 6 | **access** | Who is allowed in: the group's permissions + an optional "compliant-device" rule. | ✅ (on by default) |
| 7 | **remote-dns** | Lets people *outside* the network look up the cluster's private address. | ⬜ Optional |

```mermaid
graph TD
    ROOT["Azure Subscription"]
    RG["Resource Group<br/>(the container for everything)"]
    NET["1 · Network<br/>VNet + subnets"]
    ID["2 · Identity<br/>2 robot accounts"]
    EG["3 · Egress (optional)<br/>firewall"]
    AKS["4 · AKS<br/>the private cluster"]
    BAS["5 · Bastion<br/>private front door"]
    ACC["6 · Access<br/>who + which device"]
    DNS["7 · Remote DNS (optional)"]

    ROOT --> RG
    RG --> NET & ID & EG & AKS & BAS & ACC & DNS

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef opt fill:#C77D3A,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef pivot fill:#CC5500,stroke:#4A2F17,color:#FFFFFF,stroke-width:2px;
    class ROOT,RG,NET,ID,BAS,ACC normal; class EG,DNS opt; class AKS pivot;
```

---

## 3. What needs what (build order)

You can't build these in any order — some pieces need others to exist first. This tree shows what waits on what. **Follow the arrows: a block can only be built after everything pointing into it is done.**

```mermaid
graph TD
    NET["1 · Network<br/>(build FIRST)"]
    ID["2 · Identity"]
    EG["3 · Egress (optional)"]
    AKS["4 · AKS<br/>(everything leads here)"]
    BAS["5 · Bastion"]
    ACC["6 · Access"]
    DNS["7 · Remote DNS (optional)"]

    NET --> ID
    NET --> EG
    NET --> BAS
    ID --> AKS
    EG --> AKS
    AKS --> ACC
    AKS --> DNS

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef opt fill:#C77D3A,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef pivot fill:#CC5500,stroke:#4A2F17,color:#FFFFFF,stroke-width:2px;
    class NET,ID,BAS,ACC normal; class EG,DNS opt; class AKS pivot;
```

**Why this order (the three rules that matter most):**

1. **Identity before the cluster.** The cluster's robot account must already have "Network Contributor" permission on the VNet *at the moment it is created* — it uses that permission during creation to plug worker machines into your network. Miss this and creation fails.
2. **Egress is a create-time choice.** Whether the cluster routes its outbound traffic through a firewall is decided *when the cluster is born*. You can't cleanly flip it later — changing it forces Azure to rebuild the cluster.
3. **AKS is the meeting point.** Access rules and remote-DNS both need the cluster to exist first, because they point at it.

**Shortest path to a working cluster:** Network → Identity → AKS. Add the optional blocks later.

---

## 4. Where the network addresses go

The VNet uses two address ranges (`10.68.18.0/24` and `10.68.19.0/24`) sliced into subnets. Reserved names (`AzureFirewallSubnet`, `AzureBastionSubnet`) must be spelled *exactly* — Azure requires it.

```mermaid
graph TD
    V["VNet<br/>10.68.18.0/24 + 10.68.19.0/24"]
    FW["AzureFirewallSubnet<br/>firewall lives here"]
    BS["AzureBastionSubnet<br/>bastion lives here"]
    N1["aks-nodepool1<br/>worker machines"]
    N2["aks-nodepool2<br/>more workers"]
    API["snet-apiserver<br/>the private cluster API (min /28)"]
    RIN["resolver-inbound<br/>remote DNS lookups"]
    ROUT["resolver-outbound<br/>RESERVED — not built"]
    MGT["snet-management<br/>optional jumpbox"]

    V --> FW & BS & N1 & N2 & API & RIN & ROUT & MGT

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef opt fill:#C77D3A,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    class V normal; class FW,BS,N1,N2,API,RIN normal; class ROUT,MGT opt;
```

---

## 5. How one YAML file drives everything

You describe *what you want* in one file (`input.yaml`). The Pulumi program reads it, checks it, and builds only the levels you switched on.

```mermaid
graph LR
    Y["input.yaml<br/>(you edit this — the ONLY knob)"]
    CFG["config.py<br/>reads + VALIDATES it<br/>(catches mistakes early)"]
    MAIN["the program<br/>builds enabled levels"]
    AZ["Azure<br/>(real resources)"]
    Y --> CFG --> MAIN --> AZ

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef pivot fill:#CC5500,stroke:#4A2F17,color:#FFFFFF,stroke-width:2px;
    class Y,MAIN,AZ normal; class CFG pivot;
```

`config.py` is the safety net. **Before** anything is built, it checks things like: do the network address ranges overlap? Do the cluster's internal IP ranges collide with the network? Did you turn on a level whose dependency is off? Is the SSH key readable? Catching these here means a clear error message instead of a confusing failure halfway through building on Azure. (Full list of checks: PRD §9.)

---

## 6. How you run it (the pipeline)

Everything runs through **Taskfile** commands that work the same on your laptop and in CI. The normal flow, left to right:

```mermaid
flowchart LR
    PF["preflight<br/>tools installed?"]
    BI["backend:init<br/>where state is saved"]
    T["test<br/>run the checks"]
    PV["preview<br/>show me the plan"]
    UP["up<br/>build it (you confirm)"]
    OUT["output<br/>print the report"]
    PF --> BI --> T --> PV --> UP --> OUT

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef pivot fill:#CC5500,stroke:#4A2F17,color:#FFFFFF,stroke-width:2px;
    class PF,BI,T,PV,OUT normal; class UP pivot;
```

The key safety step is **preview → up**: Pulumi shows you the *entire* plan of what will change, and nothing happens until you say yes.

---

## 7. Where the "memory" (state) is kept

Pulumi remembers what it built in a **state file** so it can detect drift and only apply real changes. That file lives in one of two places — never in git:

```mermaid
graph TD
    C["backend.type in input.yaml"]
    A["azblob → Azure Blob Storage<br/>(shared, locked, for real use)"]
    L["local → a file on your disk<br/>(quick, solo, for testing)"]
    X["sqlite / postgres<br/>NOT supported — rejected"]
    C --> A
    C --> L
    C -.->|"anything else"| X

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef bad fill:#7A2E2E,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    class C,A,L normal; class X bad;
```

> Chicken-and-egg note: the Azure Blob option needs a storage account that itself must exist first. Bootstrap it with the `local` backend once, or run the `backend:bootstrap` task (`az storage account create`), then switch to `azblob`.

---

## 8. The two layers of "keep it secure"

"Secure access" is really two separate questions, handled by two separate layers:

```mermaid
graph TD
    subgraph L1["LAYER 1 — the path in (private, no public)"]
      B["Azure Bastion native tunneling<br/>= your private road to the cluster"]
    end
    subgraph L2["LAYER 2 — who + which device (the real gate)"]
      D["Entra login + Azure RBAC<br/>= only the right GROUP has permissions"]
      E["Conditional Access (optional)<br/>= only COMPLIANT devices<br/>(off by default, report-only first)"]
    end
    L1 --> L2

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef pivot fill:#CC5500,stroke:#4A2F17,color:#FFFFFF,stroke-width:2px;
    class B,D normal; class E pivot;
```

- **"No public"** is solved by Layer 1 (private cluster + Bastion).
- **"Only our group"** and **"only trusted laptops"** are solved by Layer 2 (identity rules).
- The compliant-device rule (Conditional Access) is powerful but tenant-wide, so it ships **disabled and in report-only mode** — you watch what it *would* block before you enforce it, to avoid locking yourself out.

---

## 9. Creating, deleting & approving changes (safe by default)

Two features control *what* changes and *how* you approve it.

### 9a · Create vs delete (lifecycle flags)

Every level (and, later, every item) has two switches — `create` and `delete` — that say what you want:

| create | delete | means | what happens |
|---|---|---|---|
| `true` | `false` | **present** (default) | build it and keep it |
| `false` | `true` | **decommission** | destroy it |
| `false` | `false` | **retain** | leave it running, stop managing it |
| `true` | `true` | **conflict** | rejected with an error |

```mermaid
graph TD
    Q["lifecycle:<br/>create? delete?"]
    P["create:true · delete:false<br/>PRESENT — build & keep (default)"]
    R["create:false · delete:false<br/>RETAIN — leave running, unmanage"]
    D["create:false · delete:true<br/>DECOMMISSION — destroy"]
    C["create:true · delete:true<br/>CONFLICT — rejected"]
    Q --> P & R & D & C

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef pivot fill:#CC5500,stroke:#4A2F17,color:#FFFFFF,stroke-width:2px;
    classDef bad fill:#7A2E2E,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    class Q,P,R normal; class D pivot; class C bad;
```

**Key safety rule:** `enabled: true/false` is just shorthand for `create`. Turning a level **off does NOT delete it** — it leaves it running. To actually destroy something you must say `delete: true` on purpose (and approve it). So an accidental toggle can't nuke a live cluster.

### 9b · Approve every change (human-in-loop)

Before anything is applied, the tool lists each planned change — **create / update / replace / delete** — and asks you to approve them one at a time.

```mermaid
flowchart TD
    PL["preview<br/>(list every change)"]
    HI{"humanInteraction?"}
    CI["CI: apply the whole<br/>approved plan (no prompts)"]
    LOOP["for each item:<br/>show create/update/replace/delete"]
    ASK{"approve?<br/>y / n / a / q"}
    DEL{"is it a<br/>delete or replace?"}
    CONF["extra confirm<br/>(confirmDestroy or re-type name)"]
    APPLY["apply approved changes"]
    ABORT["abort — nothing applied"]

    PL --> HI
    HI -- "false (CI)" --> CI --> APPLY
    HI -- "true (local)" --> LOOP --> ASK
    ASK -- "n / q" --> ABORT
    ASK -- "y / a" --> DEL
    DEL -- yes --> CONF --> APPLY
    DEL -- no --> APPLY

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef pivot fill:#CC5500,stroke:#4A2F17,color:#FFFFFF,stroke-width:2px;
    classDef bad fill:#7A2E2E,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    class PL,CI,LOOP,APPLY normal; class ASK,DEL,HI pivot; class CONF,ABORT bad;
```

- **Local (default):** `humanInteraction: true` → review and approve each item; reject any and the run aborts (nothing half-applied).
- **CI:** `humanInteraction: false` (or `--yes`) → applies the whole approved plan without prompting.
- **Deletes are dangerous:** any destroy needs `confirmDestroy: true` (or you re-type the name). CI can't destroy unless `confirmDestroy: true` is set.

Both features work for **any** resource — the approval screen is built from the tool's own plan JSON, so new resources you add later appear automatically, with no extra code.

## 10. The files in this folder

| File | What it is |
|---|---|
| **`PRD.md`** | The full spec: every level's resources, the config schema + validation rules, decisions, testing, risks, and acceptance criteria. The source of truth. |
| **`Tracker.md`** | The to-do board: small tasks (A-01, B-04, …) in build order with dependencies and acceptance. Start at Sprint S0. |
| **`input.example.yaml`** | A complete, fully-commented config showing every option. |
| **`input.minimal.yaml`** | The smallest working config (just network + identity + a private cluster). Also used as a test fixture. |

**Read in this order:** this README → `PRD.md` → `Tracker.md` → the two YAML files.

> Optional: a neutral side-by-side of this Pulumi build against an alternative IaC approach lives in [`../COMPARISON.md`](../COMPARISON.md). It is not needed to build or understand this package.

---

## 11. How to work with Claude Code

- Build in **Tracker order** (S0 → S4). Respect the dependency arrows (Section 3 above, and the epic graph at the end of `Tracker.md`).
- **Test-first:** for any task that has a test, write the failing test, then build until it passes.
- Treat the PRD's Azure resource/property mappings (§8) as **intended, not final** — Pulumi provider details shift between versions, so pin the version and verify each property against it (PRD R-3).
- **Secrets never go in git.** Pulumi's state lives in the backend (Azure Blob or local file), not the repo.

---

## 12. Hard rules (decided; don't re-litigate)

- **Pulumi (Python)** is the tool. State backend is **Azure Blob** (primary) or **local file** (fallback) — *no* SQLite/Postgres.
- **User-assigned identities** (control-plane + kubelet); the Network Contributor role is granted on the VNet **before** the cluster is created.
- **Private cluster** + **Azure system-managed private DNS** + **API Server VNet Integration**.
- **Conditional Access** is automated but **off by default** and **report-only** first (lockout risk).
- **No jumpbox VM** and **no Entra Private Access / GSA** — not needed for a single cluster reached by Bastion.
- **One operator at a time**, serialized runs (no two people applying at once).
