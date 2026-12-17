# 07 Kubernetes — deploy and operate the TODO system

In the containers lecture, Docker Compose described the whole system and scaled a service, but a killed
container stayed dead. This lecture moves the same images to Kubernetes, builds the missing operational
behaviour step by step and packages the result as a Helm release.

You will:

1. create a local Kubernetes cluster and run a bare Pod,
2. let a Deployment maintain replicas and put a stable Service in front of them,
3. provide configuration and secrets, and persist Postgres data,
4. install the complete system as one Helm release,
5. scale, self-heal, roll out and roll back through Helm,
6. validate values, compare environments, recover from a failed upgrade, test and package the chart.

Plan about 2–2.5 hours. Each part builds on the previous one. The numbered scripts reproduce the live
lecture; the commands below let you repeat it manually.

## Prerequisites

- Docker with at least 6 GB RAM available
- [`kubectl`](https://kubernetes.io/docs/tasks/tools/)
- [`kind`](https://kind.sigs.k8s.io/docs/user/quick-start/)
- [`helm`](https://helm.sh/docs/intro/install/) **version 4** (Helm 3 lacks some flags used here)
- `curl` and `jq`
- macOS, Linux, or a WSL2 shell on Windows

```bash
docker version
kind version
kubectl version --client
helm version
```

All commands run from `todo-system/` unless stated otherwise. The setup uses a dedicated kind cluster named
`todo-lecture`; every command explicitly selects its context (`kind-todo-lecture`). To shorten the commands
below, you can set:

```bash
alias k='kubectl --context kind-todo-lecture -n todo'
alias h='helm --kube-context kind-todo-lecture -n todo'
```

### Repository layout

```text
todo-system/
├── helm/
│   ├── todo-system/                   # the chart: templates, defaults, schema
│   │   ├── Chart.yaml                 # chart version and appVersion
│   │   ├── values.yaml                # defaults for every environment
│   │   ├── values.schema.json         # validates values (rejects typos)
│   │   └── templates/<component>/     # Deployment, Service, ... per component
│   └── environments/
│       ├── kind.yaml                  # this lecture's cluster
│       └── production-example.yaml    # what a real environment would change
├── infra/kind/kind-config.yaml        # local-cluster concern
└── services/                          # source code and Dockerfiles
```

The files under `scripts/07-kubernetes/` only pace the lecture; they are not needed to deploy the application.

### The target system

```text
browser :8080
    │
    ▼ NodePort Service
frontend Deployment (2 Pods)
    ├──► todo-service Service ─► Deployment (2 Pods) ─┐
    │                                                ├──► postgres Service ─► StatefulSet + PVC
    └──► activity-service Service ─► Deployment ─────┘
                       ▲                    (2 Pods)
                       │
                       └──── NATS Service ◄── todo events
```

A **Pod** runs one application instance. A **Deployment** keeps the requested number of replaceable Pods alive.
A **Service** gives those changing Pods one stable DNS name and virtual IP. Postgres is different: its
**StatefulSet** gives it stable identity, while a **PersistentVolumeClaim** keeps its files outside the Pod.

Resources are named `<release>-<component>`. With the release name `todo-system` that is
`todo-system-frontend`, `todo-system-todo-service`, `todo-system-postgres` and so on.

---

## Preparation — local cluster and images

The application images are not published to a registry. Build them with Docker and load them directly into
kind's node:

```bash
./scripts/07-kubernetes/00-prepare.sh
```

The script:

- creates `todo-lecture` from `infra/kind/kind-config.yaml` if it does not exist,
- maps the cluster's frontend NodePort 30080 to http://localhost:8080,
- builds version `0.1.0` of all services and version `0.2.0` of todo-service for the rollout exercise,
- copies those images and the Postgres and NATS images into kind's container runtime,
- lints the chart.

Unlike Docker, Kubernetes does not automatically see images in the host's image store. A real CI/CD pipeline
would push them to a registry and the cluster would pull them. `kind load docker-image` is the local equivalent.

```bash
kubectl --context kind-todo-lecture cluster-info
kubectl --context kind-todo-lecture get nodes -o wide
```

The control plane stores desired state and makes scheduling decisions. Each node's kubelet turns assigned
Pods into running containers.

---

## Part 1 — the smallest workload: a Pod

```bash
kubectl --context kind-todo-lecture create namespace todo
kubectl --context kind-todo-lecture -n todo run frontend-pod \
  --image=todo-system/frontend:0.1.0 --image-pull-policy=IfNotPresent --port=8080
kubectl --context kind-todo-lecture -n todo wait --for=condition=Ready pod/frontend-pod --timeout=60s
```

- A namespace groups and scopes the demo's resources.
- `run` sends a Pod specification to the API server; it does not start the container directly.
- The scheduler selects a node; its kubelet finds the image and starts the container.
- `Ready` means the Pod may receive traffic. `Running` alone does not guarantee that.

```bash
kubectl --context kind-todo-lecture -n todo get pod frontend-pod -o wide
kubectl --context kind-todo-lecture -n todo describe pod frontend-pod
kubectl --context kind-todo-lecture -n todo logs frontend-pod
```

`get` is the overview, `describe` combines specification, current status and events, and `logs` shows container
output. These three commands start most investigations.

```bash
kubectl --context kind-todo-lecture -n todo delete pod frontend-pod
kubectl --context kind-todo-lecture -n todo get pods
```

It stays deleted. A bare Pod has no controller maintaining it. This is why applications normally create Pods
through a Deployment, Job, DaemonSet or StatefulSet.

Live-demo equivalent: `./scripts/07-kubernetes/01-pod.sh`

---

## Part 2 — desired state with a Deployment and Service

The manifests in this part and the next are rendered from the Helm chart, so you work with the same YAML
that Part 4 installs. `helm template` only prints Kubernetes YAML; it does not contact the cluster. For now,
read the output as plain Kubernetes resources.

```bash
helm template todo-system helm/todo-system -n todo -f helm/environments/kind.yaml \
  -s templates/frontend/deployment.yaml -s templates/frontend/service.yaml

helm template todo-system helm/todo-system -n todo -f helm/environments/kind.yaml \
  -s templates/frontend/deployment.yaml -s templates/frontend/service.yaml \
  | kubectl --context kind-todo-lecture -n todo apply -f -

kubectl --context kind-todo-lecture -n todo rollout status deployment/todo-system-frontend
```

Look at the ownership chain:

```bash
kubectl --context kind-todo-lecture -n todo get deployment,replicaset,pod -l app.kubernetes.io/name=frontend
```

```text
Deployment (desired replicas and update strategy)
    └── ReplicaSet (maintains this template revision)
            └── Pods (replaceable runtime instances)
```

The manifest says `replicas: 2`; controllers continuously reconcile actual state toward that desired state.
Delete the Pods and watch:

```bash
kubectl --context kind-todo-lecture -n todo delete pod -l app.kubernetes.io/name=frontend --wait=false
kubectl --context kind-todo-lecture -n todo get pods -l app.kubernetes.io/name=frontend --watch
```

Press Ctrl-C after the replacements are ready.

### Stable networking

Pod names and IPs change when replicas are replaced. The Service selects ready frontend Pods by label:

```bash
kubectl --context kind-todo-lecture -n todo get service todo-system-frontend
kubectl --context kind-todo-lecture -n todo get endpointslice -l kubernetes.io/service-name=todo-system-frontend
curl http://localhost:8080/healthz
```

The frontend Service is a `NodePort` in this cluster (`helm/environments/kind.yaml`). The kind configuration
maps node port 30080 to host port 8080 so the browser can enter the cluster. Internal services remain
`ClusterIP`: they are reachable only inside the cluster.

The frontend page loads now, but API requests return 502 because its backend Services do not exist yet. That is
intentional; the next parts add them.

Live-demo equivalent: `./scripts/07-kubernetes/02-deployment-service.sh`

---

## Part 3 — configuration, secrets and state

```bash
helm template todo-system helm/todo-system -n todo -f helm/environments/kind.yaml \
  -s templates/database-secret.yaml \
  -s templates/postgres/configmap.yaml -s templates/postgres/service.yaml -s templates/postgres/statefulset.yaml \
  -s templates/nats/deployment.yaml -s templates/nats/service.yaml \
  | kubectl --context kind-todo-lecture -n todo apply -f -

kubectl --context kind-todo-lecture -n todo rollout status statefulset/todo-system-postgres
kubectl --context kind-todo-lecture -n todo rollout status deployment/todo-system-nats
```

### Configuration and credentials

The Postgres init script is a ConfigMap mounted as a file. Passwords are a Secret exposed to containers through
`secretKeyRef`. Both separate environment-specific configuration from the image.

```bash
kubectl --context kind-todo-lecture -n todo get configmap,secret
kubectl --context kind-todo-lecture -n todo describe configmap todo-system-postgres-init
kubectl --context kind-todo-lecture -n todo describe secret todo-system-database
```

`describe secret` deliberately hides values. Kubernetes Secrets are base64-encoded, not inherently encrypted;
production clusters also need narrowly scoped RBAC, encryption at rest and usually an external secret manager.
The values here are disposable lecture credentials.

### Probes and resource management

The manifests define:

- **startup probes** for slow-starting Java processes,
- **readiness probes** to remove an unready Pod from Service endpoints,
- **liveness probes** to restart a stuck container,
- resource **requests** for scheduling and **limits** for isolation.

```bash
kubectl --context kind-todo-lecture -n todo describe pod todo-system-postgres-0
kubectl --context kind-todo-lecture -n todo get events --sort-by=.lastTimestamp
```

### Persistent data

```bash
kubectl --context kind-todo-lecture -n todo get statefulset,pod,pvc
kubectl --context kind-todo-lecture -n todo describe pvc data-todo-system-postgres-0
```

The StatefulSet's `volumeClaimTemplates` creates `data-todo-system-postgres-0`. Delete the Pod and the controller
creates a new `todo-system-postgres-0`, mounting the same claim:

```bash
kubectl --context kind-todo-lecture -n todo delete pod todo-system-postgres-0
kubectl --context kind-todo-lecture -n todo rollout status statefulset/todo-system-postgres
kubectl --context kind-todo-lecture -n todo get pod,pvc
```

Why not scale Postgres by changing `replicas`? Multiple database processes cannot safely share an ordinary
filesystem. Database replication requires database-aware configuration, separate volumes and failover logic,
usually supplied by an operator or a managed database service.

Live-demo equivalent: `./scripts/07-kubernetes/03-state-configuration.sh`

---

## Part 4 — install the complete system with Helm

Applying single files works, but the system has a dozen resources whose names, labels, image tags and
connection strings must agree. Helm packages them as one **chart** and installs it as one **release**:

| Term | Meaning here |
|---|---|
| chart | `helm/todo-system/`: templates + default values + schema |
| values | configuration: `values.yaml` (defaults) overridden by `-f` files and `--set` |
| release | one installed instance of a chart: name `todo-system` in namespace `todo` |
| revision | every install, upgrade and rollback creates a new numbered revision |

Look at the chart and the environment file:

```bash
find helm/todo-system -type f | sort
cat helm/todo-system/values.yaml
cat helm/environments/kind.yaml
```

Templates are Kubernetes YAML with placeholders. For example, the image line of every Deployment:

```yaml
image: {{ include "todo-system.image" (dict "root" . "image" $values.image) | quote }}
```

renders `todo-system/todo-service:0.1.0`: the repository from values and the tag, which defaults to the chart's
`appVersion`. Render everything before installing:

```bash
helm template todo-system helm/todo-system -n todo -f helm/environments/kind.yaml | less
```

Install the release:

```bash
helm --kube-context kind-todo-lecture upgrade --install todo-system helm/todo-system \
  -n todo -f helm/environments/kind.yaml --take-ownership --wait --timeout 5m

helm --kube-context kind-todo-lecture -n todo list
kubectl --context kind-todo-lecture -n todo get deployment,statefulset,service,pvc
```

- `upgrade --install` installs on the first run and upgrades afterwards, so the same command works every time.
- `--take-ownership` lets Helm adopt the resources you created with `kubectl` in parts 2 and 3. Without it,
  Helm refuses to touch resources it does not manage. You need it only once, in this lecture.
- `--wait` returns only when all workloads are ready.

The existing Postgres volume is reused, so data from Part 3 survives.

Open http://localhost:8080, create tasks, complete one and delete one. The activity feed is populated by events:
todo-service publishes to NATS and the activity-service queue group records each event once.

```bash
curl -s -X POST localhost:8080/api/todos -H 'Content-Type: application/json' -d '{"title":"Hello Kubernetes"}'
curl -s localhost:8080/api/todos
curl -s localhost:8080/api/activity
```

### How service discovery works

```bash
kubectl --context kind-todo-lecture -n todo exec deploy/todo-system-frontend -- \
  nslookup todo-system-todo-service.todo.svc.cluster.local
kubectl --context kind-todo-lecture -n todo get endpointslice -l kubernetes.io/service-name=todo-system-todo-service
```

CoreDNS resolves the Service name. Most clients can use the short name `todo-system-todo-service`. The frontend
uses the fully qualified name because nginx resolves proxy targets itself and does not apply the Pod's DNS search
domains. The Service's EndpointSlice contains only ready Pods that match its selector.

Live-demo equivalent: `./scripts/07-kubernetes/04-full-system.sh`

---

## Part 5 — operate the application through Helm

All changes now go through `helm upgrade`. Each upgrade renders the chart from **chart defaults + the values
you pass this time**, so state the full desired configuration every time. In a team, that configuration
lives in reviewed values files, not in command-line flags.

### Scale

```bash
helm --kube-context kind-todo-lecture upgrade todo-system helm/todo-system -n todo \
  -f helm/environments/kind.yaml --set todoService.replicas=3 --wait
kubectl --context kind-todo-lecture -n todo get pods -l app.kubernetes.io/name=todo-service -o wide

for i in 1 2 3 4 5 6; do
  curl -s -o /dev/null -D - localhost:8080/api/todos | grep -i x-served-by
done
```

`X-Served-By` identifies the Pod behind each response.

### Self-heal

```bash
kubectl --context kind-todo-lecture -n todo delete pod <one-todo-service-pod>
kubectl --context kind-todo-lecture -n todo get pods -l app.kubernetes.io/name=todo-service --watch
```

The Service keeps routing to ready replicas while the Deployment replaces the deleted one. This is the direct
answer to the final limitation in the Docker lecture.

### Roll out a version

```bash
helm --kube-context kind-todo-lecture upgrade todo-system helm/todo-system -n todo \
  -f helm/environments/kind.yaml --set todoService.replicas=3 --set todoService.image.tag=0.2.0 --wait
curl -s -o /dev/null -D - localhost:8080/api/todos | grep -Ei 'x-app-version|x-served-by'
helm --kube-context kind-todo-lecture -n todo history todo-system
```

The image tag also sets `APP_VERSION`, so the new version is visible in the response header. The Deployment uses
`maxUnavailable: 0` and `maxSurge: 1`: it starts a new Pod, waits for readiness, then removes an old Pod. Watch it
in another terminal with `kubectl --context kind-todo-lecture -n todo get pods -w`.

Why repeat `--set todoService.replicas=3`? Without it, the upgrade would return to the default of 2. Helm offers
`--reuse-values` to keep previous values, but it also ignores new chart defaults; avoid it.

### Roll back

```bash
helm --kube-context kind-todo-lecture -n todo rollback todo-system <previous-revision> --wait
helm --kube-context kind-todo-lecture -n todo history todo-system
```

A rollback creates a **new** revision with the content of an old one. History is never rewritten.

### Helm versus kubectl changes

`kubectl scale`, `patch` or `rollout undo` still work on Helm-managed resources, but they create drift: the
release no longer describes what runs, and a later upgrade may overwrite the change. Change Helm-managed
applications through Helm.

Live-demo equivalent: `./scripts/07-kubernetes/05-operate.sh`

---

## Part 6 — Helm in practice

### Values are an API

`values.yaml` is the interface of the chart. `values.schema.json` validates every install, upgrade and render:

```bash
helm template todo-system helm/todo-system -f helm/environments/kind.yaml --set todoService.replcas=5
helm lint --strict helm/todo-system -f helm/environments/kind.yaml
```

The first command fails: `replcas` is not a known property. Without a schema, the typo would be ignored and two
replicas would keep running.

### One chart, several environments

```bash
diff <(helm template todo-system helm/todo-system -n todo -f helm/environments/kind.yaml) \
     <(helm template todo-system helm/todo-system -n todo -f helm/environments/production-example.yaml)
```

The templates are identical; only the reviewed values file differs. The production example references an
externally created Secret (`postgres.auth.existingSecret`) instead of committing passwords, and uses images from
a registry. Pinning images by digest (`image.digest`) makes the deployment immutable.

### Where Helm keeps state

```bash
kubectl --context kind-todo-lecture -n todo get secret -l owner=helm
helm --kube-context kind-todo-lecture -n todo get values todo-system
helm --kube-context kind-todo-lecture -n todo get manifest todo-system
```

Every revision is a Secret in the release namespace. `helm history`, `rollback` and `get` read them; no server
component is involved.

### A failed upgrade rolls itself back

```bash
helm --kube-context kind-todo-lecture upgrade todo-system helm/todo-system -n todo \
  -f helm/environments/kind.yaml --set todoService.image.tag=9.9.9 --rollback-on-failure --timeout 60s
helm --kube-context kind-todo-lecture -n todo history todo-system --max 3
```

The image does not exist, the new Pod never becomes ready, and Helm restores the last successful revision after
the timeout. The application kept serving throughout because old replicas stay until new ones are ready.
(`--rollback-on-failure` was called `--atomic` in Helm 3.)

### Configuration is not state

Changing `postgres.auth.todoPassword` and upgrading changes the Secret, and the checksum annotation restarts the
application Pods. The database user's password does **not** change, because the init script runs only on an
empty data directory. The new Pods cannot connect and never become ready. Discuss: what does this mean for
secret rotation, and which component should own database users?

### Test and package

```bash
helm --kube-context kind-todo-lecture -n todo test todo-system --logs
helm package helm/todo-system -d /tmp
```

`helm test` runs the chart's test Pod (`templates/tests/`), which calls the API through the frontend. `helm package`
produces a versioned `.tgz`: the chart `version` versions the package, `appVersion` is the default application image
tag. Publishing it to an OCI registry is part of the CI/CD lecture.

Live-demo equivalent: `./scripts/07-kubernetes/06-helm.sh`

---

## Command summary

| Command | Purpose |
|---|---|
| `kubectl get / describe / logs` | current state, details with events, container output |
| `kubectl exec ... -- command` | run a diagnostic command in a container |
| `kubectl get events --sort-by=.lastTimestamp` | recent cluster decisions and failures |
| `kubectl get endpointslice` | ready Service backends |
| `helm template` / `helm lint` | render and validate without a cluster |
| `helm upgrade --install -f values.yaml` | install or upgrade a release declaratively |
| `helm list` / `history` / `status` | releases, revisions, current state |
| `helm get values / manifest` | what a revision was configured with and rendered to |
| `helm rollback <release> <revision>` | return to an earlier configuration |
| `helm test` | run the chart's tests against the release |
| `helm uninstall` | remove a release |

## Clean up

```bash
./scripts/07-kubernetes/99-reset.sh                    # uninstall the release, delete the namespace and its data
DELETE_CLUSTER=1 ./scripts/07-kubernetes/99-reset.sh   # delete the dedicated kind cluster
```

`helm uninstall` alone keeps the Postgres PVC: the StatefulSet created it, not Helm. Deleting the namespace
removes it. Deleting the cluster also removes every image loaded into it.

## Troubleshooting

- **`cluster ... is missing`** — run `./scripts/07-kubernetes/00-prepare.sh`.
- **`unknown flag: --rollback-on-failure`** or **`--take-ownership`** — you are running Helm 3; install Helm 4.
- **`ImagePullBackOff` for `todo-system/...`** — local images were not loaded; rerun `00-prepare.sh`. The chart uses
  `imagePullPolicy: IfNotPresent` so Kubernetes uses images loaded into kind.
- **`invalid ownership metadata`** during install — resources from parts 2–3 exist; add `--take-ownership` or run
  `99-reset.sh` first.
- **`values don't meet the specifications of the schema`** — a key or value type in your values does not match
  `values.schema.json`; the message names the property.
- **localhost:8080 does not answer** — the cluster may have been created without this lecture's port mapping.
  Delete only the dedicated cluster with `kind delete cluster --name todo-lecture`, then rerun `00-prepare.sh`.
- **A Pod is `Pending`** — `kubectl describe pod <name>`; Events at the bottom show causes such as insufficient
  memory or an unbound PVC.
- **A Pod is `CrashLoopBackOff`** — inspect `kubectl logs <pod> --previous` and `kubectl describe pod <pod>`.
- **The frontend returns 502** — check backend Pods and Service endpoints: `kubectl get pods,endpointslice`.
- **Postgres init changes do not take effect** — init scripts run only for an empty data directory. Run
  `99-reset.sh` to remove the namespace and PVC, then reinstall.
- **Docker build is killed / exit 137** — give Docker more memory (Colima: `colima start --cpu 4 --memory 8`).
