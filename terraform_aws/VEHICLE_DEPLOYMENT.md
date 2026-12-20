# 차량 정보 보완 API 배포

1. DangUBI_Event main의 Jenkins 성공 빌드에서 `reports/image-uri.txt`를 확인한다.
   `event-image.auto.tfvars.json`의 `event_image_uri`에 Event ECR의 전체 digest URI를 지정한다.
   arm64 이미지에는 기존 `/var/task/post-confirmation`과 `/var/task/vehicle-registration`이 모두 필요하다.
   PATCH는 후자의 routeKey로 분기한다.
2. Terraform 루트에서 아래 검사를 실행한다. 배포 계정에는 새 실행 역할에 대한
   `iam:PassRole`과 역할·인라인 정책 관리 권한이 필요하다.
   Jenkins의 TFLint, Gitleaks, Checkov 결과도 확인한다.

   ```sh
   terraform init
   terraform fmt -check -recursive
   terraform validate
   terraform test -filter=tests/event_lambda.tftest.hcl
   terraform plan
   ```

3. 최초 배포 plan에서 전용 역할, 인라인 정책, PATCH 호출 권한과 라우트 생성을 확인한다.
   두 Event 함수의 이미지는 제자리에서 갱신하고 차량 등록 함수만 역할과 테이블 환경변수를 변경한다.
   고객 API는 CORS에 PATCH만 추가한다. 삭제·교체 또는 Query Lambda, 테이블, 큐 변경이 보이면 중지한다.
   전체 상태를 새로 읽은 plan이 성공한 뒤 Jenkins에서 승인한다.
4. API 검증 후 웹의 보완 기능을 활성화한다. 기존 Sync, outbox, PostgreSQL 및 DynamoDB 스키마 작업은 없다.

## 배포 후 검증

테스트 계정의 Cognito access token과 JSON 본문을 사용한다. PATCH 성공은 데이터를 변경하므로
누락 필드가 있는 테스트 차량을 미리 확보한다. 신규 POST로 등록한 차량은 이미 두 값이 채워진다.

1. 별도 차량으로 기존 등록 요청을 보낸다. `POST /me/vehicles`에 새 `Idempotency-Key`와 유효한 등록 본문을 보내 202를 확인한다.
2. `GET /me/vehicles`에서 기존 테스트 차량의 `publicId`와 누락 필드를 확인한다.
   `PATCH /me/vehicles/{publicId}`에 빠진 필드만 보낸다. 두 필드가 모두 없을 때의 예시는 다음과 같다.

   ```json
   {"vehicleModel":"아반떼","plateNumber":"12가 3456"}
   ```

3. 본문 없는 204를 확인한다. 동일 요청은 409다. 요청한 필드 중 하나라도 이미 설정되어 있으면 전체 갱신이 거부된다.
   Event는 JWT의 `sub`로 `USER#<sub>`와 `LINK#<publicId>` 키를 구성한다. 연결이 없으면 404다.
4. `GET /me/vehicles`에서 입력한 값과 기존 값 보존을 확인한다. 허용된 웹 Origin의 OPTIONS 응답에 PATCH가 포함되는지도 확인한다.

롤백 시 웹의 보완 기능을 먼저 중단하고 라우트와 이미지 변경을 함께 되돌린 plan을 검토한다.
이전에 보완된 차량 정보는 인프라 롤백으로 복원되지 않는다.
