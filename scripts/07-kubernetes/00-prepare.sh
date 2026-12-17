#!/usr/bin/env bash
# Run before the lecture: create the local cluster, build images and load them into kind.
source "$(dirname "$0")/lib.sh"

for tool in docker kind kubectl helm curl jq; do
  command -v "$tool" >/dev/null || { echo "missing: $tool"; exit 1; }
done
[[ "$(helm version --template '{{.Version}}')" == v4.* ]] || { echo "Helm 4 required (found $(helm version --short))"; exit 1; }
docker info >/dev/null

if ! kind get clusters | grep -qx "$CLUSTER"; then
  step "Create an isolated, local Kubernetes cluster"
  run "kind create cluster --name $CLUSTER --config $KIND_CONFIG"
else
  note "kind cluster $CLUSTER already exists; keeping it"
fi

step "Build the same application images used by the Docker lecture"
run "docker build -q --build-arg APP_VERSION=0.1.0 -t todo-system/todo-service:0.1.0 services/todo-service"
run "docker build -q --build-arg APP_VERSION=0.2.0 -t todo-system/todo-service:0.2.0 services/todo-service"
run "docker build -q --build-arg APP_VERSION=0.1.0 -t todo-system/activity-service:0.1.0 services/activity-service"
run "docker build -q --build-arg APP_VERSION=0.1.0 -t todo-system/frontend:0.1.0 services/frontend"

step "Load images into the cluster's container runtime (no registry, no download during the lecture)"
IMAGES=(
  todo-system/todo-service:0.1.0
  todo-system/todo-service:0.2.0
  todo-system/activity-service:0.1.0
  todo-system/frontend:0.1.0
  postgres:17-alpine
  nats:2.11-alpine
)
for image in "${IMAGES[@]}"; do
  docker image inspect "$image" >/dev/null 2>&1 || docker pull -q "$image"
  run "kind load docker-image --name $CLUSTER $image"
done

step "Check the cluster and the chart"
run "kubectl --context $CONTEXT wait --for=condition=Ready node --all --timeout=120s"
run "kubectl --context $CONTEXT get nodes -o wide"
run "helm lint --strict $CHART -f $VALUES"
note "ready — continue with scripts/07-kubernetes/01-pod.sh"
