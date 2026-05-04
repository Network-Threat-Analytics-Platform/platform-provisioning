resource "kubernetes_service_account" "spark_sa" {
  metadata {
    name      = "spark-sa"
    namespace = "spark-apps"

    annotations = {
      "eks.amazonaws.com/role-arn" = "arn:aws:iam::790813558211:role/SparkS3Role-eks-cluster"
    }
  }

  depends_on = [module.eks, module.vpc]
}

resource "kubernetes_role" "spark_role" {
  metadata {
    name      = "spark-role"
    namespace = "spark-apps"
  }

  rule {
    api_groups = [""]
    resources = [
      "pods",
      "pods/log",
      "services",
      "configmaps",
      "persistentvolumeclaims",
      "events"
    ]
    verbs = [
      "get",
      "list",
      "watch",
      "create",
      "delete",
      "deletecollection",
      "update",
      "patch"
    ]
  }

  rule {
    api_groups = [""]
    resources  = ["secrets"]
    verbs      = ["get", "list", "watch"]
  }
}

resource "kubernetes_role_binding" "spark_role_binding" {
  metadata {
    name      = "spark-role-binding"
    namespace = "spark-apps"
  }

  subject {
    kind      = "ServiceAccount"
    name      = "spark-sa"
    namespace = "spark-apps"
  }

  role_ref {
    kind      = "Role"
    name      = "spark-role"
    api_group = "rbac.authorization.k8s.io"
  }
  depends_on = [module.eks, module.vpc,
  kubernetes_role.spark_role, kubernetes_service_account.spark_sa]
}
