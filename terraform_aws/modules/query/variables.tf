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

variable "customer_web_hosting" {
  description = "Cognito 콜백과 HTTP API CORS에 추가할 고객 웹 호스팅 주소"
  type        = object({ origin = string })
  default     = null
}

variable "image_uri" {
  description = "DangUBI_Query의 arm64 Lambda 이미지 URI. null이면 조회 함수를 생성하지 않습니다."
  type        = string
  default     = null
}

variable "post_confirmation" {
  description = "가입 확인 트리거 설정. null이면 트리거를 연결하지 않습니다."
  type        = object({ lambda_arn = string })
  default     = null
}

variable "vehicle_registration_scopes" {
  description = "Event 모듈에서 전달하는 차량 등록 OAuth 스코프"
  type        = list(string)
  default     = []
}

variable "direct_login_scopes" {
  description = "기존 조회 스코프와 함께 허용하는 Cognito 직접 로그인 액세스 토큰 스코프"
  type        = list(string)
  default     = []
}
