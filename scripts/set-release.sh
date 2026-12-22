#!/usr/bin/env bash
# Set the Git revision of this repository that prod runs.
#
# Usage: ./scripts/set-release.sh <tag or full commit>
#        ./scripts/set-release.sh                       (print the current one)
set -euo pipefail
cd "$(dirname "$0")/.."

app="argocd/apps/erpnext-prod.yaml"
current() { sed -nE 's/^ +targetRevision: ([^ ]+) +# release$/\1/p' "$app"; }

if [[ -n "${1:-}" ]]; then
  if [[ ! "$1" =~ ^(prod-[0-9.]+|[0-9a-f]{40})$ ]]; then
    echo "invalid release: $1" >&2
    exit 2
  fi
  sed -i -E "s/^( +targetRevision: )[^ ]+( +# release)$/\1$1\2/" "$app"
fi

# The values files and the site Jobs must come from the same release.
if [[ $(current | wc -l) -ne 2 || $(current | sort -u | wc -l) -ne 1 ]]; then
  echo "$app must have the same release in its two Git sources" >&2
  exit 1
fi
current | head -n 1
