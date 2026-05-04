module "karpenter" {
  source  = "terraform-aws-modules/eks/aws//modules/karpenter"
  version = "21.15.1"

  # Karpenter 컨트롤러가 설치될 네임스페이스
  namespace = "karpenter"

  # Karpenter 컨트롤러가 사용할 ServiceAccount 이름
  service_account = "karpenter"

  # 연결할 EKS 클러스터 이름
  cluster_name = local.cluster_name

  # ------------------------------------------------------------
  # 아래 role 관련 설정은
  # "Karpenter가 새 EC2 노드를 만들 때 그 노드에 어떤 IAM Role을 붙일지"
  # 를 정의합니다.
  #
  # 이 role 이름은 아래 EC2NodeClass.spec.role 과 반드시 맞아야 합니다.
  # 즉, EC2NodeClass가 "이 IAM Role을 가진 EC2를 생성해라" 라고 참조합니다.
  # ------------------------------------------------------------
  node_iam_role_use_name_prefix = false
  node_iam_role_name            = "KarpenterNodeRole-${local.cluster_name}"

  # Karpenter가 생성하는 EC2 노드용 IAM Role 생성
  create_node_iam_role = true

  # Karpenter 컨트롤러 Pod 와 AWS 권한 연결용 Pod Identity 생성
  create_pod_identity_association = true

  # 생성되는 EC2 노드에 추가로 붙일 IAM 정책
  # 여기서는 SSM 접속 가능하도록 AmazonSSMManagedInstanceCore 추가
  node_iam_role_additional_policies = {
    AmazonSSMManagedInstanceCore = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
  }

  depends_on = [module.eks]
}


# # ============================================================
# # EC2NodeClass
# # ------------------------------------------------------------
# # "어떤 방식의 EC2를 만들 것인가"를 정의하는 리소스입니다.
# #
# # 쉽게 말하면:
# # - 어떤 AMI를 쓸지
# # - 어떤 Subnet / Security Group 을 붙일지
# # - 어떤 IAM Role 을 붙일지
# # - EC2 인스턴스 안의 kubelet 예약 자원을 어떻게 둘지
# #
# # NodePool 이 "언제/어떤 조건에서 노드를 늘릴지"를 정한다면,
# # EC2NodeClass 는 "실제로 생성될 EC2의 스펙 공통 설정"을 담당합니다.
# # ============================================================
# resource "kubernetes_manifest" "airflow_worker_ec2_nodeclass" {
#   depends_on = [module.eks]
#   manifest = {
#     apiVersion = "karpenter.k8s.aws/v1"
#     kind       = "EC2NodeClass"
#     metadata = {
#       name = "airflow-worker"
#     }
#     spec = {
#       # --------------------------------------------------------
#       # Karpenter가 새 EC2 인스턴스를 생성할 때
#       # 해당 인스턴스에 연결할 IAM Role 이름
#       #
#       # 이 role은 worker node 로서 필요한 권한
#       # (예: EKS join, ECR pull, SSM 등)을 가져야 합니다.
#       # --------------------------------------------------------
#       role = module.karpenter.node_iam_role_name

#       # --------------------------------------------------------
#       # 어떤 AMI로 노드를 띄울지 선택
#       #
#       # alias = "al2023@latest"
#       # -> Amazon Linux 2023 최신 EKS 최적화 AMI 계열 사용
#       #
#       # 운영 환경에서는 "latest" 대신 특정 버전 pinning 도 고려 가능
#       # (업데이트로 인해 예기치 않은 변경 방지)
#       # --------------------------------------------------------
#       amiSelectorTerms = [
#         {
#           alias = "al2023@latest"
#         }
#       ]

#       # --------------------------------------------------------
#       # EC2를 배치할 subnet 선택 조건
#       #
#       # karpenter.sh/discovery=<cluster_name> 태그가 붙은 subnet 들 중에서
#       # Karpenter가 적절한 subnet 을 골라 EC2를 생성합니다.
#       #
#       # 보통 private subnet 에 이 태그를 붙여 사용합니다.
#       # --------------------------------------------------------
#       subnetSelectorTerms = [
#         {
#           tags = {
#             "karpenter.sh/discovery" = local.cluster_name
#           }
#         }
#       ]

#       # --------------------------------------------------------
#       # EC2에 붙일 Security Group 선택 조건
#       #
#       # karpenter.sh/discovery=<cluster_name> 태그가 붙은 SG를 찾아
#       # 생성되는 노드에 연결합니다.
#       #
#       # 주의:
#       # SG 선택 조건이 너무 넓으면 의도치 않은 SG가 같이 잡힐 수 있으므로,
#       # 운영 시에는 좀 더 명확한 태그 전략도 고려할 수 있습니다.
#       # --------------------------------------------------------
#       securityGroupSelectorTerms = [
#         {
#           tags = {
#             "karpenter.sh/discovery" = local.cluster_name
#           }
#         }
#       ]

#       # --------------------------------------------------------
#       # 생성되는 EC2 인스턴스에 부여할 AWS 태그
#       #
#       # Name                         : EC2 콘솔에서 보기 쉬운 이름
#       # karpenter.sh/discovery       : Karpenter 식별용
#       # workload                     : 어떤 용도 노드인지 구분용
#       # --------------------------------------------------------
#       tags = {
#         "Name"                   = "karpenter-airflow-worker"
#         "karpenter.sh/discovery" = local.cluster_name
#         "workload"               = "airflow-worker"
#       }

#       # --------------------------------------------------------
#       # kubelet 예약 자원
#       #
#       # systemReserved:
#       #   OS / systemd / kernel 등 시스템 프로세스가 사용할 자원 예약
#       #
#       # kubeReserved:
#       #   kubelet, container runtime, kube-proxy 같은
#       #   쿠버네티스 구성요소가 사용할 자원 예약
#       #
#       # 이 값을 잡아두면 파드가 노드 자원을 100% 먹어버리는 것을 방지하고
#       # 노드 안정성을 높일 수 있습니다.
#       # --------------------------------------------------------
#       kubelet = {
#         systemReserved = {
#           cpu    = "200m"
#           memory = "512Mi"
#         }
#         kubeReserved = {
#           cpu    = "200m"
#           memory = "512Mi"
#         }
#       }
#     }
#   }
# }


# # ============================================================
# # NodePool
# # ------------------------------------------------------------
# # "어떤 조건에서 어떤 노드를 만들 수 있는지"를 정의합니다.
# #
# # 매우 중요:
# # NodePool 은 단순히 노드 스펙만 정하는 것이 아니라,
# # "스케줄 불가능한 Pod가 나타났을 때"
# # "어떤 형태의 EC2를 새로 띄워서 수용할 수 있는지"를 판단하는 핵심입니다.
# #
# # 즉, EC2 스케일 아웃 조건은 크게 이렇게 이해하면 됩니다.
# #
# # 1) 현재 클러스터에 Pending Pod 가 생김
# # 2) 그 Pod 가 이 NodePool 의 taint / label / requirement 조건과 맞음
# # 3) 기존 노드에는 자리가 없음
# # 4) 이 NodePool limits 범위 내에서 새 노드 생성 가능
# # => 그러면 Karpenter가 새 EC2를 생성
# #
# # 즉, "CPU 70% 넘으면 자동 확장" 같은 단순 룰이 아니라,
# # "스케줄되지 못한 Pod를 배치하기 위해 필요한 노드가 있는가?"
# # 를 기준으로 확장합니다.
# # ============================================================
# resource "kubernetes_manifest" "airflow_worker_nodepool" {
#   manifest = {
#     apiVersion = "karpenter.sh/v1"
#     kind       = "NodePool"
#     metadata = {
#       name = "airflow-worker"
#     }
#     spec = {
#       template = {
#         metadata = {
#           labels = {
#             # --------------------------------------------------
#             # 생성되는 노드에 기본으로 붙일 Kubernetes label
#             #
#             # 이 라벨을 pod 의 nodeSelector / affinity 와 맞추면
#             # airflow-worker 용 파드만 이 노드를 타게 유도할 수 있습니다.
#             # --------------------------------------------------
#             dedicated  = "airflow-worker"
#             node-class = "ec2"
#           }
#         }
#         spec = {
#           # ----------------------------------------------------
#           # 이 NodePool 이 어떤 EC2NodeClass 를 사용할지 지정
#           #
#           # 즉:
#           # - NodePool = "언제/어떤 노드를 만들지"
#           # - EC2NodeClass = "그 노드를 어떤 AWS 설정으로 만들지"
#           # ----------------------------------------------------
#           nodeClassRef = {
#             group = "karpenter.k8s.aws"
#             kind  = "EC2NodeClass"
#             name  = kubernetes_manifest.airflow_worker_ec2_nodeclass.manifest.metadata.name
#           }
#           taints = [
#             {
#               key    = "dedicated"
#               value  = "airflow-worker"
#               effect = "NoSchedule"
#             }
#           ]

#           # ----------------------------------------------------
#           # requirements
#           #
#           # Karpenter가 새 노드를 만들 때 만족해야 하는 제약 조건들입니다.
#           # 즉, 아래 조건을 만족하는 EC2만 생성 대상이 됩니다.
#           #
#           # Pending Pod 가 생겨도, 이 requirement 와 Pod 조건이 맞지 않으면
#           # 이 NodePool 로는 스케일 아웃되지 않습니다.
#           # ----------------------------------------------------
#           requirements = [
#             {
#               # amd64 아키텍처만 허용
#               key      = "kubernetes.io/arch"
#               operator = "In"
#               values   = ["amd64"]
#             },
#             {
#               # Linux OS 만 허용
#               key      = "kubernetes.io/os"
#               operator = "In"
#               values   = ["linux"]
#             },
#             {
#               # Spot 인스턴스만 허용
#               #
#               # 즉, 이 NodePool 로 확장될 때 생성되는 EC2는 모두 spot 입니다.
#               # 온디맨드로는 생성되지 않습니다.
#               #
#               # 따라서 중단 가능성이 있으며,
#               # 안정성이 더 중요하면 on-demand NodePool 을 별도로 두는 것도 고려
#               key      = "karpenter.sh/capacity-type"
#               operator = "In"
#               values   = ["spot"]
#             },
#             {
#               # 허용할 가용영역(AZ)
#               #
#               # Karpenter는 아래 AZ 중 하나를 골라 노드를 생성할 수 있습니다.
#               # 특정 AZ 자원 부족 시 다른 AZ 로 우회 가능성이 생깁니다.
#               key      = "topology.kubernetes.io/zone"
#               operator = "In"
#               values   = ["ap-northeast-2a", "ap-northeast-2b", "ap-northeast-2c"]
#             },
#             {
#               # 허용할 EC2 인스턴스 타입 제한
#               #
#               # 즉, 새 노드가 필요해도 Karpenter는 t3.medium 또는 t3.large 만 사용합니다.
#               # 더 큰 인스턴스가 필요해도 이 목록 밖이면 생성하지 못합니다.
#               #
#               # 그래서 큰 메모리/CPU를 요구하는 Pod 가 Pending 되면,
#               # 이 제한 때문에 스케일 아웃 실패가 날 수 있습니다.
#               key      = "node.kubernetes.io/instance-type"
#               operator = "In"
#               values = [
#                 "t3.medium",
#                 "t3.large",
#                 # "m6i.large"
#               ]
#             }
#           ]
#         }
#       }

#       # --------------------------------------------------------
#       # disruption 정책
#       #
#       # 이미 떠 있는 노드를 언제 정리(consolidation)할지에 대한 정책입니다.
#       #
#       # consolidationPolicy = "WhenEmptyOrUnderutilized"
#       # -> 노드가 비어 있거나(utilization 낮음) 더 효율적으로 합칠 수 있으면
#       #    Karpenter가 노드를 줄이는 방향도 검토
#       #
#       # consolidateAfter = "2m"
#       # -> 그런 상태가 2분 지속되면 consolidation 시도
#       #
#       # 즉 이 부분은 "스케일 아웃" 조건이 아니라
#       # "스케일 인 / 재배치 최적화" 쪽 설정입니다.
#       # --------------------------------------------------------
#       disruption = {
#         consolidationPolicy = "WhenEmptyOrUnderutilized"
#         consolidateAfter    = "2m"
#       }

#       # --------------------------------------------------------
#       # NodePool 전체 상한선
#       #
#       # 이 NodePool 이 관리하는 노드들의 총합이
#       # cpu 32, memory 128Gi 를 넘지 않도록 제한합니다.
#       #
#       # 즉, Pending Pod 가 많아도 이 한도를 넘는 순간
#       # 더 이상 이 NodePool 로는 스케일 아웃되지 않습니다.
#       #
#       # 참고:
#       # 이 값은 "노드 1대당"이 아니라 "NodePool 전체 합계" 개념입니다.
#       # --------------------------------------------------------
#       limits = {
#         cpu    = "32"
#         memory = "128Gi"
#       }
#     }
#   }

#   depends_on = [
#     helm_release.karpenter,
#     kubernetes_manifest.airflow_worker_ec2_nodeclass
#   ]
# }
