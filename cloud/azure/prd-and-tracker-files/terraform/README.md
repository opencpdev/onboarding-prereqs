# opencp-iac-tf — planning package (Terraform track · start here)

This folder holds the plans for building the **Azure prerequisites** for a private AKS cluster **using Terraform**. Everything you need to understand and build the Terraform implementation is in this folder — it stands on its own.

> **In one sentence:** we use **Terraform (HCL)** to create an Azure network, identities, and a **private AKS cluster** that only approved people, on approved laptops, can reach — with nothing exposed to the public internet.

---

## 1. The goal, in plain English

A Kubernetes cluster (AKS) where:

- **Nothing is public.** The cluster's control API and worker machines have no public address.
- **Only our team can reach it.** Access is limited to one specific Entra (Azure AD) group.
- **Only trusted devices.** The right person on the wrong laptop is still blocked.
- **You reach it easily and privately** — through Azure Bastion, no VPN, no jumpbox VM.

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

**7 building blocks** ("levels"). In Terraform each level is a **module**.

| # | Level (module) | Plain-English job | Required? |
|---|---|---|---|
| 1 | **network** | Resource group, virtual network (VNet), and subnets (rooms inside the network). | ✅ Required |
| 2 | **identity** | Two "robot accounts" (managed identities) the cluster uses to operate Azure — no passwords. | ✅ Required |
| 3 | **egress** | A firewall controlling what the cluster may talk to *outbound*. | ⬜ Optional |
| 4 | **aks** | The private Kubernetes cluster itself — the centerpiece. | ✅ Required |
| 5 | **bastion** | The secure private "front door" you tunnel through. | ✅ (on by default) |
| 6 | **access** | Who is allowed in: group permissions + an optional "compliant-device" rule. | ✅ (on by default) |
| 7 | **remote-dns** | Lets people *outside* the network look up the cluster's private address. | ⬜ Optional |

```mermaid
graph TD
    ROOT["Azure Subscription"]
    RG["Resource Group<br/>(the container for everything)"]
    NET["1 · network module"]
    ID["2 · identity module"]
    EG["3 · egress module (optional)"]
    AKS["4 · aks module<br/>the private cluster"]
    BAS["5 · bastion module"]
    ACC["6 · access module"]
    DNS["7 · remote_dns module (optional)"]

    ROOT --> RG
    RG --> NET & ID & EG & AKS & BAS & ACC & DNS

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef opt fill:#C77D3A,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef pivot fill:#CC5500,stroke:#4A2F17,color:#FFFFFF,stroke-width:2px;
    class ROOT,RG,NET,ID,BAS,ACC normal; class EG,DNS opt; class AKS pivot;
```

In Terraform, a level is switched on/off with `count = enabled ? 1 : 0` on its module. Off means zero resources.

---

## 3. What needs what (build order)

Terraform figures the order out itself from references, but you still build/enable them in this order. **Follow the arrows: a block can only be built after everything pointing into it exists.**

```mermaid
graph TD
    NET["1 · network<br/>(build FIRST)"]
    ID["2 · identity"]
    EG["3 · egress (optional)"]
    AKS["4 · aks<br/>(everything leads here)"]
    BAS["5 · bastion"]
    ACC["6 · access"]
    DNS["7 · remote-dns (optional)"]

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

**The three rules that matter most:**

1. **Identity before the cluster.** The cluster's robot account needs "Network Contributor" permission on the VNet *at the moment it is created*. In Terraform we add an explicit `depends_on` so the role assignment is effective before the cluster — this is a classic Terraform-on-AKS gotcha.
2. **Egress is a create-time choice.** Whether the cluster routes outbound traffic through a firewall is fixed *when the cluster is born*. Changing it later makes Terraform **replace** the cluster.
3. **AKS is the meeting point.** Access rules and remote-DNS both need the cluster to exist first.

**Shortest path to a working cluster:** network → identity → aks.

---

## 4. Where the network addresses go

Two ranges sliced into subnets; reserved names spelled exactly.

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

## 5. How one YAML file drives everything (and the one exception)

You describe *what you want* in the same `input.yaml`. Terraform reads it with `yamldecode` into `locals`, checks it, and builds only the levels you switched on.

```mermaid
graph LR
    Y["input.yaml<br/>(you edit this)"]
    LOC["locals.tf<br/>yamldecode()"]
    VAL["validation.tf<br/>precondition gates (hard-fail)<br/>+ check blocks (warnings)"]
    MAIN["main.tf<br/>modules (count = enabled ? 1 : 0)"]
    AZ["Azure<br/>(real resources)"]
    Y --> LOC --> VAL --> MAIN --> AZ

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef pivot fill:#CC5500,stroke:#4A2F17,color:#FFFFFF,stroke-width:2px;
    class Y,LOC,MAIN,AZ normal; class VAL pivot;
```

**The one exception — the backend.** Terraform has a hard rule: the *backend* block (where state is stored) **cannot** read variables or `yamldecode`. So the `backend:` section of `input.yaml` is read by the **Taskfile** (using `yq`) and passed to `terraform init` as `-backend-config`. Everything *else* comes from `yamldecode`. This is a real Terraform limitation worth knowing.

**Two kinds of checks (important Terraform detail):**

| Check type | Blocks a bad apply? | Used for |
|---|---|---|
| `precondition` gate | ✅ Yes — hard fail | The rules that must never be violated (CIDR overlaps, wrong enablement, missing SSH key). |
| `check` block | ❌ No — warning only | Soft advice (subnet a bit small, k8s version getting old). |

Some checks (like comparing every CIDR against every other) are awkward in pure HCL — those move into the test suite (`terraform test`).

---

## 6. How you run it (the pipeline)

**Taskfile** command names that run identically locally and in CI.

```mermaid
flowchart LR
    PF["preflight<br/>tools installed?"]
    BI["init<br/>backend + providers"]
    VL["validate<br/>fmt + validate"]
    T["test<br/>terraform test"]
    PV["plan<br/>show me the plan"]
    UP["up<br/>apply (you confirm)"]
    OUT["output<br/>print the report"]
    PF --> BI --> VL --> T --> PV --> UP --> OUT

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef pivot fill:#CC5500,stroke:#4A2F17,color:#FFFFFF,stroke-width:2px;
    class PF,BI,VL,T,PV,OUT normal; class UP pivot;
```

The key safety step is **plan → up**: `terraform plan` shows the entire set of changes, and nothing happens until you approve.

---

## 7. Where the "memory" (state) is kept

Terraform records what it built in a **state file**. It lives in one of two places — never in git:

```mermaid
graph TD
    C["backend.type in input.yaml<br/>(read by the init task, via yq)"]
    A["azurerm → Azure Blob Storage<br/>(shared; locked by blob lease; for real use)"]
    L["local → a file on your disk<br/>(quick, solo, for testing)"]
    X["pg (Postgres) / others<br/>NOT used — deliberately excluded"]
    C --> A
    C --> L
    C -.->|"anything else"| X

    classDef normal fill:#8B5A2B,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    classDef bad fill:#7A2E2E,stroke:#4A2F17,color:#FFFFFF,stroke-width:1px;
    class C,A,L normal; class X bad;
```

> Note: Terraform *does* offer a Postgres (`pg`) backend — but we exclude it deliberately (self-managed Blob + local only, single-writer). Azure Blob gives us locking for free via blob leases — no extra database needed.
>
> Chicken-and-egg: the Azure Blob storage account must exist before `terraform init`. Bootstrap it once with the `local` backend, or run the `backend:bootstrap` task, then switch to `azurerm`.

---

## 8. The two layers of "keep it secure"

Security is two independent layers:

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

- **"No public"** → Layer 1 (private cluster + Bastion).
- **"Only our group" / "only trusted laptops"** → Layer 2 (identity rules; Conditional Access via the `azuread` provider).
- Conditional Access ships **disabled + report-only** first, so you watch what it *would* block before enforcing — avoids locking yourself out.

---

## 9. Creating, deleting & approving changes (safe by default)

Two safety features control *what* changes and *how* you approve it.

### 9a · Create vs delete (lifecycle flags)

Every level (and, later, every item) has two switches — `create` and `delete`:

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

**Key safety rule:** `enabled: true/false` is shorthand for `create`. Turning a level **off does NOT delete it** — it leaves it running (Terraform "forgets" it via a `removed` block rather than destroying). To actually destroy something you must set `delete: true` on purpose (and approve it).

### 9b · Approve every change (human-in-loop)

Before applying, `scripts/approve.sh` reads `terraform show -json` and lists each planned change — **create / update / replace / delete** — asking you to approve them one at a time.

```mermaid
flowchart TD
    PL["plan<br/>(list every change)"]
    HI{"humanInteraction?"}
    CI["CI: apply the saved plan<br/>(no prompts)"]
    LOOP["for each item:<br/>show create/update/replace/delete"]
    ASK{"approve?<br/>y / n / a / q"}
    DEL{"is it a<br/>delete or replace?"}
    CONF["extra confirm<br/>(confirmDestroy or re-type address)"]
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

- **Local (default):** `humanInteraction: true` → approve each item; reject any and the run aborts (the saved plan is never applied).
- **CI:** `humanInteraction: false` (or `-auto-approve`) → applies the whole approved plan without prompting.
- **Deletes are dangerous:** any destroy needs `confirmDestroy: true` (or you re-type the address). CI can't destroy unless `confirmDestroy: true`.

Because the approval and destroy-guard read the plan JSON (HCL can't inspect its own plan), they live in `scripts/approve.sh`. New resources appear in the review automatically.

## 10. The files in this folder

| File | What it is |
|---|---|
| **`PRD.md`** | The full Terraform spec: every module's resources, config schema + validation, decisions (shared DL-1…DL-15 + Terraform-specific DL-T1…DL-T6), testing, risks, acceptance. |
| **`Tracker.md`** | The to-do board: small tasks (A-01, B-04, …) in build order with dependencies and acceptance. Start at Sprint S0. |
| **`input.example.yaml`** | Complete commented config; the `backend` section is Terraform-shaped (read by the Taskfile). |
| **`input.minimal.yaml`** | Smallest working config; also a test fixture. |

**Read in this order:** this README → `PRD.md` → `Tracker.md` → the two YAML files.

> Optional: a neutral side-by-side of this Terraform build against an alternative IaC approach lives in [`../COMPARISON.md`](../COMPARISON.md). It is not needed to build or understand this package.

---

## 11. Hard rules (decided; don't re-litigate)

- **Terraform (HCL)**, kept **OpenTofu-compatible** where practical. State backend is **azurerm/Azure Blob** (primary) or **local** (fallback) — *not* the `pg` backend.
- **User-assigned identities** (control-plane + kubelet); Network Contributor on the VNet **before** the cluster (use `depends_on`).
- **Private cluster** + **Azure system-managed private DNS** + **API Server VNet Integration** (`azapi` fallback if the provider lags).
- **Conditional Access** automated but **off by default** and **report-only** first.
- **No jumpbox VM** and **no Entra Private Access / GSA** — not needed for a single cluster.
- **One operator at a time**, serialized runs.
- **Backend config comes from the Taskfile** (`-backend-config`), not `yamldecode` — a Terraform limitation, not a choice.
