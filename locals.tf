locals {
  # 클러스터 이름에 랜덤 접미사 붙여 중복/충돌 방지
  cluster_name = "${var.cluster_name_prefix}-${random_string.suffix.result}"
}
