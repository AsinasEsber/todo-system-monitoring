#!/usr/bin/env bash
# Part 4 — install the complete system as one Helm release.
source "$(dirname "$0")/lib.sh"
require_cluster
ensure_namespace

step "A chart is templates plus default values"
run "(cd $CHART && find . -type f | sort)"
run "sed -n '1,40p' $CHART/values.yaml"
run "cat $VALUES"
note "values.yaml holds defaults; helm/environments/kind.yaml only what differs for this cluster"

step "Render before installing: Helm generates plain Kubernetes YAML"
run "helm template $RELEASE $CHART -n $NS -f $VALUES | grep -E '^kind:|^  name:'"

step "Install the release"
note "parts 2 and 3 created some resources with kubectl; --take-ownership lets Helm adopt them"
run "$H upgrade --install $RELEASE $CHART -n $NS -f $VALUES --take-ownership --wait --timeout 5m"
run "$H list -n $NS"
run "$K -n $NS get deployment,statefulset,service,pvc"

step "Use the system"
run "curl -fs -X POST localhost:8080/api/todos -H 'Content-Type: application/json' -d '{\"title\":\"Hello Kubernetes\"}' | jq ."
sleep 1
run "curl -fs localhost:8080/api/activity | jq '.[0]'"
note "UI: http://localhost:8080 — events flow todo-service -> NATS -> activity-service"

step "Service discovery"
run "$K -n $NS exec deploy/$FRONTEND -- nslookup $TODO.$NS.svc.cluster.local"
run "$K -n $NS get endpointslice -l kubernetes.io/service-name=$TODO"
