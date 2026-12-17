#!/usr/bin/env bash
# Helpers for the live demo. Commands pause for Enter; AUTO=1 runs without pauses.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
DEMO=$ROOT/scripts/07-kubernetes
CHART=$ROOT/helm/todo-system
VALUES=$ROOT/helm/environments/kind.yaml
KIND_CONFIG=$ROOT/infra/kind/kind-config.yaml
CLUSTER=todo-lecture
CONTEXT=kind-$CLUSTER
NS=todo
RELEASE=todo-system
# Resource names follow the chart's naming helper: <release>-<component>.
FRONTEND=$RELEASE-frontend
TODO=$RELEASE-todo-service
ACTIVITY=$RELEASE-activity-service
POSTGRES=$RELEASE-postgres
NATS=$RELEASE-nats
cd "$ROOT"

if [[ -t 1 ]]; then B=$'\e[1m'; C=$'\e[36m'; Y=$'\e[33m'; N=$'\e[0m'; else B= C= Y= N=; fi

step() { printf '\n%s## %s%s\n' "$C" "$*" "$N"; }
note() { printf '%s> %s%s\n' "$Y" "$*" "$N"; }
pause() { [[ "${AUTO:-0}" == 1 ]] && { echo; return; }; read -r _ </dev/tty; }
run() { printf '%s$ %s%s' "$B" "$*" "$N"; pause; eval "$@"; }
# For commands that fail on purpose to make a point.
run_fail() { printf '%s$ %s%s' "$B" "$*" "$N"; pause; eval "$@" || printf '%s(exit %s — expected)%s\n' "$Y" "$?" "$N"; }

require_cluster() {
  kubectl config get-contexts "$CONTEXT" >/dev/null 2>&1 || {
    echo "cluster $CLUSTER is missing; run scripts/07-kubernetes/00-prepare.sh first"
    exit 1
  }
  # Every command names its context explicitly, so another cluster cannot be changed accidentally.
  K="kubectl --context $CONTEXT"
  H="helm --kube-context $CONTEXT"
}

ensure_namespace() { $K get namespace "$NS" >/dev/null 2>&1 || $K create namespace "$NS" >/dev/null; }

# Render selected chart templates as plain Kubernetes YAML (used before Helm is introduced in part 4).
render() {
  local args=()
  for t in "$@"; do args+=(-s "templates/$t"); done
  helm template "$RELEASE" "$CHART" --namespace "$NS" -f "$VALUES" "${args[@]}"
}

wait_deployment() { $K -n "$NS" rollout status "deployment/$1" --timeout=180s; }
wait_statefulset() { $K -n "$NS" rollout status "statefulset/$1" --timeout=180s; }
