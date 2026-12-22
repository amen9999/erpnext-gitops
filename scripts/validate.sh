#!/usr/bin/env bash
# Run the same checks as CI, without touching the cluster.
#
# Usage: ./scripts/validate.sh
# Needs: yamllint, shellcheck, helm, kubectl, kubeconform
set -euo pipefail
cd "$(dirname "$0")/.."

K8S_VERSION="${K8S_VERSION:-1.37.0}"   # K3s version the project runs on
CRD_SCHEMAS='https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json'

step() { printf '\n==> %s\n' "$*"; }
fail() {
  echo "ERROR: $*" >&2
  exit 1
}
check_schemas() {
  kubeconform -strict -summary -kubernetes-version "$K8S_VERSION" \
    -schema-location default -schema-location "$CRD_SCHEMAS" "$@"
}

step "YAML style"
yamllint --strict .

step "Shell scripts"
shellcheck scripts/*.sh images/erpnext/*.sh

step "No plain Kubernetes Secret in Git"
if git grep -nE '^[[:space:]]*kind:[[:space:]]*["'\'']?Secret["'\'']?[[:space:]]*(#.*)?$' -- '*.yaml' '*.yml'; then
  fail "plain Secret found: seal it with kubeseal first (see docs/secrets.md)"
fi

step "ArgoCD manifests"
check_schemas bootstrap argocd

for env in dev prod; do
  step "Render and validate: $env"
  rendered=$(./scripts/render.sh "$env")
  check_schemas - <<<"$rendered"

  # The site Jobs must run the same ERPNext image as the chart's pods.
  images=$(grep -oE '[a-z0-9./_-]+/erpnext:[^"[:space:]]+' <<<"$rendered" | sort -u)
  [[ $(wc -l <<<"$images") -eq 1 ]] || fail "$env uses several ERPNext images:"$'\n'"$images"
  echo "Image: $images"
done

step "Render and validate: monitoring"
rendered=$(./scripts/render.sh monitoring)
check_schemas - <<<"$rendered"

printf '\nAll checks passed.\n'
