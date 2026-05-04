# ===== EBS CSI 드라이버 IRSA =====
# EKS Pod(ebs-csi-controller-sa)이 AWS EBS API를 호출할 수 있도록
# OIDC 기반 IAM Role을 생성하고 AmazonEBSCSIDriverPolicy를 연결합니다.
# 이 Role은 eks.tf의 cluster_addons > aws-ebs-csi-driver에서 참조됩니다.
module "irsa-ebs-csi" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-assumable-role-with-oidc"
  version = "5.39.0"

  create_role                   = true
  role_name                     = "AmazonEKSTFEBSCSIRole-${module.eks.cluster_name}"
  provider_url                  = module.eks.oidc_provider                                    # EKS OIDC Provider URL (IRSA 인증 기반)
  role_policy_arns              = [data.aws_iam_policy.ebs_csi_policy.arn]                    # data.tf에서 조회한 AWS 관리형 정책
  oidc_fully_qualified_subjects = ["system:serviceaccount:kube-system:ebs-csi-controller-sa"] # 이 SA만 AssumeRole 허용
}

# --- Airflow S3 로그 정책 ---
# Airflow 원격 로깅: 태스크 실행 로그를 S3에 저장/조회하기 위한 최소 권한 정책
# 경로: s3://<bucket>/airflow-logs/*
resource "aws_iam_policy" "airflow_s3_log_policy" {
  name = "AirflowS3LogPolicy"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListBucketLogsPrefix"
        Effect   = "Allow"
        Action   = ["s3:ListBucket"] # 버킷 내 객체 목록 조회
        Resource = "arn:aws:s3:::${var.s3_bucket_name}"
        Condition = {
          StringLike = { "s3:prefix" = ["airflow-logs/*"] } # airflow-logs/ 프리픽스만 허용
        }
      },
      {
        Sid      = "RWLogsObjects"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"] # 로그 읽기/쓰기/삭제
        Resource = "arn:aws:s3:::${var.s3_bucket_name}/airflow-logs/*"
      },
      {
        Sid      = "GetBucketLocation"
        Effect   = "Allow"
        Action   = ["s3:GetBucketLocation"] # S3 커넥션 초기화 시 필요
        Resource = "arn:aws:s3:::${var.s3_bucket_name}"
      }
    ]
  })
}

# --- Airflow Zeek 데이터 읽기 정책 ---
# Airflow DAG이 허니팟에서 수집된 Zeek 로그(HTTP, DNS, Conn)를 S3에서 읽어오기 위한 정책
# 읽기 전용 (GetObject만 허용, PutObject 없음)
# 경로: s3://<bucket>/honeypot/raw/zeek/{http,dns,conn}/*
resource "aws_iam_policy" "airflow_s3_zeek_read_policy" {
  name = "AirflowS3ZeekReadPolicy"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ListBucketPrefixes"
        Effect = "Allow"
        Action = [
          "s3:ListBucket",
          "s3:GetBucketLocation"
        ]
        Resource = "arn:aws:s3:::${var.s3_bucket_name}"
        Condition = {
          StringLike = {
            "s3:prefix" = [
              "",
              "checkpoints",
              "checkpoints/",
              "checkpoints/*",
              "silver",
              "silver/",
              "silver/*",
              "gold",
              "gold/",
              "gold/*",
              "bronze",
              "bronze/",
              "bronze/*",
              "glue",
              "glue/",
              "glue/*",
              "rag_result",
              "rag_result/",
              "rag_result/*",
              "tmp",
              "tmp/",
              "tmp/*"
            ]
          }
        }
      },
      {
        Sid    = "GetObjects"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:GetObjectVersion"
        ]
        Resource = [
          "arn:aws:s3:::${var.s3_bucket_name}/honeypot/raw/zeek/http/*",
          "arn:aws:s3:::${var.s3_bucket_name}/honeypot/raw/zeek/dns/*",
          "arn:aws:s3:::${var.s3_bucket_name}/honeypot/raw/zeek/conn/*",
          "arn:aws:s3:::${var.s3_bucket_name}/glue/*",
          "arn:aws:s3:::${var.s3_bucket_name}/bronze/*",
          "arn:aws:s3:::${var.s3_bucket_name}/silver/*",
          "arn:aws:s3:::${var.s3_bucket_name}/silver/common_records/*",
          "arn:aws:s3:::${var.s3_bucket_name}/silver/rejected_records/*",
          "arn:aws:s3:::${var.s3_bucket_name}/silver/checkpoints/*",
          "arn:aws:s3:::${var.s3_bucket_name}/gold/*",
          "arn:aws:s3:::${var.s3_bucket_name}/tmp/*"
        ]
      },
      {
        Sid    = "WriteObjects"
        Effect = "Allow"
        Action = [
          "s3:PutObject",
          "s3:DeleteObject"
        ]
        Resource = [
          "arn:aws:s3:::${var.s3_bucket_name}/glue/*",
          "arn:aws:s3:::${var.s3_bucket_name}/bronze/*",
          "arn:aws:s3:::${var.s3_bucket_name}/silver/*",
          "arn:aws:s3:::${var.s3_bucket_name}/silver/common_records/*",
          "arn:aws:s3:::${var.s3_bucket_name}/silver/rejected_records/*",
          "arn:aws:s3:::${var.s3_bucket_name}/silver/checkpoints/*",
          "arn:aws:s3:::${var.s3_bucket_name}/gold/*",
          "arn:aws:s3:::${var.s3_bucket_name}/rag_result/*",
          "arn:aws:s3:::${var.s3_bucket_name}/tmp/*"
        ]
      }
    ]
  })
}

resource "aws_iam_policy" "s3_sqs_receive_message_policy" {
  name        = "AirflowSqsReceiveMessagePolicy"
  description = "Allow Airflow triggerer to poll SQS queue for parquet trigger events"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowReadFromSpecificQueue"
        Effect = "Allow"
        Action = [
          "sqs:ReceiveMessage",
          "sqs:GetQueueAttributes",
          "sqs:GetQueueUrl",
          "sqs:ChangeMessageVisibility",
          "sqs:DeleteMessage"
        ]
        Resource = "arn:aws:sqs:ap-northeast-2:790813558211:s3-parquet-trigger-queue"
      }
    ]
  })
}

# ===== Airflow IRSA + S3 정책 =====
# Airflow의 주요 컴포넌트(API 서버, 스케줄러, 워커 등)가
# S3 버킷에 로그 저장 및 Zeek 데이터를 읽을 수 있도록 IAM Role을 부여합니다.
module "irsa-airflow" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-assumable-role-with-oidc"
  version = "5.39.0"

  create_role  = true
  role_name    = "AirflowS3Role-${module.eks.cluster_name}"
  provider_url = module.eks.oidc_provider

  # 위에서 정의한 두 커스텀 정책을(Airflow S3, Airflow Zeek) Role에 연결
  role_policy_arns = [
    aws_iam_policy.airflow_s3_log_policy.arn,       # Airflow 로그 읽기/쓰기
    aws_iam_policy.airflow_s3_zeek_read_policy.arn, # Zeek 원본 데이터 읽기 전용
    aws_iam_policy.s3_sqs_receive_message_policy.arn
  ]

  # AssumeRole을 허용할 Airflow ServiceAccount 목록
  # Helm 차트가 생성하는 SA 이름과 정확히 일치해야 합니다.
  oidc_fully_qualified_subjects = [
    # system:serviceaccount:<namespace>:<serviceaccount_name>
    "system:serviceaccount:airflow:airflow-api-server",   # API 서버 (로그 조회)
    "system:serviceaccount:airflow:airflow-scheduler",    # 스케줄러 (DAG 실행 관리)
    "system:serviceaccount:airflow:airflow-triggerer",    # 트리거러 (비동기 센서)
    "system:serviceaccount:airflow:airflow-worker",       # 워커 (실제 태스크 실행, S3 읽기/쓰기)
    "system:serviceaccount:airflow:airflow-dag-processor" # DAG 프로세서 (DAG 파싱)
  ]
}

# ===== Spark IRSA + S3 정책 =====
# Spark의 주요 컴포넌트(API 서버, 스케줄러, 워커 등)가
# S3 버킷에 로그 저장 및 Zeek 데이터를 읽을 수 있도록 IAM Role을 부여합니다.
module "irsa-spark" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-assumable-role-with-oidc"
  version = "5.39.0"

  create_role  = true
  role_name    = "SparkS3Role-eks-cluster"
  provider_url = module.eks.oidc_provider

  role_policy_arns = [
    aws_iam_policy.airflow_s3_zeek_read_policy.arn # Zeek 원본 데이터 읽기 전용
  ]

  # AssumeRole을 허용할 Airflow ServiceAccount 목록
  # Helm 차트가 생성하는 SA 이름과 정확히 일치해야 합니다.
  oidc_fully_qualified_subjects = [
    # system:serviceaccount:<namespace>:<serviceaccount_name>
    "system:serviceaccount:spark-apps:spark-sa",
    "system:serviceaccount:spark-apps:spark-streaming-sa"
  ]
}
