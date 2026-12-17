# Layer 2: the platform. Everything the TODO system needs before GitOps can take over.
# After this layer, the applications themselves are managed by Argo CD, not by OpenTofu.

# --- Namespaces and database credentials per environment ------------------------------------

resource "kubernetes_namespace_v1" "env" {
  for_each = var.environments

  metadata {
    name = "todo-${each.key}"
    labels = {
      "app.kubernetes.io/part-of" = "todo-system"
      "environment"               = each.key
    }
  }
}

# The chart expects an existing Secret (postgres.auth.existingSecret). Generated here, so no
# password is ever typed or committed. The values do end up in the state: that is why the
# state is encrypted. In production, prefer a vault and External Secrets.
resource "random_password" "db" {
  for_each = {
    for pair in setproduct(var.environments, ["postgres", "todo", "activity"]) :
    "${pair[0]}-${pair[1]}" => pair
  }

  length  = 24
  special = false
}

resource "kubernetes_secret_v1" "db" {
  for_each = var.environments

  metadata {
    name      = "todo-system-database-credentials"
    namespace = kubernetes_namespace_v1.env[each.key].metadata[0].name
  }

  data = {
    "postgres-password" = random_password.db["${each.key}-postgres"].result
    "todo-password"     = random_password.db["${each.key}-todo"].result
    "activity-password" = random_password.db["${each.key}-activity"].result
  }
}

# --- Argo CD ----------------------------------------------------------------------------------

resource "helm_release" "argocd" {
  name             = "argocd"
  namespace        = "argocd"
  create_namespace = true
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = var.argocd_chart_version
  wait             = true
  timeout          = 600

  values = [yamlencode({
    dex           = { enabled = false } # no SSO in the local demo
    notifications = { enabled = false }
  })]
}

# --- Hand-over to GitOps ------------------------------------------------------------------------
# One Application (app of apps) that points at todo-gitops/argocd. It replaces the manual
# "kubectl apply -f argocd/bootstrap.yaml" from lecture 08. From here on, Git decides.
# Skipped while gitops_repo_url is empty: then you get a cluster with Argo CD and nothing deployed.

resource "helm_release" "bootstrap" {
  count = var.gitops_repo_url == "" ? 0 : 1 # only once a GitOps repository exists

  name       = "bootstrap"
  namespace  = "argocd"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argocd-apps"
  version    = "2.0.10"

  values = [yamlencode({
    applications = {
      bootstrap = {
        namespace = "argocd"
        project   = "default"
        source = {
          repoURL        = var.gitops_repo_url
          targetRevision = "main"
          path           = "argocd"
          directory      = { exclude = "bootstrap.yaml" }
        }
        destination = {
          server    = "https://kubernetes.default.svc"
          namespace = "argocd"
        }
        syncPolicy = {
          automated = { prune = true, selfHeal = true }
        }
      }
    }
  })]

  # Argo CD's CRDs must exist, and the database Secrets must be in place before the first sync.
  depends_on = [helm_release.argocd, kubernetes_secret_v1.db]
}
