#!/usr/bin/env bash
# Load the host platform only; Docker's image store may retain other platform manifests.
set -euo pipefail

for tool in docker kind; do
  command -v "$tool" >/dev/null || { echo "Missing tool: $tool" >&2; exit 1; }
done

cluster="${1:-todo-study}"
if (( $# > 2 )) || [[ -n "${2:-}" && "${2:-}" != "--monitoring" ]]; then
  echo "Usage: $0 [cluster-name] [--monitoring]" >&2
  exit 2
fi
frontend_version="${FRONTEND_VERSION:-0.1.0-study.1}"
platform="$(docker version --format '{{.Server.Os}}/{{.Server.Arch}}')"
archive_dir="$(mktemp -d)"
trap 'rm -rf "$archive_dir"' EXIT

images=(
  todo-system/todo-service:0.1.0
  todo-system/activity-service:0.1.0
  "todo-system/frontend:$frontend_version"
  postgres:17-alpine
  nats:2.11-alpine
)
if [[ "${2:-}" == "--monitoring" ]]; then
  images+=(prom/prometheus:v3.13.5 grafana/grafana:13.3.1)
fi

printf 'Exporting %s images for cluster %s\n' "$platform" "$cluster"
docker image save --platform "$platform" -o "$archive_dir/images.tar" "${images[@]}"
kind load image-archive --name "$cluster" "$archive_dir/images.tar"
