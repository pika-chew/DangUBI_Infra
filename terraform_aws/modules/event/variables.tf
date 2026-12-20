variable "enabled" {
  description = "서울 개발 계정에서 Event ECR과 사용자 이벤트 FIFO 큐를 운영할지 여부"
  type        = bool
  nullable    = false
}

variable "name_prefix" {
  description = "프로젝트·환경 이름 접두사"
  type        = string
}

variable "aws_account_id" {
  description = "Event 리소스가 속한 AWS 계정 ID"
  type        = string
}

variable "log_retention_days" {
  description = "Event Lambda의 CloudWatch 로그 보관 기간(일)"
  type        = number
}

variable "image_uri" {
  description = "DangUBI_Event의 arm64 이미지 digest URI. null이면 Event Lambda를 생성하지 않습니다."
  type        = string
  default     = null
}

variable "customer_user_pool_id" {
  description = "차량 등록 스코프를 추가할 고객 User Pool ID"
  type        = string
}

variable "customer_user_pool_name" {
  description = "가입 확인 트리거를 연결하기 전에 조회할 기존 고객 User Pool 이름"
  type        = string
}

variable "customer_score_table_name" {
  description = "차량 연결 정보를 보완할 Query 테이블 이름"
  type        = string
  nullable    = false
}

variable "customer_score_table_arn" {
  description = "차량 등록 Lambda의 UpdateItem 권한을 제한할 테이블 ARN"
  type        = string
  nullable    = false
}

variable "customer_api" {
  description = "차량 등록 라우트를 추가할 기존 고객 HTTP API"
  type = object({
    id            = string
    execution_arn = string
    authorizer_id = string
    stage_name    = string
  })
}

variable "direct_login_scopes" {
  description = "기존 등록 스코프와 함께 허용하는 Cognito 직접 로그인 액세스 토큰 스코프"
  type        = list(string)
  default     = []
}
