resource "helm_release" "argocd" {
  name             = "argocd"
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = "10.20.14"
  namespace        = "argocd"
  create_namespace = true
  timeout          = 600
  depends_on       = [module.eks]
}

resource "helm_release" "root" {
  name    = "root"
  chart   = "argocd-apps"
  version = "2.0.10"
  values = [
    file("${path.module}/values-root-app.yaml")
  ]
  depends_on = [helm_release.argocd]
  repository = "https://argoproj.github.io/argo-helm"
  namespace  = "argocd"
}