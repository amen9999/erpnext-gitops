#!/usr/bin/env bash
# Set the ERPNext image of one environment, for the chart and the site Jobs.
#
# Usage: ./scripts/set-image.sh dev|prod <repository>:<tag>
#        ./scripts/set-image.sh dev|prod            (print the current image)
set -euo pipefail

ENV="${1:-}" IMAGE="${2:-}"
case "$ENV" in
  dev | prod) ;;
  *)
    echo "usage: $0 dev|prod [<repository>:<tag>]" >&2
    exit 2
    ;;
esac
cd "$(dirname "$0")/.."

values="envs/$ENV/values.yaml"
overlay="site/overlays/$ENV/kustomization.yaml"
current() {
  awk '/^image:/ { found = 1; next } /^[^ ]/ { found = 0 }
       found && $1 == "repository:" { repo = $2 } found && $1 == "tag:" { tag = $2 }
       END { print repo ":" tag }' "$values"
}

if [[ -n "$IMAGE" ]]; then
  if [[ ! "$IMAGE" =~ ^[a-z0-9./_-]+/erpnext:[A-Za-z0-9._-]+$ ]]; then
    echo "invalid image: $IMAGE" >&2
    exit 2
  fi
  repo="${IMAGE%:*}" tag="${IMAGE##*:}"
  sed -i -e "/^image:/,/^[^ i]/ { s|^  repository: .*|  repository: $repo|; s|^  tag: .*|  tag: $tag|; }" "$values"
  sed -i -e "s|^    newName: .*|    newName: $repo|" -e "s|^    newTag: .*|    newTag: $tag|" "$overlay"
  if [[ "$(current)" != "$IMAGE" ]] || ! grep -q "newTag: $tag\$" "$overlay"; then
    echo "could not set the image in $values and $overlay" >&2
    exit 1
  fi
fi
current
