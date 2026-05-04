# ===== 공통 ======

variable "project_name" {
  description = "프로젝트 이름 (리소스 태그에 사용)"
  type        = string
  default     = "malware-data-pipeline"
}

variable "region" {
  description = "배포할 AWS 리전"
  type        = string
}

# ===== VPC =====

variable "vpc_cidr" {
  description = "VPC CIDR 블록"
  type        = string
}

variable "private_subnet_cidrs" {
  description = "프라이빗 서브넷 CIDR 목록 (AZ 개수와 일치해야 함)"
  type        = list(string)
}

variable "public_subnet_cidrs" {
  description = "퍼블릭 서브넷 CIDR 목록 (AZ 개수와 일치해야 함)"
  type        = set(string)
}

# ===== EKS =====

variable "cluster_name_prefix" {
  description = "EKS 클러스터 이름 프리픽스 (뒤에 랜덤 접미사가 자동 추가됨)"
  type        = string
  default     = "eks-malware"
}

# ===== 클러스터 이름 랜덤 접미사 =====
# 클러스터 이름 충돌 방지용 3자리 랜덤 문자열 생성
resource "random_string" "suffix" {
  length  = 3     # 3자리 (예: "a1b")
  special = false # 특수문자 제외 (영문+숫자만)
  upper   = false # 대문자 제외
  numeric = false # 숫자 제외
}


variable "the_number_of_vm" {
  description = "스파크 노드수 지정"
  type        = number
  default     = "3"
}

variable "cluster_version" {
  description = "EKS 쿠버네티스 버전"
  type        = string
  default     = "1.30"
}

variable "allowed_cidrs" {
  description = "EKS 퍼블릭 API 서버에 접근을 허용할 CIDR 목록"
  type        = list(string)
  sensitive   = true
  validation {
    condition     = length(var.allowed_cidrs) > 0
    error_message = "allowed_cidrs는 반드시 1개 이상 입력해야 합니다."
  }
}

variable "enable_k8s_resources" {
  type    = bool
  default = false
}

# ===== RDS =====

variable "airflow_rds_user" {
  description = "Airflow 메타스토어 DB 유저명"
  type        = string
  default     = "airflow"
}

variable "db_password" {
  description = "RDS PostgreSQL 비밀번호"
  type        = string
  sensitive   = true # 테라폼 로그에 암호가 찍히지 않게 보호!
}

variable "rds_instance_class" {
  type    = string
  default = "db.t3.micro"
  validation {
    condition     = contains(["db.t3.micro", "db.t3.small"], var.rds_instance_class)
    error_message = "허용된 RDS 인스턴스: db.t3.micro, db.t3.small"
  }
}
# ===== S3 =====

variable "s3_bucket_name" {
  description = "프로젝트 공용 S3 버킷 이름 (Airflow 로그, Zeek 데이터 등)"
  type        = string
  default     = "malware-project-bucket"
}

variable "s3_prefix" {
  type    = string
  default = "silver/common_records/"
}

locals {
  s3_prefix = "silver/common_records/dt=${formatdate("YYYY-MM-DD", timestamp())}/"
}

variable "s3_suffix" {
  type    = string
  default = ".parquet"
}

#=== sqs ====
variable "queue_name" {
  type    = string
  default = "s3-parquet-trigger-queue"
}

variable "enable_existing_cluster_lookup" {
  description = "기존 EKS 클러스터 조회 여부"
  type        = bool
  default     = false
}
