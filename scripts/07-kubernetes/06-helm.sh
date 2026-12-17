#!/usr/bin/env bash
# Part 6 — Helm in practice: validation, environments, release state, failed upgrades, tests, packaging.
source "$(dirname "$0")/lib.sh"
require_cluster
PROD=$ROOT/helm/environments/production-example.yaml
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

step "Values are an API: the schema rejects typos"
run "jq '.properties.todoService.properties | keys' $CHART/values.schema.json"
run_fail "helm template $RELEASE $CHART -f $VALUES --set todoService.replcas=5 >/dev/null"
note "without values.schema.json this typo would be ignored silently and 2 replicas would run"
run "helm lint --strict $CHART -f $VALUES"

step "One chart, several environments"
run "diff <(helm template $RELEASE $CHART -n $NS -f $VALUES) <(helm template $RELEASE $CHART -n $NS -f $PROD) | head -n 60"
note "same templates; only reviewed values files differ. Secrets are referenced, not committed (existingSecret)"

step "Where Helm keeps release state"
run "$K -n $NS get secret -l owner=helm"
run "$H get values $RELEASE -n $NS"
run "$H get manifest $RELEASE -n $NS | grep -E '^kind:' | sort | uniq -c"
note "each revision is one Secret in the release namespace; helm history reads these"

step "A failed upgrade rolls itself back"
run_fail "$H upgrade $RELEASE $CHART -n $NS -f $VALUES --set todoService.image.tag=9.9.9 --rollback-on-failure --timeout 60s"
run "$H history $RELEASE -n $NS --max 3"
run "curl -fs -o /dev/null -w '%{http_code}\n' localhost:8080/api/todos"
note "the image does not exist; old replicas kept serving (maxUnavailable: 0) and Helm restored the last good revision"

step "Test the deployed release"
run "$H test $RELEASE -n $NS --logs"

step "Package the chart as a versioned artifact"
run "helm package $CHART -d $TMP"
run "tar -tzf $TMP/todo-system-*.tgz | head -n 20"
note "chart version (Chart.yaml version) versions the package; appVersion is the default image tag."
note "next lecture: CI pushes this package to an OCI registry (helm push oci://...)"
