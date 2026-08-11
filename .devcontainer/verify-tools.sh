#!/usr/bin/env bash
# Smoke-test the dev workspace: every tool the PRDs/Trackers reference should be
# present. Run automatically by devcontainer postCreateCommand; run by hand any
# time with:  bash .devcontainer/verify-tools.sh
set -u
echo "=================================================================="
echo " onboarding-prereqs dev workspace — tool check"
echo "=================================================================="
fail=0
check() {
  local bin="$1"; printf "  %-11s " "$bin"
  if command -v "$bin" >/dev/null 2>&1; then
    "$@" 2>&1 | head -1
  else
    echo "MISSING"; fail=1
  fi
}
# shared
check git --version
check zsh --version
check claude --version
check python3 --version
check pytest --version
check yamllint --version
check pre-commit --version
check yq --version
check jq --version
check task --version
check az version --query '"azure-cli"' -o tsv
check opa version
check conftest --version
check cue version
check kubectl version --client=true
# pulumi track
check pulumi version
# terraform track
check terraform version
check tofu version
check tflint --version
check go version
# dependency reporting (task deps:check:full)
check node --version
check renovate --version
# extra language toolchains (for the matching VS Code extensions)
check ansible --version
check dotnet --version
echo "=================================================================="
if [ "$fail" -eq 0 ]; then
  echo " All tools present. Workspace is ready."
else
  echo " Some tools are MISSING — check the Dockerfile build logs."
  exit 1
fi
