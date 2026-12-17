variable "state_passphrase" {
  description = "Passphrase for state encryption, at least 16 characters. Set TF_VAR_state_passphrase."
  type        = string
  sensitive   = true
}

variable "cluster_name" {
  description = "Name of the kind cluster. Different from the lecture 07 cluster (todo-lecture), so both can coexist."
  type        = string
  default     = "todo-iac"
}

variable "host_port" {
  description = "Port on your machine that reaches the frontend NodePort 30080."
  type        = number
  default     = 8081

  validation {
    condition     = var.host_port >= 1024 && var.host_port <= 65535
    error_message = "Use an unprivileged port between 1024 and 65535."
  }
}

variable "kubeconfig_path" {
  description = "Where the kubeconfig for this cluster is written. Outside the repository on purpose: it contains credentials."
  type        = string
  default     = "~/.kube/todo-iac.yaml"
}

variable "node_image" {
  description = "kindest/node image, e.g. the one your kind CLI uses (kind version). null = the provider's default (kind v0.33: Kubernetes 1.37)."
  type        = string
  default     = null
}

variable "workers" {
  description = "Number of worker nodes. 0 = a single-node cluster (lighter on Colima)."
  type        = number
  default     = 1
}
