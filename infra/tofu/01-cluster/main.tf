# Layer 1: the cluster. Same topology as infra/kind/kind-config.yaml (lecture 07),
# now described as code instead of a "kind create cluster" command.
resource "kind_cluster" "this" {
  name            = var.cluster_name
  kubeconfig_path = pathexpand(var.kubeconfig_path)
  node_image      = var.node_image
  wait_for_ready  = true

  kind_config {
    kind        = "Cluster"
    api_version = "kind.x-k8s.io/v1alpha4"

    node {
      role = "control-plane"

      # The frontend NodePort Service (envs/dev in todo-gitops) becomes http://localhost:<host_port>.
      extra_port_mappings {
        container_port = 30080
        host_port      = var.host_port
        protocol       = "TCP"
      }
    }

    dynamic "node" {
      for_each = range(var.workers)
      content {
        role = "worker"
      }
    }
  }
}
