variable "state_passphrase" {
  description = "Passphrase for state encryption, at least 16 characters. Set TF_VAR_state_passphrase."
  type        = string
  sensitive   = true
}

variable "kubeconfig_path" {
  description = "kubeconfig written by 01-cluster."
  type        = string
  default     = "~/.kube/todo-iac.yaml"
}

variable "kube_context" {
  description = "Context of the cluster created by 01-cluster (output kube_context)."
  type        = string
  default     = "kind-todo-iac"
}

variable "gitops_repo_url" {
  description = "The todo-gitops repository (lecture 08) that Argo CD follows. Empty = install Argo CD without the bootstrap Application."
  type        = string
  default     = ""
}

variable "environments" {
  description = "Environments of the TODO system; one namespace and one database Secret each."
  type        = set(string)
  default     = ["dev", "staging", "prod"]
}

variable "argocd_chart_version" {
  description = "Version of the argo-cd Helm chart (argoproj/argo-helm). Pinned: upgrades are reviewed changes."
  type        = string
  default     = "10.20.0"
}
