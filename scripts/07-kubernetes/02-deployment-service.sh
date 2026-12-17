#!/usr/bin/env bash
# Part 2 — declarative desired state, a Deployment controller and stable Service discovery.
source "$(dirname "$0")/lib.sh"
require_cluster
ensure_namespace

step "Declare two frontend replicas and one stable network endpoint"
note "plain Kubernetes YAML, rendered from the chart we install as a whole in part 4"
run "render frontend/deployment.yaml frontend/service.yaml"
run "render frontend/deployment.yaml frontend/service.yaml | $K -n $NS apply -f -"
wait_deployment "$FRONTEND"
run "$K -n $NS get deployment,replicaset,pod -l app.kubernetes.io/name=frontend"

step "A Service selects changing Pods by label"
run "$K -n $NS get service $FRONTEND"
run "$K -n $NS get endpointslice -l kubernetes.io/service-name=$FRONTEND"
run "curl -fs http://localhost:8080/healthz"
note "kind maps the NodePort 30080 to localhost:8080"

step "The Deployment reconciles actual state back to desired state"
POD=$($K -n "$NS" get pod -l app.kubernetes.io/name=frontend -o jsonpath='{.items[0].metadata.name}')
run "$K -n $NS delete pod $POD"
wait_deployment "$FRONTEND"
run "$K -n $NS get pods -l app.kubernetes.io/name=frontend"
note "a replacement Pod appeared automatically; its name and IP are disposable"
