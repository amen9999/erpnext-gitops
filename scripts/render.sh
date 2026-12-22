#!/usr/bin/env bash
# Render what ArgoCD applies for one environment, without touching the cluster.
#
# Usage: ./scripts/render.sh dev|prod
#
# The chart version is read from the ArgoCD Application, so it is only defined
# in one place. Set ERPNEXT_CHART to a local .tgz to work offline.
set -euo pipefail

ENV="${1:-}"
case "$ENV" in
  dev | prod) ;;
  *)
    echo "usage: $0 dev|prod" >&2
    exit 2
    ;;
esac
cd "$(dirname "$0")/.."

if [[ -n "${ERPNEXT_CHART:-}" ]]; then
  chart=("$ERPNEXT_CHART")
else
  version=$(awk '$1 == "chart:" { found = 1 } found && $1 == "targetRevision:" { print $2; exit }' \
    "argocd/apps/erpnext-$ENV.yaml")
  chart=(erpnext --repo https://helm.erpnext.com --version "$version")
fi

helm template erpnext "${chart[@]}" \
  --namespace "erpnext-$ENV" \
  -f envs/common-values.yaml \
  -f "envs/$ENV/values.yaml"
echo "---"
kubectl kustomize "site/overlays/$ENV"
