resource "helm_release" "aws_load_balancer_controller" {
  name       = "aws-load-balancer-controller"
  namespace  = "kube-system"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"

  # 타임아웃 추가
  timeout = 600
  wait    = true

  # EKS가 먼저 만들어지고 나서 설치
  depends_on = [
    module.eks,
    module.alb_controller_irsa,
    kubernetes_service_account_v1.aws_load_balancer_controller
  ]

  set = [
    {
      name  = "clusterName"
      value = module.eks.cluster_name
    },

    {
      name  = "region"
      value = var.region
    },

    {
      name  = "vpcId"
      value = module.vpc.vpc_id
    },

    {
      name  = "nodeSelector.role"
      value = "alb"
    },

    {
      name  = "serviceAccount.create"
      value = "false"
    },
    {
      name  = "serviceAccount.name"
      value = "aws-load-balancer-controller"
    }
  ]
}

# resource "helm_release" "cluster_autoscaler" {
#   name       = "cluster-autoscaler"
#   repository = "https://kubernetes.github.io/autoscaler"
#   chart      = "cluster-autoscaler"
#   namespace  = "kube-system"

#   # 클러스터 버전에 맞는 CA 버전으로 맞추는 것이 안전
#   # 예시는 직접 확인 후 조정
#   # version = "9.xx.x"

#   depends_on = [
#     module.eks,
#     module.cluster_autoscaler_irsa
#   ]

#   set = [
#     {
#       name  = "autoDiscovery.clusterName"
#       value = module.eks.cluster_name
#     },

#     {
#       name  = "awsRegion"
#       value = var.region
#     },

#     {
#       name  = "cloudProvider"
#       value = "aws"
#     },

#     {
#       name  = "rbac.serviceAccount.create"
#       value = "true"
#     },

#     {
#       name  = "rbac.serviceAccount.name"
#       value = "cluster-autoscaler"
#     },

#     {
#       name  = "rbac.serviceAccount.annotations.eks\\.amazonaws\\.com/role-arn"
#       value = module.cluster_autoscaler_irsa.iam_role_arn
#     },

#     {
#       name  = "extraArgs.balance-similar-node-groups"
#       value = "true"
#     },

#     {
#       name  = "extraArgs.skip-nodes-with-local-storage"
#       value = "false"
#     },

#     {
#       name  = "extraArgs.expander"
#       value = "least-waste"
#     }

#   ]
# }

resource "kubernetes_namespace" "spark_apps" {
  metadata {
    name = "spark-apps"
  }
}

resource "kubernetes_namespace" "spark_operator" {
  metadata {
    name = "spark-operator"
  }
}

resource "kubernetes_namespace" "airflow" {
  metadata {
    name = "airflow"
  }
}

resource "kubernetes_namespace" "kafka" {
  metadata {
    name = "kafka"
  }
}

resource "kubernetes_namespace" "monitoring" {
  metadata {
    name = "monitoring"
  }
}

resource "kubernetes_namespace" "neo4j" {
  metadata {
    name = "neo4j"
  }
}

# resource "kubernetes_namespace" "karpenter" {
#   metadata {
#     name = "karpenter"
#   }
# }

resource "helm_release" "karpenter" {
  name             = "karpenter"
  namespace        = "karpenter"
  create_namespace = true

  repository = "oci://public.ecr.aws/karpenter"
  chart      = "karpenter"
  # version  = "검증한 버전으로 고정 권장"

  values = [
    yamlencode({
      settings = {
        clusterName       = module.eks.cluster_name
        interruptionQueue = module.karpenter.queue_name
      }

      controller = {
        env = [
          {
            name  = "AWS_REGION"
            value = var.region
          },
          {
            name  = "AWS_DEFAULT_REGION"
            value = var.region
          }
        ]
        resources = {
          requests = {
            cpu    = "500m"
            memory = "512Mi"
          }
          limits = {
            cpu    = "1"
            memory = "1Gi"
          }
        }

        nodeSelector = {
          dedicated = "airflow-worker"
        }

        tolerations = [
          {
            key      = "dedicated"
            operator = "Equal"
            value    = "airflow-worker"
            effect   = "NoSchedule"
          }
        ]
      }
    })
  ]
  depends_on = [module.eks]
}
