#!/usr/bin/env bash
# Remove demo workloads. DELETE_CLUSTER=1 also deletes the dedicated kind cluster.
source "$(dirname "$0")/lib.sh"

if [[ "${DELETE_CLUSTER:-0}" == 1 ]]; then
  kind delete cluster --name "$CLUSTER"
  echo "deleted kind cluster $CLUSTER"
  exit 0
fi

require_cluster
$H uninstall "$RELEASE" -n "$NS" --ignore-not-found --wait
# The Postgres PVC is created by the StatefulSet, not by Helm, so uninstall keeps it (and the data).
$K delete namespace "$NS" --ignore-not-found --wait=true
echo "deleted release $RELEASE and namespace $NS (cluster $CLUSTER is still running)"
