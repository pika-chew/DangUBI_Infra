variable "name_prefix" {
  description = "루트에서 전달하는 프로젝트·환경 이름 접두사"
  type        = string
}

variable "aws_account_id" {
  description = "Cognito 도메인 접두사의 중복을 피하기 위해 사용할 AWS 계정 ID"
  type        = string
}

variable "customer_web_urls" {
  description = "고객 웹의 로그인 콜백 및 로그아웃 후 복귀 URL"
  type = object({
    callback_url = string
    logout_url   = string
  })
}

variable "log_retention_days" {
  description = "고객 조회 Lambda와 HTTP API의 CloudWatch 로그 보관 기간(일)"
  type        = number
}

variable "image_uri" {
  description = "DangUBI_Query의 arm64 Lambda 이미지 URI. null이면 조회 함수를 생성하지 않습니다."
  type        = string
  default     = null
}

variable "user_events_queue_enabled" {
  description = "서울 개발 계정에서 사용자 이벤트 FIFO 큐 생성 여부"
  type        = bool
  default     = false
  nullable    = false
}
