# TODO system Helm chart

Deploys the complete TODO system: frontend, todo-service, activity-service, Postgres and NATS.
This chart is the only Kubernetes deployment definition in the repository. The step-by-step introduction
is in [the Kubernetes lecture guide](../../scripts/07-kubernetes/README.md).

Requires Helm 4 and Kubernetes ≥ 1.28.

## Install

From `todo-system/`:

```bash
helm lint --strict ./helm/todo-system -f ./helm/environments/kind.yaml
helm upgrade --install todo-system ./helm/todo-system \
  --namespace todo --create-namespace -f ./helm/environments/kind.yaml --wait
helm test todo-system --namespace todo
```

Without the kind values the frontend is a `ClusterIP` Service:

```bash
kubectl -n todo port-forward service/todo-system-frontend 8080:8080
```

## Layout

| Path | Content |
|---|---|
| `Chart.yaml` | `version` (the chart package) and `appVersion` (default tag of the application images) |
| `values.yaml` | defaults for every environment |
| `values.schema.json` | validates values on install, upgrade, template and lint; unknown keys fail |
| `templates/_helpers.tpl` | naming, labels, image references, connection strings |
| `templates/<component>/` | resources of one component |
| `templates/tests/` | `helm test` smoke test |
| `../environments/*.yaml` | environment overrides; kept outside the chart because they are not part of the package |

Resources are named `<release>-<component>` (`todo-system-frontend` for the release `todo-system`).

## Values

| Value | Purpose |
|---|---|
| `<component>.image.repository`, `.tag`, `.digest` | image; `tag` defaults to `appVersion`, `digest` wins over `tag` |
| `<component>.replicas`, `.resources` | replicas, scheduler requests and runtime limits |
| `<component>.podAnnotations`, `.extraEnv` | extension points, e.g. sidecar injection or OpenTelemetry settings |
| `frontend.service.*` | Service type, port, optional node port |
| `todoService.chaos.*` | fault injection: share of failing requests, added latency |
| `postgres.enabled`, `postgres.external.*` | in-chart Postgres or an existing server |
| `nats.enabled`, `nats.externalUrl` | in-chart NATS or an existing broker |
| `postgres.auth.existingSecret` | externally managed credentials instead of chart-generated ones |
| `postgres.persistence.*` | volume size, storage class, or `emptyDir` when disabled |
| `clusterDomain` | cluster DNS domain used for nginx upstreams |

The passwords in `values.yaml` are disposable demo defaults. For a real environment, create a Secret with the keys
`postgres-password`, `todo-password` and `activity-password` and set `postgres.auth.existingSecret`. Never commit real
credentials to a values file.

## Behaviour worth knowing

- **Secret changes restart the application Pods** through a `checksum/database-secret` annotation. This applies only
  to the chart-managed Secret; an external Secret needs a restart (`kubectl rollout restart`) or a reloader.
- **Postgres reads passwords only at initialisation.** Changing them later changes the Secret, not the database users.
- **`helm uninstall` keeps the Postgres PVC**, because the StatefulSet creates it, not Helm. Delete it explicitly to
  remove the data.
- **Upgrades are computed from chart defaults plus the values given in that command.** Pass the environment file
  every time; avoid `--reuse-values`.

## Known limitations

Optional Prometheus/Grafana monitoring is available through `monitoring.enabled`.
See [Kubernetes monitoring](../../monitoring/KUBERNETES.md) for dashboard input,
deployment commands, local access, discovery permissions and storage limits.

- Postgres is a single instance without backups; NATS is core NATS without persistence. Both are replaceable via
  `postgres.enabled=false` / `nats.enabled=false`.
- No Ingress or Gateway API resource; the kind setup uses a NodePort.
- The Postgres init script is duplicated in `infra/postgres/init/` for Docker Compose; keep both in sync.
- StatefulSet PVC template labels cannot change on upgrade. Helm preserves an
  existing Postgres template's labels using `lookup`; new installations use
  stable labels without the chart version. This avoids replacing the database
  when the chart version changes.
