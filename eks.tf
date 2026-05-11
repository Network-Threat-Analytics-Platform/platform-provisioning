# ===== EKS 클러스터 모듈 =====
# terraform-aws-modules/eks/aws 공식 모듈을 사용하여 EKS 클러스터를 생성합니다.
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.15.1" #"20.8.5"

  name               = local.cluster_name
  kubernetes_version = var.cluster_version

  endpoint_private_access                  = true
  endpoint_public_access                   = true
  endpoint_public_access_cidrs             = var.allowed_cidrs
  enable_cluster_creator_admin_permissions = true # 클러스터 생성자에게 admin 권한 자동 부여

  # --- EKS 애드온 설정 ---
  # 클러스터 운영에 필수적인 관리형 애드온들을 설치합니다.
  addons = {
    coredns = { # 클러스터 내부 DNS 해석 (서비스 디스커버리)
      most_recent = true
    }
    kube-proxy = { # 노드에서 서비스 → Pod 트래픽 라우팅
      most_recent = true
    }
    vpc-cni = { # Pod에 VPC IP를 직접 할당 (AWS 네이티브 네트워킹)
      before_compute = true
    }
    aws-ebs-csi-driver = { # EBS 볼륨을 PersistentVolume으로 사용 (Kafka 등 스테이트풀 워크로드)
      service_account_role_arn = module.irsa-ebs-csi.iam_role_arn
      most_recent              = true
    }
    metrics-server = { # 쿠버네티스 클러스터의 노드 및 Pod 리소스 사용량 모니터링
      most_recent = true
    }
    eks-pod-identity-agent = { # 카펜더 사용을 위해 필요
      most_recent = true
    }
  }

  # --- 네트워크 설정 ---
  enable_irsa = true                       # IRSA(IAM Roles for Service Accounts) 활성화
  vpc_id      = module.vpc.vpc_id          # 클러스터가 배포될 VPC
  subnet_ids  = module.vpc.private_subnets # 컨트롤 플레인 ENI가 배치될 프라이빗 서브넷

  # ===== 관리형 노드 그룹 정의 =====
  # 각 노드 그룹은 특정 워크로드 전용으로 분리하여 리소스 격리 & 비용 최적화
  eks_managed_node_groups = {

    # --- Airflow 노드 그룹 (현재 비활성 - 비용 절감) ---
    # Airflow 스케줄러, 웹서버 등이 배치될 노드 그룹
    # nodeSelector의 role=airflow 라벨로 Helm 차트에서 해당 노드를 타겟팅
    # AL2023_x86_64_STANDARD → 있음, 일반 x86_64 노드용
    # AL2023_ARM_64_STANDARD → 있음, ARM/Graviton 노드용
    # AL2023_x86_64_NVIDIA → GPU 노드용
    # AL2023_x86_64_NEURON → Inferentia/Trainium 계열용(AI 추론 가속)

    airflow-core = {
      name           = "airflow-core"
      capacity_type  = "ON_DEMAND"
      instance_types = ["t3.medium"]
      ami_type       = "AL2023_x86_64_STANDARD"
      min_size       = 3 # 3개 AZ에 각 1대씩 고가용성 보장
      max_size       = 4
      desired_size   = 3
      subnet_ids     = module.vpc.private_subnets
      labels = {
        role       = "airflow" # Helm nodeSelector 매칭용
        node-class = "ec2"     # EC2 기반 노드 식별
      }
      taints = {
        dedicated = {
          key    = "dedicated"
          value  = "airflow"
          effect = "NO_SCHEDULE" # toleration 없는 Pod 스케줄링 차단
        }
      }
      tags = {
        "k8s.io/cluster-autoscaler/enabled"                    = "true"
        "k8s.io/cluster-autoscaler/${module.eks.cluster_name}" = "owned"
      }
    }

    airflow-worker = {
      name           = "airflow-worker"
      capacity_type  = "SPOT"                   # 비용 절감을 위한 스팟 인스턴스
      instance_types = ["t3.large"]             # vCPU 2 / Memory 8GiB
      ami_type       = "AL2023_x86_64_STANDARD" # Amazon Linux 2023 AMI
      min_size       = 1
      max_size       = 5
      desired_size   = 1
      subnet_ids     = module.vpc.private_subnets
      labels = {
        dedicated  = "airflow-worker" # Helm nodeSelector 매칭용
        node-class = "ec2"            # EC2 기반 노드 식별
      }
      taints = {
        dedicated = {
          key    = "dedicated"
          value  = "airflow-worker"
          effect = "NO_SCHEDULE" # toleration 없는 Pod 스케줄링 차단
        }
      }
    }

    # --- ALB Controller 및 k8s 리소스 시스쳄 노드 그룹 ---

    kube-system = {
      name           = "kube-system"
      capacity_type  = "SPOT"
      instance_types = ["t3.small"] # vCPU 2 / Memory 2GiB
      desired_size   = 2
      subnet_ids     = module.vpc.private_subnets
      labels = {
        role = "alb"
      }
    }

    # --- Kafka  데이터 처리 노드 그룹 ---
    # Kafka 브로커 + Spark 워커가 함께 실행되는 데이터 파이프라인 전용 노드
    # taint로 다른 Pod이 스케줄링되지 않도록 격리

    # kafka = {
    #   name           = "kafka"
    #   capacity_type  = "SPOT"
    #   instance_types = ["t3.medium"]            #vCPU 2 / 메모리 4GiB
    #   ami_type       = "AL2023_x86_64_STANDARD" # Amazon Linux 2023 AMI

    #   min_size     = 2 # Kafka 최소 3 브로커 (복제 계수 3 충족)
    #   max_size     = 3
    #   desired_size = 2 # 평상시 3대 유지

    #   subnet_ids = module.vpc.private_subnets # 프라이빗 서브넷에 배치

    #   # 노드 라벨: Kafka Helm 차트에서 nodeSelector로 타겟팅
    #   labels = {
    #     dedicated  = "kafka" # 데이터 처리 전용 노드 식별
    #     node-class = "ec2"   # EC2 기반 노드 식별
    #   }

    #   # Taint: 데이터 처리 워크로드만 이 노드에 스케줄링되도록 격리
    #   # 해당 toleration이 없는 Pod은 이 노드에 배치 불가
    #   taints = {
    #     dedicated = {
    #       key    = "dedicated"
    #       value  = "kafka"
    #       effect = "NO_SCHEDULE" # toleration 없는 Pod 스케줄링 차단
    #     }
    #   }
    # }

    monitoring = {
      name           = "monitoring"
      capacity_type  = "SPOT"
      instance_types = ["t3.medium"]            #vCPU 2 / 메모리 4GiB
      ami_type       = "AL2023_x86_64_STANDARD" # Amazon Linux 2023 AMI

      min_size     = 2
      max_size     = 3
      desired_size = 2

      subnet_ids = module.vpc.private_subnets # 프라이빗 서브넷에 배치

      # 노드 라벨: Kafka Helm 차트에서 nodeSelector로 타겟팅
      labels = {
        dedicated  = "monitoring" # 데이터 처리 전용 노드 식별
        node-class = "ec2"        # EC2 기반 노드 식별
      }

      # Taint: 데이터 처리 워크로드만 이 노드에 스케줄링되도록 격리
      # 해당 toleration이 없는 Pod은 이 노드에 배치 불가
      taints = {
        dedicated = {
          key    = "dedicated"
          value  = "monitoring"
          effect = "NO_SCHEDULE" # toleration 없는 Pod 스케줄링 차단
        }
      }
    }

    # --- Spark 데이터 처리 노드 그룹 ---
    # spark = {
    #   name           = "spark"
    #   capacity_type  = "ON_DEMAND"
    #   instance_types = ["m6i.large"]            #t3.medium vCPU 2 / 메모리 8GiB (Kafka 브로커에 적합)
    #   ami_type       = "AL2023_x86_64_STANDARD" # Amazon Linux 2023 AMI

    #   min_size     = var.the_number_of_vm     # Kafka 최소 3 브로커 (복제 계수 3 충족)
    #   max_size     = var.the_number_of_vm + 1 # Spark 작업 시 1대 추가 스케일 아웃 가능
    #   desired_size = var.the_number_of_vm     # 평상시 3대 유지

    #   subnet_ids = module.vpc.private_subnets # 프라이빗 서브넷에 배치

    #   # 노드 라벨: Kafka Helm 차트에서 nodeSelector로 타겟팅
    #   labels = {
    #     dedicated  = "spark" # 데이터 처리 전용 노드 식별
    #     node-class = "ec2"   # EC2 기반 노드 식별
    #   }
    # }

    # neo4j = {
    #   name           = "neo4j"
    #   capacity_type  = "ON_DEMAND"
    #   instance_types = ["t3.medium"]            # m7i.large = 범용EC2 인스턴스 스펙 2 vCPU / 8 GiB 메모리
    #   ami_type       = "AL2023_x86_64_STANDARD" # Amazon Linux 2023 AMI

    #   min_size     = 1
    #   max_size     = 2
    #   desired_size = 1 # 평상시 1대 유지

    #   # subnet_ids = module.vpc.private_subnets # 프라이빗 서브넷에 배치

    #   # 2a에 있는 private subnet만 지정
    #   subnet_ids = [
    #     module.vpc.private_subnets[0]
    #   ]

    #   labels = {
    #     dedicated  = "neo4j" # 데이터 처리 전용 노드 식별
    #     node-class = "ec2"   # EC2 기반 노드 식별
    #   }

    #   # Taint: 데이터 처리 워크로드만 이 노드에 스케줄링되도록 격리
    #   # 해당 toleration이 없는 Pod은 이 노드에 배치 불가
    #   taints = {
    #     dedicated = {
    #       key    = "dedicated"
    #       value  = "neo4j"
    #       effect = "NO_SCHEDULE" # toleration 없는 Pod 스케줄링 차단
    #     }
    #   }
    # }

    argocd = {
      name           = "argocd"
      capacity_type  = "ON_DEMAND"
      instance_types = ["t3.medium"] #2 vCPU, 4.0 GiB 메모리
      ami_type       = "AL2023_x86_64_STANDARD"

      min_size     = 1
      max_size     = 2
      desired_size = 1

      subnet_ids = module.vpc.private_subnets # 프라이빗 서브넷에 배치

      labels = {
        dedicated  = "argocd" # 데이터 처리 전용 노드 식별
        node-class = "ec2"    # EC2 기반 노드 식별
      }

      # Taint: 데이터 처리 워크로드만 이 노드에 스케줄링되도록 격리
      # 해당 toleration이 없는 Pod은 이 노드에 배치 불가
      taints = {
        dedicated = {
          key    = "dedicated"
          value  = "argocd"
          effect = "NO_SCHEDULE" # toleration 없는 Pod 스케줄링 차단
        }
      }
    }

  }
}

# ===== kubeconfig 자동 업데이트 =====
# 클러스터 생성/삭제 시 로컬 kubeconfig를 자동으로 갱신합니다.
resource "null_resource" "update_kubeconfig" {
  # 클러스터 이름이나 엔드포인트가 변경되면 재실행
  triggers = {
    cluster_name = module.eks.cluster_name
    endpoint     = module.eks.cluster_endpoint
  }

  # 생성 시: kubeconfig에 클러스터 컨텍스트 추가
  provisioner "local-exec" {
    when    = create
    command = "aws eks update-kubeconfig --name ${self.triggers.cluster_name} --region ap-northeast-2"
  }
  # 삭제 시: 관련 리소스 정리 스크립트 실행
  provisioner "local-exec" {
    when    = destroy
    command = "CLUSTER_NAME=${self.triggers.cluster_name} ./cleanup.sh"
  }
}
