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
