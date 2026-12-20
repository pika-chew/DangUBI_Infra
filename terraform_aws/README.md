# DangUBI AWS Terraform

## 고객 차량 API

고객 HTTP API는 Query의 GET 라우트 4개와 Event의 차량 쓰기 라우트를 함께 제공한다.
`POST /me/vehicles`와 `PATCH /me/vehicles/{publicId}`는 기존 차량 등록 Lambda의
AWS_PROXY 통합(payload 2.0), Cognito JWT authorizer와 스코프를 공유한다.
`customer-vehicles/register` 또는 개발 환경의 `aws.cognito.signin.user.admin`을 사용한다.
CORS는 기존 웹 Origin에 GET, POST, PATCH, OPTIONS를 허용한다.

- POST는 기존처럼 FIFO 큐에 등록을 접수한다. PATCH는 큐를 거치지 않고 로그인한 사용자의 기존 차량 연결만 보완한다.
- Query 모듈의 `customer_score_table_name`과 `customer_score_table_arn`이 각각 차량 등록 함수의
  `CUSTOMER_SCORE_TABLE_NAME`과 전용 실행 역할의 `dynamodb:UpdateItem` 대상을 결정한다.
  조건 실패 시 기존 항목을 받는 `ALL_OLD`를 허용하며 별도 읽기 권한은 없다.
- 전용 역할은 기존 큐의 `sqs:SendMessage`와 자체 로그 그룹의 `logs:CreateLogStream`, `logs:PutLogEvents`를 유지한다.
  가입 확인 함수는 기존 역할과 환경변수를 유지한다. 두 함수 모두 `USER_EVENTS_QUEUE_URL`을 사용한다.

[Event 이미지 배포 및 차량 API 검증](VEHICLE_DEPLOYMENT.md)
