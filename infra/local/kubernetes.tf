# Charts are downloaded and checksummed by scripts/up.sh (see charts.txt).
# Terraform installs the platform. The app itself is deployed by Argo CD, from the config repo.

resource "kubernetes_namespace_v1" "this" {
  for_each = toset(["quickorder", "argocd", "monitoring"])
  metadata {
    name = each.key
  }
}

resource "random_password" "db" {
  length  = 32
  special = false # it goes into a URL
}

resource "kubernetes_secret_v1" "db" {
  metadata {
    name      = "quickorder-db"
    namespace = kubernetes_namespace_v1.this["quickorder"].metadata[0].name
  }
  data = {
    POSTGRES_PASSWORD = random_password.db.result
    DATABASE_URL      = "postgres://quickorder:${random_password.db.result}@postgres:5432/quickorder"
  }
}

resource "random_password" "grafana" {
  length  = 24
  special = false
}

# The HPA reads CPU usage from here.
resource "helm_release" "metrics_server" {
  name      = "metrics-server"
  namespace = "kube-system"
  chart     = "${path.module}/.charts/metrics-server-3.14.0.tgz"
  values    = [yamlencode({ args = ["--kubelet-insecure-tls"] })] # kind's kubelet cert is self-signed
}

resource "helm_release" "monitoring" {
  name      = "monitoring"
  namespace = kubernetes_namespace_v1.this["monitoring"].metadata[0].name
  chart     = "${path.module}/.charts/kube-prometheus-stack-96.9.5.tgz"
  timeout   = 900
  values    = [file("${path.module}/values/monitoring.yaml")]
  set_sensitive = [{
    name  = "grafana.adminPassword"
    value = random_password.grafana.result
  }]
}

resource "helm_release" "argocd" {
  name      = "argocd"
  namespace = kubernetes_namespace_v1.this["argocd"].metadata[0].name
  chart     = "${path.module}/.charts/argo-cd-10.20.14.tgz"
  timeout   = 900
  values    = [file("${path.module}/values/argocd.yaml")]
}

# The one Application, in its own release because it needs the CRDs from the two above.
resource "helm_release" "app" {
  name       = "quickorder-app"
  namespace  = kubernetes_namespace_v1.this["argocd"].metadata[0].name
  chart      = "${path.module}/.charts/argocd-apps-2.0.10.tgz"
  values     = [file("${path.module}/values/application.yaml")]
  depends_on = [helm_release.argocd, helm_release.monitoring, kubernetes_secret_v1.db, docker_container.git]
}

output "grafana_password" {
  value     = random_password.grafana.result
  sensitive = true
}
