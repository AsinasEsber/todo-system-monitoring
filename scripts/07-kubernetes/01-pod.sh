#!/usr/bin/env bash
# Part 1 — the smallest Kubernetes workload, and why bare Pods are not enough.
source "$(dirname "$0")/lib.sh"
require_cluster
ensure_namespace
$K -n "$NS" delete pod frontend-pod --ignore-not-found >/dev/null

step "Run one container as one Pod"
run "$K -n $NS run frontend-pod --image=todo-system/frontend:0.1.0 --image-pull-policy=IfNotPresent --port=8080"
run "$K -n $NS wait --for=condition=Ready pod/frontend-pod --timeout=60s"
run "$K -n $NS get pod frontend-pod -o wide"
note "Kubernetes scheduled the Pod and the kubelet started its container"

step "Inspect desired state and runtime events"
run "$K -n $NS describe pod frontend-pod"
run "$K -n $NS logs frontend-pod --tail=10"

step "A bare Pod has no controller"
run "$K -n $NS delete pod frontend-pod"
run "$K -n $NS get pods"
note "it stays deleted — next we give the desired replica count to a Deployment"
