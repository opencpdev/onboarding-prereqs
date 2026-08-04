# opencp-iac — planning package

Documentation to drive development of the Pulumi (Python) port of the openCP-dev AKS prerequisites. Feed these to Claude Code CLI.

## Read in this order
1. **`PRD.md`** — the implementation spec: goals, scope, architecture, per-level resource mappings, config schema, UX parity, backend, decision log (§12), Taskfile pipeline, testing (TDD), risks, acceptance criteria, and repo layout (§19.1). Contains Mermaid dependency diagrams.
2. **`Tracker.md`** — atomic, TDD-first work items on a Kanban/sprint board with IDs, dependencies, acceptance, and estimates. Start at Sprint S0.
3. **`input.example.yaml`** — full annotated configuration (single source of truth).
4. **`input.minimal.yaml`** — smallest viable config; also a test dataset.

## Working method with Claude Code
- Build in Tracker order (S0 → S4). Respect the epic dependency graph (Tracker end).
- TDD: for any item with a test, write the failing test first, then implement to its Acceptance.
- Treat PRD §8 resource/property mappings as **intended**, not verbatim — pin the Pulumi provider versions and verify each against that version (PRD R-3).
- Keep secrets out of git; Pulumi state lives in the configured backend (Azure Blob or local), never committed.

## Hard constraints (from the design conversation)
- Pulumi backends: **Azure Blob** (primary) + **local file** only. No SQLite/PGlite.
- User-assigned identities (control-plane + kubelet); Network Contributor on the VNet before the cluster.
- Private cluster + **system-managed** private DNS + API Server VNet Integration.
- Conditional Access: automated but **disabled by default** and **report-only**.
- Entra Private Access / GSA and a jumpbox: **not** built (not required for a single cluster).
- Orchestration via **Taskfile.dev**, identical locally and in CI.
