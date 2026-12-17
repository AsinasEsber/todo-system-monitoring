# Infrastructure as Code with OpenTofu (lecture 09)

Two root modules that replace the manual setup from lectures 07 and 08:

| Folder | Creates | Replaces |
|---|---|---|
| `01-cluster/` | kind cluster `todo-iac`: control plane + worker, NodePort 30080 → `localhost:8081` | `kind create cluster --config infra/kind/kind-config.yaml` |
| `02-platform/` | namespaces `todo-dev`, `todo-staging`, `todo-prod` with generated database Secrets, Argo CD, and (optional) the bootstrap Application | `helm install argo-cd`, `kubectl create secret`, `kubectl apply -f bootstrap.yaml` |
| `examples/azure/` | the same environment layer on Azure (AKS, PostgreSQL, Key Vault, …) | not meant to be applied locally; shown in the lecture |

Two layers, two states: the Kubernetes and Helm providers in `02-platform` need a cluster that already
exists, and the cluster changes far less often than what runs on it.

## Prerequisites

- [OpenTofu](https://opentofu.org/docs/intro/install/) 1.13 or newer (`tofu version`)
- Docker, or Colima on macOS (`docker ps` must work). The kind CLI is not needed: the provider embeds kind.
- kubectl
- Internet access for the providers, the kind node image and the Argo CD chart

Both layers encrypt their state with a passphrase (OpenTofu state encryption). Set it once per shell:

```bash
export TF_VAR_state_passphrase='choose-at-least-16-characters'
```

Keep the passphrase: without it the state files cannot be read anymore.

## Create

```bash
cd todo-system/infra/tofu/01-cluster
tofu init          # downloads the kind provider, writes .terraform.lock.hcl (commit it)
tofu plan          # 1 to add
tofu apply         # creates the cluster, writes ~/.kube/todo-iac.yaml

cd ../02-platform
tofu init
tofu apply         # namespaces, Secrets, Argo CD
```

Use the cluster:

```bash
export KUBECONFIG=~/.kube/todo-iac.yaml
kubectl get nodes
kubectl get ns
tofu output -raw argocd_ui                       # port-forward command for the Argo CD UI
tofu output -raw argocd_admin_password | sh      # initial admin password (user: admin)
```

## Hand over to GitOps (optional)

Without a GitOps repository, `02-platform` stops after installing Argo CD. To let Argo CD deploy the
TODO system, create the `todo-gitops` repository from lecture 08 (`cicd-demo/gitops-repo`), then:

```bash
tofu apply -var 'gitops_repo_url=https://github.com/<you>/todo-gitops.git'
```

The bootstrap Application syncs `todo-gitops/argocd`, which creates the ApplicationSet and one
Application per environment. The images and the chart must already be published to GHCR by the
lecture 08 pipeline.

## Show drift

```bash
kubectl --context kind-todo-iac label namespace todo-dev environment=hacked --overwrite
cd 02-platform && tofu plan     # ~ update in-place: "hacked" -> "dev"
tofu apply                      # back to the code
```

## Remove

```bash
cd 02-platform && tofu destroy
cd ../01-cluster && tofu destroy
```

Rebuild from nothing by running both applies again; time it.

## Notes

- The cluster is called `todo-iac` and uses port 8081, so it can run next to the lecture 07 cluster
  (`todo-lecture`, port 8080).
- Change `cluster_name`, `host_port` or `kubeconfig_path` with `-var` or a `terraform.tfvars` file.
  The kind provider cannot change a running cluster: every change replaces it.
- On Colima, give the VM enough memory for two kind nodes and Argo CD, e.g. `colima start --memory 8`.
- State and provider downloads are ignored by Git (`.gitignore`); the lock files are not.
- The state contains the kind admin key and the generated database passwords. That is why it is
  encrypted; never commit or share it.
