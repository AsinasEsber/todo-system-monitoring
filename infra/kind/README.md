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
