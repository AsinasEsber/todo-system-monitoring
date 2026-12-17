#!/usr/bin/env bash
# Part 5 — scale, self-heal, roll out and roll back through Helm releases.
source "$(dirname "$0")/lib.sh"
require_cluster

step "Scale: change desired state through values"
run "$H upgrade $RELEASE $CHART -n $NS -f $VALUES --set todoService.replicas=3 --wait"
run "$K -n $NS get pods -l app.kubernetes.io/name=todo-service -o wide"
run "for i in 1 2 3 4 5 6; do curl -fs -o /dev/null -D - localhost:8080/api/todos | grep -i x-served-by; done"
note "the Service spreads requests over all ready replicas"

step "Self-heal: remove a replica behind the Service"
POD=$($K -n "$NS" get pod -l app.kubernetes.io/name=todo-service -o jsonpath='{.items[0].metadata.name}')
run "$K -n $NS delete pod $POD"
wait_deployment "$TODO"
run "$K -n $NS get pods -l app.kubernetes.io/name=todo-service"

step "Roll out version 0.2.0"
note "every upgrade states the full desired configuration: without --set todoService.replicas=3 it would drop back to 2"
run "$H upgrade $RELEASE $CHART -n $NS -f $VALUES --set todoService.replicas=3 --set todoService.image.tag=0.2.0 --wait"
run "curl -fs -o /dev/null -D - localhost:8080/api/todos | grep -Ei 'x-app-version|x-served-by'"
run "$H history $RELEASE -n $NS"
note "maxUnavailable: 0 kept old replicas ready until new ones were ready"

step "Roll back to the previous revision"
PREV=$($H history "$RELEASE" -n "$NS" -o json | jq '.[-2].revision')
run "$H rollback $RELEASE $PREV -n $NS --wait"
run "curl -fs -o /dev/null -D - localhost:8080/api/todos | grep -Ei 'x-app-version|x-served-by'"
run "$H history $RELEASE -n $NS"
note "a rollback is a new revision with old content — history is never rewritten"

step "The first commands during an incident"
run "$K -n $NS get events --sort-by=.lastTimestamp | tail -n 15"
run "$K -n $NS logs deployment/$TODO --tail=10 --prefix"
run "$H status $RELEASE -n $NS"
