# Kubernetes monitoring

Start with the [study cluster and application](../infra/kind/README.md).
From the project root, load the monitoring images alongside the application:

```bash
docker pull prom/prometheus:v3.13.5
docker pull grafana/grafana:13.3.1
./scripts/study/load-images.sh todo-study --monitoring
```

If Docker requires sudo, use `sudo env PATH="$PATH"` before the loader command.
It also requires the application images described in the cluster guide.

## Deploy and test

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

Include all values files and `--set-file` on subsequent upgrades. Helm reads the
same dashboard JSON used by Compose, so there is no second copy to maintain.
Monitoring defaults to disabled; enabling it requires valid dashboard JSON.

## Open locally

Run these commands in separate terminals and leave them running:

```bash
kubectl --kubeconfig "$HOME/.kube/todo-study.yaml" --context kind-todo-study \
  -n todo port-forward --address 127.0.0.1 service/todo-system-prometheus 9091:9090
```

```bash
kubectl --kubeconfig "$HOME/.kube/todo-study.yaml" --context kind-todo-study \
  -n todo port-forward --address 127.0.0.1 service/todo-system-grafana 3001:3000
```

- Application: http://localhost:8081
- Prometheus targets: http://localhost:9091/targets
- Grafana: http://localhost:3001, folder `TODO System`, dashboard `TODO System Monitoring`

Port forwarding ends when its terminal exits; restart it after a monitoring Pod
is replaced. Services remain internal `ClusterIP` services. Kubernetes Grafana
has its own data and login; complete its initial login independently of Compose.

## Collection and limitations

Prometheus discovers ready application Pods in the release's namespace using a
Role granting `get`, `list`, and `watch` on Pods only. It scrapes each replica's
HTTP port at `/actuator/prometheus`, retaining the existing job names and adding
Pod/namespace labels. With two ready replicas per service, expect four UP targets.
Scraping each Pod avoids mixing process counters behind a load-balanced address.
Grafana queries the in-cluster Prometheus Service.

Use port 8081 for experiments: traffic on 8080 belongs to Compose and is not
collected here. The creation counter can show one series per Pod. Mean read
latency aggregates duration and count across replicas. `No data` can occur before
requests or while collecting a new series; try a recent short time range.

Both components run non-root with one StatefulSet Pod and a 1Gi PVC each. Their
PVCs remain after Helm uninstall; explicitly deleting them deletes their data.
Local storage is not replicated or backed up. Prometheus retains up to 24 hours
with a 512MB TSDB retention size limit; WAL and other overhead consume additional
space. Each component has a 512Mi memory limit.
Grafana's plugin preinstallation and automatic startup updates are disabled;
existing plugins in an already initialized PVC are retained.

This adds resource use and components to maintain, without high availability,
Alertmanager or alert rules. See [the latency demo](LATENCY-DEMO.md) and
[PROJECT.md](../PROJECT.md) for the recorded before/after evidence and project
overview.
