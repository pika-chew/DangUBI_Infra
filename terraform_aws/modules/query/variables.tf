variable "name_prefix" {
  description = "루트에서 전달하는 프로젝트·환경 이름 접두사"
  type        = string
}

variable "customer_web_urls" {
  description = "고객 웹의 로그인 콜백 및 로그아웃 후 복귀 URL"
  type = object({
    callback_url = string
    logout_url   = string
  })
}
