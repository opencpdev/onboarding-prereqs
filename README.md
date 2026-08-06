# onboarding prerequisites
> This repo contains code/scripts for creating prerequisites required for onboarding openCP on different cloud or on-premise. Names explanation: CP = Control Plane (alias openCP = open control plane).

## Development environment

A reproducible dev + test workspace is defined in [`.devcontainer/`](./.devcontainer/) — a Debian 13 ("trixie") container with **all** dependencies for every track baked in (Pulumi, Terraform/OpenTofu, Azure CLI, Go, `task`, OPA/`conftest`, CUE, `yamllint`, `pytest`, `tflint`, `kubectl`, `yq`/`jq`, …). Nothing is installed on the host.

**Start it:**
- **VS Code / Cursor:** "Reopen in Container".
- **Codespaces:** works out of the box.
- **Plain Docker / CLI:** `task dev:build` then `task dev:shell` (see the root `Taskfile.yml` below).

On first start it runs `.devcontainer/verify-tools.sh`, which prints each tool's version and fails if anything is missing. Tool versions are pinned in the `Dockerfile` (bump the `ARG`s to upgrade). Builds on both `amd64` and `arm64` (Apple Silicon).

### Supporting files

- **`Taskfile.yml` (repo root)** — convenience shortcuts for the **dev-workspace lifecycle only**: `task dev:build`, `dev:rebuild` (no cache), `dev:shell` (interactive shell with the repo mounted at `/workspaces/onboarding-prereqs` and az-login/Go caches persisted via named volumes), `dev:verify` (tool smoke-test), and the dependency-currency tasks below. **This is NOT the IaC pipeline** — each implementation track has its *own* Taskfile (in `cloud/azure/pulumi-based-code/` and `cloud/azure/terraform-based-code/`) that drives `preflight`/`plan`/`up`/`test`/`decommission`. The two levels are intentionally separate: the root Taskfile manages the *container*; the per-track Taskfiles manage the *infrastructure*.

- **Keeping the Dockerfile current** — two on-demand tasks (never on commit):
  - `task deps:check` — fast **current-vs-latest table** for the Dockerfile's pinned tools (curl + jq). It reads the `# renovate:` annotation above each `ARG *_VERSION` to find each tool's upstream. Set `GITHUB_TOKEN` to raise the GitHub API rate limit.
  - `task deps:check:full` — authoritative **all-ecosystem** report via the **Renovate CLI** run locally (`--platform=local --dry-run`, no PRs): the Dockerfile pins *plus* the base image, pip, `go.mod`, pre-commit hook revs, and Terraform providers. Heavier (needs Node + Renovate, in the image). Config lives in **`renovate.json`** (its `customManagers` block teaches Renovate the Dockerfile ARG annotations).
  - Updating is deliberate: read the table, bump the `ARG` (and/or the `renovate.json`-tracked pins), rebuild, and let `verify-tools.sh` confirm. Nothing auto-mutates versions.

- **`.dockerignore` (repo root)** — controls what Docker sends to the daemon as the image **build context** (the context is the repo root). The image `COPY`s nothing, so its two jobs are: (1) keep builds fast by not shipping `.git`, tool caches, or `venv`s; and (2) **safety** — it excludes IaC state and secrets (`**/.terraform`, `**/*.tfstate*`, `**/.pulumi*`, `**/*.tfplan`, `**/.env`, `**/*.pem`, `**/*.key`, `id_*`, `**/*.auto.tfvars`, …) so those can never be captured in a build context or a Docker layer. It overlaps with `.gitignore` by design.

- **`.pre-commit-config.yaml` (per track)** — each code folder (`cloud/azure/pulumi-based-code/`, `cloud/azure/terraform-based-code/`) has its own git pre-commit hooks that run the fast, offline lint slice on commit (hygiene + `yamllint` + `ruff`/`terraform fmt` + `cue vet` + `opa check`), scoped to that track. Enable per clone with `pre-commit install`; the dev container provides all the tools. Heavier gates (tests, OPA policy eval on a plan) stay in the per-track `test`/`policy` tasks + CI.


