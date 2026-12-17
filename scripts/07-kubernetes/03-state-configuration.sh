#!/usr/bin/env bash
# Part 3 — configuration, secrets, probes and persistent state.
source "$(dirname "$0")/lib.sh"
require_cluster
ensure_namespace

step "ConfigMap and Secret keep configuration outside images"
run "render postgres/configmap.yaml database-secret.yaml"
run "render database-secret.yaml postgres/configmap.yaml postgres/service.yaml postgres/statefulset.yaml nats/deployment.yaml nats/service.yaml | $K -n $NS apply -f -"
run "$K -n $NS get configmap,secret"
note "Secret values are not printed here, but base64 is not encryption; use RBAC and encryption at rest in production"

step "A StatefulSet gives Postgres stable identity and persistent storage"
wait_statefulset "$POSTGRES"
wait_deployment "$NATS"
run "$K -n $NS get statefulset,pod,service,pvc"
run "$K -n $NS describe pvc data-$POSTGRES-0"
note "the claim is independent of the Pod and is bound to storage supplied by the cluster"

step "Probes decide whether a container is alive and ready for traffic"
run "$K -n $NS describe pod $POSTGRES-0 | sed -n '/Containers:/,/Conditions:/p'"

step "Replace the database Pod, keep its volume"
run "$K -n $NS delete pod $POSTGRES-0"
wait_statefulset "$POSTGRES"
run "$K -n $NS get pod $POSTGRES-0 -o wide"
run "$K -n $NS get pvc data-$POSTGRES-0"
note "same StatefulSet identity and PVC, new Pod instance"
