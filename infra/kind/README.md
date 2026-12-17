# Local study cluster

Requirements: Docker, kind 0.33.0, kubectl 1.37.x and Helm 4.

From the project root, create a dedicated cluster:

```bash
mkdir -p "$HOME/.kube"
kind create cluster --name todo-study \
  --config infra/kind/study-config.yaml \
  --image kindest/node:v1.37.0@sha256:a1ed56cfb0e7b93589bdf97c8cd566405a265939e3620fc4f5de89adff580ae5 \
  --kubeconfig "$HOME/.kube/todo-study.yaml" --wait 120s
```

If Docker requires sudo, invoke kind with sudo and pass the same explicit
kubeconfig path. The resulting kubeconfig may be owned by root; restore its
ownership to your local user before using kubectl. Keep this credential file
outside the repository.

Verify the two nodes using the dedicated configuration and context:

```bash
kubectl --kubeconfig "$HOME/.kube/todo-study.yaml" \
  --context kind-todo-study get nodes
```

This creates one control-plane node and one worker. The API server and the
frontend port mapping bind only to localhost. The future frontend NodePort
30080 is mapped to host port 8081, leaving port 8080 available for Compose.
Port 8081 will serve the application only after it has been deployed via Helm.
Creating this cluster does not install the application or its monitoring stack.

The original lecture configuration in `kind-config.yaml` is unchanged. The
dedicated kubeconfig avoids changing an existing default Kubernetes context.

## Deploy the application with Helm

Build the application images if they are not already available locally:

```bash
APP_VERSION=0.1.0 docker compose build
docker build --build-arg APP_VERSION=0.1.0-study.1 \
  -t todo-system/frontend:0.1.0-study.1 services/frontend
docker pull postgres:17-alpine
docker pull nats:2.11-alpine
```

Load the five images into both kind nodes:

```bash
./scripts/study/load-images.sh todo-study
```

The study frontend has its own tag, selected in `helm/environments/study.yaml`.
Build it from the current source, even if an old `0.1.0` frontend image exists:
older images can retain Docker's DNS address and fail to proxy API requests in
Kubernetes. Its separate tag leaves the Compose frontend image unchanged.

The loader uses `docker image save --platform` to export the Docker server's
platform only. This avoids kind's `content digest ... not found` import error
when Docker retains a multi-platform index without all platform contents.
See [kind issue 3795](https://github.com/kubernetes-sigs/kind/issues/3795).
If Docker requires sudo, use `sudo env PATH="$PATH" ./scripts/study/load-images.sh todo-study`.
The loader does not build, pull or modify the application images.

Install the provided chart and run its smoke test:

```bash
helm --kubeconfig "$HOME/.kube/todo-study.yaml" --kube-context kind-todo-study \
  upgrade --install todo-system ./helm/todo-system \
  --namespace todo --create-namespace \
  -f ./helm/environments/kind.yaml -f ./helm/environments/study.yaml \
  --wait --timeout 5m
helm --kubeconfig "$HOME/.kube/todo-study.yaml" --kube-context kind-todo-study \
  test todo-system --namespace todo --timeout 2m --logs
```

The Kubernetes application is then available at http://localhost:8081. Its
Postgres database is independent of Compose, so Compose's existing tasks do not
appear there automatically. This deploys the application baseline only;
Prometheus and Grafana are still in Compose until they are explicitly added to
the Kubernetes deployment. The chart's latency and failure injection defaults
are zero.
