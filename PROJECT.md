# TODO System Monitoring with Prometheus on Kubernetes

*Standalone repository based on `todo-system/` from [StraysWonderland/hse-26-winter](https://github.com/StraysWonderland/hse-26-winter) (kept separate from the parent course repository so only the project deliverables live at the root).*

## 1. Problem

In the baseline Kubernetes deployment (lecture 07), `todo-service` and `activity-service` already expose metrics at `/actuator/prometheus`, and `todo-service` includes a fault-injection hook (`todoService.chaos.latencyMs`). Without a monitoring system, however:

- A slowdown injected into `todo-service` is invisible unless someone manually sends requests and inspects timings.
- Liveness and readiness probes stay healthy during a partial slowdown, so Kubernetes does not report a problem.
- There is no time-series history to compare request latency or creation counts before, during and after a change across multiple replicas.

## 2. Chosen Technology and Why

- **Primary CNCF technology — Prometheus** *(CNCF Graduated, `prom/prometheus:v3.13.5`)*: pull-based time-series monitoring with built-in Kubernetes service discovery and PromQL. It matches the existing `/actuator/prometheus` endpoints directly and can discover and scrape every ready application Pod independently instead of mixing counters behind a load-balanced `Service`.
- **Supporting tool — Grafana** *(not a CNCF project, `grafana/grafana:13.3.1`)*: used strictly to visualize Prometheus metrics via a version-controlled provisioned dashboard (`TODO System Monitoring`) containing **Successful Todo Creations** and **Avg Todo Read Response Time**.
- **Baseline:** Kubernetes (local two-node `kind` cluster) and Helm (`helm/todo-system`, chart version `0.2.0`, `appVersion: 0.1.0`), with monitoring delivered as an optional part of the chart (`monitoring.enabled`, default `false`).

A local Docker Compose setup (`compose.monitoring.yaml`, see [monitoring/README.md](monitoring/README.md)) also exists for development convenience; the Kubernetes/Helm deployment is the course deliverable.

## 3. Architecture

```mermaid
flowchart LR
  B["Browser / Demo Script"] -->|"localhost:8081 (NodePort 30080)"| F["frontend<br/>nginx + React"]
  F -->|"/api/todos"| T["todo-service<br/>(2 replicas)"]
  F -->|"/api/activity"| A["activity-service<br/>(2 replicas)"]
  T -->|"JPA"| P[("Postgres")]
  T -->|"CloudEvents todo.*"| N{{"NATS"}}
  N -->|"queue group"| A
  A -->|"JPA"| P

  PR["Prometheus<br/>(StatefulSet, 1Gi PVC)"] -->|"scrape /actuator/prometheus<br/>per Pod (15s)"| T
  PR -->|"scrape /actuator/prometheus<br/>per Pod (15s)"| A
  PR -.->|"Pod discovery<br/>(Role: get/list/watch Pods)"| K8S["Kubernetes API"]
  GR["Grafana<br/>(StatefulSet, 1Gi PVC)"] -->|"PromQL"| PR

  U["User Browser"] -->|"port-forward :9091"| PR
  U -->|"port-forward :3001"| GR
```

Key design choices:

- **Per-Pod scraping:** Prometheus discovers ready Pods in the release namespace via a namespace-scoped `Role` granting `get`, `list`, and `watch` on Pods only (no cluster-wide permissions, no `Secrets` access). With two ready replicas per service, Prometheus reports 4 `UP` targets.
- **Single dashboard source of truth:** Helm loads `monitoring/grafana/dashboards/todo-system-monitoring.json` via `--set-file` so there is no duplicated copy between Compose and Kubernetes.
- **Isolated local environment:** The study cluster uses a dedicated kubeconfig (`~/.kube/todo-study.yaml`) and host port `8081`, leaving Compose on `8080` untouched.

## 4. Reproducible Setup

Prerequisites: Docker, `kind` 0.33.0, `kubectl` 1.37.x, Helm 4, and Python 3 (for the demo script). Full details and troubleshooting live in [infra/kind/README.md](infra/kind/README.md) and [monitoring/KUBERNETES.md](monitoring/KUBERNETES.md).

1. **Create the local cluster:**
   ```bash
   mkdir -p "$HOME/.kube"
   kind create cluster --name todo-study \
     --config infra/kind/study-config.yaml \
     --image kindest/node:v1.37.0@sha256:a1ed56cfb0e7b93589bdf97c8cd566405a265939e3620fc4f5de89adff580ae5 \
     --kubeconfig "$HOME/.kube/todo-study.yaml" --wait 120s
   ```

2. **Build, pull and load images into both `kind` nodes:**
   ```bash
   APP_VERSION=0.1.0 docker compose build
   docker build --build-arg APP_VERSION=0.1.0-study.1 \
     -t todo-system/frontend:0.1.0-study.1 services/frontend
   docker pull postgres:17-alpine nats:2.11-alpine \
     prom/prometheus:v3.13.5 grafana/grafana:13.3.1
   ./scripts/study/load-images.sh todo-study --monitoring
   ```

3. **Install the chart with monitoring enabled and run Helm tests:**
   ```bash
   helm --kubeconfig "$HOME/.kube/todo-study.yaml" --kube-context kind-todo-study \
     upgrade --install todo-system ./helm/todo-system \
     --namespace todo --create-namespace \
     -f ./helm/environments/kind.yaml -f ./helm/environments/study.yaml \
     -f ./helm/environments/monitoring.yaml \
     --set-file monitoring.grafana.dashboard=monitoring/grafana/dashboards/todo-system-monitoring.json \
     --wait --timeout 5m

   helm --kubeconfig "$HOME/.kube/todo-study.yaml" --kube-context kind-todo-study \
     test todo-system --namespace todo --timeout 2m --logs
   ```

4. **Forward Prometheus and Grafana locally** (in separate terminals):
   ```bash
   kubectl --kubeconfig "$HOME/.kube/todo-study.yaml" --context kind-todo-study \
     -n todo port-forward --address 127.0.0.1 service/todo-system-prometheus 9091:9090

   kubectl --kubeconfig "$HOME/.kube/todo-study.yaml" --context kind-todo-study \
     -n todo port-forward --address 127.0.0.1 service/todo-system-grafana 3001:3000
   ```

   - Application: `http://localhost:8081`
   - Prometheus targets: `http://localhost:9091/targets`
   - Grafana: `http://localhost:3001` (folder `TODO System`, dashboard `TODO System Monitoring`)

## 5. Before / After Demo and Evidence

The automated demo script [scripts/study/run-latency-demo.sh](scripts/study/run-latency-demo.sh) (wrapping [scripts/study/latency-demo.py](scripts/study/latency-demo.py)) sends read-only `GET /api/todos` traffic at 2 req/s (no tasks are created or deleted), temporarily sets `todoService.chaos.latencyMs=300` via Helm, waits for rollout readiness, measures for 120 seconds, resets latency back to `0` (verified in Helm values and both active Pods, including on `SIGINT`/`SIGTERM`), and measures recovery.

Run the demo and its offline cleanup unit tests:

```bash
./scripts/study/run-latency-demo.sh
python3 -m unittest discover -s tests -p test_latency_demo.py
```

### Recorded Run (18 December 2026)

Source: [monitoring/evidence/latency-2026-12-18.json](monitoring/evidence/latency-2026-12-18.json) (see [monitoring/LATENCY-DEMO.md](monitoring/LATENCY-DEMO.md) for full methodology and cleanup guarantees).

| Phase | Duration | Successful GETs | Server mean (ms) | Client mean (ms) |
|---|---:|---:|---:|---:|
| Before (baseline) | 75 s | 150 | 3.09 | 6.13 |
| 300 ms delay | 120 s | 240 | 304.89 | 308.46 |
| After reset | 75 s | 150 | 3.78 | 10.48 |

- **Server mean:** Prometheus 1-minute window `rate(duration sum) / rate(request count)` across currently `UP` `todo-service` Pods, converted to milliseconds.
- **Client mean:** wall-clock `GET` duration from the runner, including `nginx`, network, and connection overhead.
- All **540** `GET` requests succeeded with **0 HTTP errors**, and both Helm values and active Pods were verified back at `latencyMs=0` and `failureRate=0` afterward.
- **What this shows:** Prometheus clearly detects the injected ~300 ms slowdown and its removal. It does *not* improve response time, nor is this a capacity benchmark.

## 6. Limitations, Trade-Offs, and What We Hit

Issues encountered while building and verifying this setup:

- **Immutable Postgres PVC labels on Helm upgrade:** bumping the chart version caused Kubernetes to reject the StatefulSet update because `volumeClaimTemplates.labels` included the chart version. Fixed with a Helm template helper using `lookup` to preserve existing PVC labels on upgrade while keeping stable labels on fresh installs (no PVC or database data lost).
- **Multi-platform image index import in `kind`:** loading images with `kind load docker-image` failed on missing digests for unused platforms. Resolved in `scripts/study/load-images.sh` using `docker image save --platform` for the host platform only.
- **Rolling-update transition noise:** applying `todoService.chaos.latencyMs` restarts Pods via a rolling update. In the recorded run, 2 of the 240 delay-phase requests still hit an old Pod right after readiness during routing propagation, and Prometheus `rate()` windows can briefly mix old and new Pods unless filtered to currently `UP` instances.
- **Stale frontend image DNS:** reusing an older `0.1.0` frontend image retained Docker's DNS address instead of Kubernetes DNS; solved by building and tagging a dedicated `0.1.0-study.1` image for `kind` in `helm/environments/study.yaml`.

General operational trade-offs:

- **Extra resource footprint:** Prometheus and Grafana each run as a non-root `StatefulSet` with a `512Mi` memory limit and a `1Gi` local PVC.
- **Retention and persistence:** Prometheus is capped at `24h` / `512MB` TSDB retention (plus WAL overhead). Local `kind` storage is not replicated or backed up, and PVCs remain after `helm uninstall` until deleted manually.
- **No HA or alerting yet:** single-replica Prometheus and Grafana with no Alertmanager, alert rules, or error-rate alerts; access relies on manual `kubectl port-forward` rather than an Ingress.
- **Per-Pod counters:** **Successful Todo Creations** exposes one cumulative series per Pod and resets when a Pod restarts.

## 7. What We Would Do Next

1. Add **Alertmanager** and Prometheus alert rules (e.g., high read latency or elevated `todoService.chaos.failureRate` error rate).
2. Track **latency percentiles** (p95 / p99 from histograms) alongside the mean, and add aggregated `sum()` / `rate()` panels across replicas.
3. Combine the cluster creation, image loading, and Helm install steps into a single bootstrap script.
4. Replace manual `port-forward` with an Ingress/Gateway API route and TLS (e.g., `cert-manager`).
5. Pair metrics with **OpenTelemetry** tracing and structured JSON log collection to correlate slow requests end-to-end across `todo-service`, NATS, and `activity-service`.
