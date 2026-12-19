# DangUBI Ansible

Ansible로 OpenStack VM 위에 올라가는 인프라를 구축/관리합니다.

- Ansible Control Node: jenkins-vm

---
<br>

## Control node setup

Ansible을 설치하고, 이 디렉토리를 통해 플레이북 실행

```bash
python3 -m venv ~/ansible-venv
source ~/ansible-venv/bin/activate
pip install ansible
ansible-galaxy collection install -r collections/requirements.yml

ansible all -m ping
```

---
<br>

## Jenkins setup

```bash
ansible-playbook playbooks/jenkins-docker.yml
# Docker 그룹 권한 적용을 위해 jenkins-vm에 다시 로그인
ansible-playbook playbooks/jenkins.yml
```
`jenkins-docker.yml`: Docker 공식 APT 저장소로 Docker Engine, Compose 플러그인 설치, arm64 이미지 빌드용 QEMU 에뮬레이션(`qemu-user-static`) 설치
`jenkins.yml`: `/opt/jenkins`에서 커스텀 이미지를 빌드하고 Docker Compose로 Jenkins 실행

- 접속: `http://<jenkins-vm 주소>:8080`
- Jenkins 홈: `/var/lib/jenkins` (Cinder 볼륨 마운트 경로, 컨테이너의 `/var/jenkins_home`에 bind mount)
- 이미지 태그, MTU, HTTP 타임아웃: `roles/jenkins/defaults/main.yml`
- 플러그인 목록: `roles/jenkins/files/plugins.txt`
  (Dockerfile/plugins.txt를 바꾸면 `jenkins_image` 태그 끝 숫자를 올려 재빌드)

### 컨테이너 구성

- 이미지: `jenkins/jenkins:lts-jdk21` + docker CLI + 플러그인 사전 설치 (`roles/jenkins/files/Dockerfile`)
- Docker 빌드: 호스트의 `/var/run/docker.sock`을 마운트하고 docker 그룹 GID를 컨테이너에 추가해 호스트 데몬으로 이미지 빌드/푸시
- 네트워크: 컨테이너 네트워크 MTU를 `jenkins_docker_mtu`(기본 1450)로 맞춤. VM NIC MTU보다 크면 HTTPS 연결이 멈출 수 있음
- 재시작 정책 `unless-stopped`, `/login` 헬스체크, 타임존 `Asia/Seoul`
- 디스크 정리: systemd timer `docker-prune.timer`가 매주 일요일 04:00(KST)에 컨테이너가 참조하지 않는 이미지와 빌드 캐시를 삭제 (`jenkins_docker_prune_schedule`). 볼륨(Go/Gradle 캐시)은 유지

### 초기 admin 비밀번호

```bash
docker exec jenkins cat /var/jenkins_home/secrets/initialAdminPassword
```

---
<br>

## Observability setup

모니터링 VM 두 대(active-standby)에 같은 관측 백엔드를 구축합니다.

| VM | 컴퓨트 | Floating IP | 사설 IP |
|---|---|---|---|
| `observability-vm` | cmp1 | `10.20.0.140` | `172.16.20.20` |
| `observability-2` | cmp2 | `10.20.0.141` | `172.16.20.21` |
| Grafana VIP (keepalived) | - | `10.20.0.142` | `172.16.20.25` |

- Ansible은 Floating IP로 접속 (`inventory/hosts.yml`의 `monitoring` 그룹, 두 VM 모두 같은 role)
- 저장소 데이터는 Cinder 볼륨 없이 인스턴스 루트 디스크(120GB)에 저장

```bash
# 최초 1회: jenkins-vm에서 SSH 접속해 host key 등록, sudo 확인
ssh ubuntu@10.20.0.140 'sudo -n true && echo sudo-ok'
ssh ubuntu@10.20.0.141 'sudo -n true && echo sudo-ok'

ansible monitoring -m ping
ansible-playbook playbooks/monitoring-docker.yml
```
`monitoring-docker.yml`: `docker` 롤로 Docker Engine, Compose 플러그인 설치. 이미지를 빌드하지 않으므로 QEMU 에뮬레이션은 설치하지 않음(`docker_arm64_emulation: false`)

### Prometheus · Alertmanager · Grafana

```bash
# 최초 1회: 비밀값을 Vault로 암호화해 저장
ansible-vault create inventory/group_vars/monitoring/vault.yml
#   vault_grafana_admin_password: <비밀번호>
#   vault_alertmanager_slack_webhook_url: <Slack Incoming Webhook URL>

ansible-playbook playbooks/monitoring.yml --ask-vault-pass
```
`monitoring.yml`: `/opt/monitoring`에 설정 파일과 `docker-compose.yml`을 만들고 Docker Compose로 실행

| 서비스 | 포트 | 데이터 경로 |
|---|---|---|
| Prometheus | 9090 | `/var/lib/monitoring/prometheus` |
| Alertmanager | 9093 (클러스터 9094 tcp/udp) | `/var/lib/monitoring/alertmanager` |
| Grafana | 3000 | `/var/lib/monitoring/grafana` |

- 이미지 버전, 포트, 보관 기간(30일 / 40GB), MTU: `roles/monitoring/defaults/main.yml`
- 알림 규칙: `roles/monitoring/files/rules/` (Jinja 렌더링 없이 복사)
  - `base.yml`: Watchdog, TargetDown, Alertmanager 클러스터 멤버 부족, openstack-exporter 수집 끊김(VIP 보유 VM 기준)
  - `node.yml`: 노드 디스크·메모리, Alloy 데이터 끊김 (물리 노드 + K8s 노드 공통), 물리 노드 무선 업링크(끊김·끊김 반복·2.4GHz 연결·신호 약함)
  - `kubernetes.yml`: 노드 NotReady, Pod·Deployment·Job 상태, etcd, API 서버, CoreDNS
  - `sync.yml`: 연결 후보 차량 소진, 가입 이벤트 유실 의심(Cognito에만 있는 사용자), 가입 대조 3시간 이상 실패. data-pipeline 채널
  - `vault.yml`: Raft 3노드 기준. 클러스터(active 노드 없음 critical, 장애 허용치 0·leader 잦은 전환 warning), 노드(sealed 또는 응답 없음 warning, audit 기록 실패 critical), 스냅샷 백업 26시간 이상 실패·메트릭 없음
  - 배포 전 문법 검사: `promtool check rules` (prom/prometheus 이미지에 포함)
- Grafana 데이터소스(Prometheus, Loki, Alertmanager, PostgreSQL, CloudWatch): `roles/monitoring/files/grafana/provisioning/` 로 자동 등록
- Grafana 대시보드: `provisioning/dashboards/json/<폴더>/<uid>.json`. 화면에서 고친 뒤 `scripts/grafana-export.py`로 내보내 커밋
- Grafana 일반 계정: Grafana API로 생성(`tasks/grafana_users.yml`), 비밀번호는 Ansible Vault
- Prometheus는 `--web.enable-remote-write-receiver`로 Alloy의 remote_write를 받음
- Alertmanager는 모든 알림을 Slack으로 보낸다(해결 알림 포함). Watchdog만 `null`로 버리며, 이후 외부 하트비트로 연결
- Alertmanager 설정 검사: 모니터링 VM에서 `docker exec alertmanager amtool check-config /etc/alertmanager/alertmanager.yml`
- 설정 파일이 바뀌면 해당 컨테이너만 재시작(handler)
- Grafana 관리자 비밀번호는 Grafana DB가 처음 만들어질 때만 적용됨

### 이중화 (active-standby)

- 데이터: Alloy가 두 VM의 고정 IP로 같은 데이터를 보낸다. 한 대가 멈춘 동안의 메트릭은 Alloy WAL(약 8시간)에 쌓였다가 복구 후 다시 전송된다 (`prometheus_out_of_order_time_window: 8h`). 로그는 다시 보내지지 않는다
- 알림: 두 Alertmanager가 9094로 클러스터를 이루고, 두 Prometheus가 두 Alertmanager에 모두 보낸다. Slack에는 한 번만 간다
- Grafana: keepalived VIP `10.20.0.142:3000`으로 접속. unicast VRRP, router id 53(K8s API 51, Vault 52), `nopreempt`. Grafana `/api/health`가 30초 실패하면 VIP가 넘어간다
- openstack-exporter: VIP를 가진 VM에서만 실행(compose profile `vip`, keepalived notify 스크립트 `/usr/local/bin/monitoring-vip-notify`)
- VIP를 원래 VM으로 되돌릴 때: 현재 VIP를 가진 VM에서 `sudo systemctl restart keepalived`
- 설정: `group_vars/monitoring/vars.yml`(`monitoring_vip`, 상대 VM 주소 계산), `roles/monitoring/tasks/keepalived.yml`

### Alloy

모니터링 VM(자기 감시), OpenStack 물리 노드, 단독 VM(jenkins-vm, vault-vm·vault-2·vault-3)에 Alloy를 설치합니다.

| 그룹 | 호스트 | `cluster` 라벨 | 전송 주소 (메트릭 9090 / 로그 3100) | 수집 로그 |
|---|---|---|---|---|
| `monitoring` | observability-vm, observability-2 | VM 이름 | `localhost` + 상대 VM 사설 IP | journald: docker·alloy·ssh·keepalived, 컨테이너 |
| `openstack_nodes` | os-ctl1~3, os-cmp1~2 | `openstack` | `10.20.0.140`, `10.20.0.141` (같은 내부망이라 직접 전송) | Kolla 서비스 로그 파일, journald: NetworkManager·wpa_supplicant |
| `jenkins` | jenkins-vm | `jenkins-vm` | `172.16.20.20`, `172.16.20.21` (사설 IP) | journald: docker·alloy·ssh, jenkins 컨테이너 |
| `vault` | vault-vm, vault-2, vault-3 | 노드 이름 (`vault-vm`·`vault-2`·`vault-3`) | `172.16.20.20`, `172.16.20.21` (사설 IP) | journald: vault·vault-backup·keepalived·alloy·ssh |

```bash
# 최초 1회: jenkins-vm의 SSH 키를 물리 노드에 등록
ssh-copy-id pika1@10.20.0.2   # pika2@10.20.0.3, pika3@10.20.0.4, hong@10.20.0.5도 동일

# 물리 노드는 sudo 비밀번호가 필요하므로 --ask-become-pass
ansible-playbook playbooks/alloy.yml --limit openstack_nodes --ask-become-pass
ansible-playbook playbooks/alloy.yml --limit monitoring --ask-vault-pass
ansible-playbook playbooks/alloy.yml --limit jenkins,vault
```
`alloy.yml`: Grafana 공식 APT 저장소로 Alloy를 설치하고 systemd 서비스로 실행

- 수집: 호스트 메트릭(`prometheus.exporter.unix`), Alloy 자신의 상태(`prometheus.exporter.self`)
- 전송: `alloy_remote_write_urls`(목록)의 모든 주소로 remote write(모니터링 VM 두 대에 같이 전송), 모든 메트릭에 `env`·`cluster` 라벨 추가
- 그룹별 설정(`alloy_cluster`, `alloy_remote_write_urls`): `inventory/group_vars/<그룹>/vars.yml`
- 설정 파일: `/etc/alloy/config.alloy` (배포 전 `alloy fmt`로 문법 검사)
- 외부 exporter 수집: 호스트별 `alloy_scrape_jobs`(`inventory/hosts.yml`)에 지정한 주소를 scrape. `instance` 라벨은 호스트명
  - OpenStack 노드는 Kolla-Ansible이 띄운 exporter를 수집 (아래 표)
- 기본으로 꺼진 콜렉터 추가: `alloy_enable_collectors`. 물리 노드는 `wifi`(무선 주파수·신호 세기·비컨 손실, `node_wifi_*`)
- 네트워크 메트릭에서 가상 인터페이스(docker veth, OpenStack tap/qvo/qvb/qbr) 제외: `alloy_netdev_device_exclude`
- 디버깅 UI: `127.0.0.1:12345` (외부 미노출, `ssh -L 12345:localhost:12345`로 접속)
- `instance` 라벨은 기본이 OS 호스트명. VM 이름과 다르면 `alloy_instance`로 지정 (vault-vm)
- 단독 VM의 서비스 메트릭: vault 노드는 Vault `/v1/sys/metrics`, jenkins-vm은 Prometheus 플러그인 `/prometheus/` (`alloy_scrape_jobs`)
  - Vault 메트릭에는 Vault가 붙인 `cluster="dangubi-vault"`가 남아 노드 이름 라벨을 덮어쓴다. Vault 메트릭에서 노드를 구분할 때는 `instance`를 쓴다 (호스트 메트릭·로그의 `cluster`는 노드 이름)
  - Jenkins 플러그인은 누적 값(카운터) 이름 끝에 `_total`을 붙임. 예: `default_jenkins_builds_success_build_count_total`, `default_jenkins_builds_total_build_count_total`
  - Vault audit 로그는 Alloy가 `detected_level`을 직접 붙임 (`error` 값이 없으면 info, 있으면 warn). JSON의 `error` 필드 이름 때문에 Loki가 error로 잘못 분류하는 것을 막기 위함
- 로그: `alloy_loki_urls`(목록)를 지정한 그룹만 수집, 목록의 모든 주소로 전송. 라벨 `env`·`cluster`·`node`
  - Kolla 로그 파일: `alloy_kolla_log_services`. 라벨 `service`·`component`
  - journald: systemd 서비스는 `alloy_journal_units`(라벨 `unit`), 컨테이너는 `alloy_journal_containers`(라벨 `container`)
  - 그 밖의 로그 파일: `alloy_file_logs` (경로 + 라벨). vault-vm의 audit 로그
  - 컨테이너 로그는 compose의 `logging.driver: journald`로 journal에 쌓임 (monitoring, jenkins role). `docker logs`도 그대로 사용 가능

### Kolla-Ansible exporter (OpenStack 서비스 메트릭)

OpenStack 노드의 `/etc/kolla/globals.yml`에서 Prometheus 서버·Alertmanager·node_exporter 등은 끄고 exporter만 켭니다. exporter는 Kolla 관리망(`10.10.0.x`)에만 열리므로 각 노드의 Alloy가 자기 노드의 exporter를 수집합니다.

| job | 포트 | 노드 | 내용 |
|---|---|---|---|
| `mysqld` | 9104 | os-ctl1~3 | MariaDB(Galera) 연결·쿼리·동기화 상태 |
| `rabbitmq` | 15692 | os-ctl1~3 | RabbitMQ 내장 플러그인. 큐 적체, 연결 수 |
| `libvirt` | 9177 | os-ctl1~3, os-cmp1~2 | VM별 CPU·메모리·디스크 |

```bash
# OpenStack 노드(os-ctl1, ~/kolla-deploy)에서. Kolla 인벤토리 [monitoring]에 os-ctl1 추가 후
kolla-ansible deploy -i multinode -t prometheus --ask-become-pass
kolla-ansible reconfigure -i multinode -t rabbitmq --ask-become-pass   # RabbitMQ 재시작 주의
```

### openstack-exporter (모니터링 VM)

OpenStack API 상태와 VM·자원 현황(`job="openstack"`)은 모니터링 VM의 `openstack-exporter` 컨테이너(monitoring role)가 수집합니다. ctl 노드에서 돌리면 ctl 장애 시연 때 exporter도 같이 죽기 때문입니다. OpenStack API 부하를 늘리지 않도록 VIP를 가진 VM에서만 실행합니다.

- API 주소: Kolla 내부 VIP `http://10.10.0.10:5000/v3`, 서비스 카탈로그도 internal 엔드포인트 사용
- 계정: admin (placement 자원과 전체 프로젝트 VM 상태에 필요). 비밀번호는 `vault_openstack_exporter_password`
- 포트: `127.0.0.1:9180`. 같은 VM의 Alloy가 60초 간격으로 수집 (`group_vars/monitoring`의 `alloy_scrape_jobs`)
- Kolla exporter(os-ctl1:9198)는 `globals.yml`에서 `enable_prometheus_openstack_exporter: "no"`로 끔

### HA 상태 textfile (VIP 보유, RabbitMQ 리더)

컨트롤 노드(`openstack_control`: os-ctl1~3)에서 15초마다 스크립트(systemd timer)가 HA 상태를 `/var/lib/node_exporter/textfile/*.prom`에 기록하고, Alloy textfile 수집기(`alloy_textfile_directory`)가 호스트 메트릭과 함께 보냅니다.

| 메트릭 | 내용 |
|---|---|
| `kolla_vip_holder{vip}` | 이 노드가 Kolla 내부 VIP(10.10.0.10)를 갖고 있으면 1 |
| `rabbitmq_quorum_queue_leaders{node}` | 이 노드의 RabbitMQ가 리더인 쿼럼 큐 수 (각 노드가 자기 것만 기록, 리더가 없으면 0. `sum`해도 중복 없음) |
| `rabbitmq_leader_scrape_success` | `rabbitmqctl list_queues` 성공 여부 (0이면 리더 지표가 갱신되지 않음) |

```bash
# 1) 폴더·스크립트·timer 배포 (먼저)
ansible-playbook playbooks/ha-textfile.yml --limit os-ctl1 --check --diff --ask-become-pass
ansible-playbook playbooks/ha-textfile.yml --ask-become-pass
# 2) Alloy 설정에 textfile 블록 추가
ansible-playbook playbooks/alloy.yml --limit openstack_control --ask-become-pass
```

### 블록 I/O 지연 (ebpf_exporter)

PG(CNPG) 인스턴스가 올라간 호스트(`openstack_pg_hosts`: os-ctl1, os-cmp1, os-cmp2)에서 [ebpf_exporter](https://github.com/cloudflare/ebpf_exporter)가 블록 장치 요청의 발행부터 완료까지 걸린 시간을 eBPF로 재서 히스토그램으로 내보냅니다. 같은 호스트의 Alloy가 `127.0.0.1:9435`를 수집합니다(`job="ebpf"`).

| 메트릭 | 내용 |
|---|---|
| `ebpf_exporter_bio_latency_seconds{device, operation}` | 장치(sdX = iSCSI, loopN = 이미지 파일, nvme0n1 = 실제 디스크)별·동작(read/write/flush 등)별 지연 히스토그램 |

- 릴리스 묶음(`ebpf_exporter_with_examples`)에 들어 있는 컴파일된 biolatency 예제를 그대로 씁니다. 커널 BTF(`/sys/kernel/btf/vmlinux`)가 필요합니다.
- dm(thin·linear)은 요청 단위로 처리하지 않는 장치라 이 히스토그램에 나오지 않을 수 있습니다.

```bash
# 1) ebpf_exporter 배포 (먼저). 첫 설치는 --check로 미리 볼 수 없음 (내려받지 않으면 압축 풀기 단계가 실패)
ansible-playbook playbooks/ebpf-exporter.yml --limit os-cmp1 --ask-become-pass
ansible-playbook playbooks/ebpf-exporter.yml --ask-become-pass
# 2) Alloy 설정에 ebpf 수집 추가
ansible-playbook playbooks/alloy.yml --limit openstack_pg_hosts --ask-become-pass
```

---
<br>

## Vault setup

Vault는 `vault-vm`, `vault-2`, `vault-3`에서 Raft를 사용합니다. 데이터 경로는 각 VM의 `/opt/vault/data`입니다. 클라이언트 주소는 내부 `https://172.16.20.33:8200`, 외부 `https://10.20.0.173:8200`입니다. Ansible은 인벤토리에 등록한 VM별 Floating IP로 접속합니다.

1. Terraform으로 Vault VIP 네트워크를 적용하고 기존 Vault의 Raft 스냅샷을 확인합니다.
2. `ansible-playbook playbooks/vault.yml --limit vault-2`를 실행합니다. 기존 클러스터의 키로 unseal하고, 리더에서 `vault operator raft list-peers`로 합류를 확인합니다. `vault-3`도 같은 순서로 합류시킵니다. 복제본에서 `vault operator init`을 실행하면 별도 클러스터가 생깁니다.
3. 두 복제본이 unseal되어 투표 멤버로 동작하는 것을 확인한 뒤 `--limit vault-vm`으로 기존 노드를 갱신하고 다시 unseal합니다.
4. 기존 CA로 두 VIP 주소(172.16.20.33, 10.20.0.173)의 `/v1/sys/health`를 조회해 active 응답(HTTP 200)을 확인한 후 클라이언트 주소를 전환합니다.
   - 사설 VIP는 sg-vault가 허용한 출발지(k8s 노드, vault 노드)에서만 열린다. jenkins-vm에서는 FIP(10.20.0.173)로 확인한다

새 노드를 추가할 때 주의할 점 (2026-12-19 3노드 확장 때 확인)

- 새 VM에는 OpenStack 키페어 `pika1-key`만 들어간다. jenkins-vm의 키(`~/.ssh/id_ed25519.pub`)는 `pika1-key` 개인키로 접속해 `authorized_keys`에 추가하고, jenkins-vm의 `known_hosts`에도 등록한 뒤 플레이북을 실행한다
- 복제본에서는 `vault operator init`을 실행하지 않는다. unseal하면 `retry_join`으로 기존 클러스터에 붙는다
- `--limit` 없이 실행하면 vault-vm부터 재시작되므로 노드별로 나눠 실행한다

### VIP (keepalived)

- keepalived가 `/v1/sys/health`가 200(active)인 노드에만 VIP 172.16.20.33을 붙인다. standby(429)·sealed(503) 노드는 FAULT 상태로 VIP를 가져가지 않는다
- VRRP는 unicast(피어 사설 IP), `virtual_router_id 52`(k8s API 51, 모니터링 53). `nopreempt`라 재시작한 노드가 돌아와도 VIP를 다시 가져가지 않는다
- VIP 위치 확인: 각 노드에서 `ip -4 a | grep 172.16.20.33`
- failover 시험: active 노드에서 `sudo systemctl restart vault` → VIP가 새 leader로 이동 → 재시작한 노드 unseal 후 `vault operator raft list-peers`에서 follower 확인

`vault.yml`: APT로 Vault 설치 후 패키지 hold, TLS 인증서 발급, `/etc/vault.d/vault.hcl` 생성, 서비스 실행 후 `/v1/sys/health`로 상태 확인

| 포트 | 용도 |
|---|---|
| 8200 | API·UI (HTTPS) |
| 8201 | Raft 노드 간 통신 |

- 버전, 포트, 경로, 인증서 유효기간: `roles/vault/defaults/main.yml`
  - 변수 접두어는 `hashicorp_vault_`. `vault_` 접두어는 Ansible Vault 비밀값 전용
  - `hashicorp_vault_version`을 비우면 최신 버전 설치. 설치 후 `apt-mark hold`하므로 업그레이드는 이 값을 바꿔서 진행
- 노드 IP는 `inventory/hosts.yml`, VIP와 인증서 SAN은 `inventory/group_vars/vault/vars.yml`에서 지정합니다.
- Raft 스토리지 공식 권장에 따라 `disable_mlock = true`로 두고, 대신 role이 swap을 끈다
- 설정 파일이 바뀌면 서비스를 재시작하며, **재시작하면 sealed 상태가 되므로 다시 unseal 필요**. 인증서만 바뀐 경우는 reload(SIGHUP)라 sealed 되지 않음

### TLS

기존 `vault-vm`의 CA로 각 노드의 서버 인증서를 서명합니다. 복제본에는 CA 인증서만 배포합니다.

- CA 인증서: `/opt/vault/tls/vault-ca.crt` (플레이북이 jenkins-vm의 `~/.vault/dangubi-vault-ca.crt`로 복사)
- 서버 인증서 SAN: 사설 IP, `127.0.0.1`, `localhost`, 호스트명 + `hashicorp_vault_tls_extra_sans`(노드 Floating IP, VIP 172.16.20.33, VIP Floating IP 10.20.0.173). 어느 노드가 active여도 VIP로 검증을 통과한다
- CA 개인키는 `hashicorp_vault_ca_host`(vault-vm)에만 있다. 복제본 인증서는 플레이북이 vault-vm에 위임해 서명한다
- 클라이언트는 `VAULT_CACERT`(또는 각 도구의 CA 옵션)에 CA 인증서를 지정해 검증
- 각 노드 셸에는 `/etc/profile.d/vault.sh`로 `VAULT_ADDR`(127.0.0.1), `VAULT_CACERT`가 설정되어 있음
  - `VAULT_CACERT`는 누구나 읽을 수 있는 시스템 신뢰 사본(`/usr/local/share/ca-certificates/dangubi-vault-ca.crt`)을 가리킨다. `/opt/vault/tls`는 vault 그룹 전용(0750)이라 일반 계정이 읽지 못한다
  - 배포 전에 열어 둔 셸은 예전 값을 쓰므로 다시 접속하거나 `source /etc/profile.d/vault.sh`

### 초기화와 unseal (수동)

unseal key와 root token이 Ansible 로그·파일에 남지 않도록 자동화하지 않습니다. 최초 1회 vault-vm에서 직접 실행합니다.

```bash
ssh ubuntu@10.20.0.170
vault status                      # Initialized false, Sealed true

# unseal key 4개 중 2개로 unseal (Shamir). 출력은 화면에서만 확인하고 파일로 저장하지 않는다
vault operator init -key-shares=4 -key-threshold=2

vault operator unseal             # 서로 다른 키로 2번 반복
vault status                      # Sealed false
```

- unseal key는 팀원에게 나눠 보관하고, Git·Slack·Ansible Vault 파일에 함께 두지 않는다
- root token은 초기 설정(인증 방식·정책 생성) 후 `vault token revoke`로 폐기하고, 필요할 때 `vault operator generate-root`로 다시 발급
- 초기화는 클러스터 전체에 한 번뿐이다. vault-2·vault-3는 같은 키로 unseal만 한다
- VM 재부팅이나 서비스 재시작 뒤에는 **그 노드에서** `vault operator unseal`을 다시 실행해야 함 (잊으면 `VaultSealedOrDown` 알림). unseal 상태는 노드마다 메모리에만 있다
- sealed 노드도 메트릭 엔드포인트는 응답해 `up`은 1이다. `vault_core_active` 같은 core 지표는 unseal된 노드만 낸다

### 메트릭

- 메트릭 전용 listener `127.0.0.1:8210`에서 `/v1/sys/metrics`를 토큰 없이 허용 (외부 8200 listener는 그대로 토큰 필요)
- 노드마다 같은 VM의 Alloy가 수집. 인증서 검증을 위해 role이 Vault CA를 시스템 신뢰 목록에 등록
- listener를 바꾸면 Vault가 재시작되므로 **배포 후 unseal 필요**

### audit 로그 (수동 1회)

누가 언제 어떤 경로에 접근했는지 남깁니다. 비밀값은 HMAC으로 가려져 기록됩니다.

```bash
ssh ubuntu@10.20.0.170
vault login                       # sys/audit 권한이 있는 토큰 (root 또는 관리자)
vault audit enable file file_path=/var/log/vault/audit.log mode=0640
vault audit list
```

- 폴더 `/var/log/vault`는 role이 `vault:adm 2750`으로 만듦. Alloy(adm 그룹)가 읽어 Loki로 전송 (`{service="vault", component="audit"}`)
- logrotate로 매일 로테이션, 7일 보관 (`/etc/logrotate.d/vault-audit`). 로테이션 후 SIGHUP으로 파일을 다시 열며 sealed 되지 않음
- **audit 파일에 쓰지 못하면 Vault가 요청을 거부**하므로 디스크 여유를 확인

### 백업 (Raft 스냅샷)

vault-vm에서만 실행합니다(vault-2·3은 `hashicorp_vault_backup_enabled: false`). vault-vm이 standby여도 스냅샷 요청은 active로 전달되므로 클러스터 전체 데이터가 백업됩니다.

매일 03:00(KST) `vault-backup.timer`가 스냅샷을 만들어 로컬 `/var/backups/vault`(최근 7개)와 Swift `vault-backup` 컨테이너에 보관합니다. 스냅샷은 암호화된 상태라 **복원하려면 unseal key가 필요**합니다.

백업 토큰과 Swift 자격증명은 관리자 권한이 필요해 최초 1회 수동으로 만들고, role은 두 파일이 있는지만 확인합니다.

| 파일 (root 0600) | 내용 |
|---|---|
| `/etc/vault-backup/token` | policy `raft-snapshot`(`sys/storage/raft/snapshot` read)만 가진 orphan period 토큰 (`-period=72h`). 스크립트가 매일 갱신 |
| `/etc/vault-backup/swift.env` | `OS_AUTH_TYPE=v3applicationcredential`, `OS_AUTH_URL`, `OS_APPLICATION_CREDENTIAL_ID/SECRET`. access rules로 `vault-backup`의 PUT/GET/HEAD만 허용 |

```bash
ansible-playbook playbooks/vault.yml --tags vault_backup --check --diff
ansible-playbook playbooks/vault.yml --tags vault_backup

# vault-vm에서 즉시 1회 실행해 확인
sudo systemctl start vault-backup.service
sudo journalctl -u vault-backup.service -n 20 --no-pager
systemctl list-timers vault-backup.timer
```

- 시각, 보관 개수, 컨테이너: `roles/vault/defaults/main.yml`의 `hashicorp_vault_backup_*`
- 성공 시각은 `/var/lib/node_exporter/textfile/vault_backup.prom`에 기록 (`vault_backup_last_success_timestamp_seconds`). Alloy textfile 수집기가 보내고, 26시간 넘게 갱신이 없으면 `VaultBackupStale` 알림
- Swift 자동 삭제는 쓰지 않음 (object-expirer 없음). 오래된 객체는 관리자가 정리
- 백업이 3일(72h) 넘게 연속 실패하면 토큰이 만료되므로 토큰을 다시 만든다

### 복원 (새 VM)

**3대 중 1대만 잃었을 때는 복원하지 않습니다.** 남은 2대가 과반이라 서비스와 데이터가 유지됩니다. leader에서 `vault operator raft remove-peer <노드>`로 빼고, 같은 이름으로 VM을 다시 만들어 `--limit <노드>`로 배포한 뒤 unseal하면 다시 합류합니다. 잃은 노드가 vault-vm이면 CA 개인키도 함께 사라지므로 `hashicorp_vault_ca_host`를 바꾸고 새 CA로 전체 인증서와 ESO `caBundle`을 다시 만듭니다.

아래는 과반(2대 이상)을 잃어 클러스터가 멈췄을 때 Swift의 스냅샷으로 되살리는 절차입니다. 한 노드(vault-vm)로 복원한 뒤 vault-2·3를 다시 합류시킵니다. 복원하면 데이터와 함께 **운영 unseal key 설정(4/2)도 돌아오므로**, 복원 전에는 임시 키, 복원 후에는 운영 키를 씁니다.

```bash
# 1. 새 VM에 Vault 설치 (TLS, audit 폴더 포함). 초기화하지 않은 상태로 뜬다
ansible-playbook playbooks/vault.yml

# 2. 스냅샷 받기 (Horizon 또는 swift download) 후 vault-vm의 /tmp/restore.snap에 둔다

# 3. 임시 초기화 → 임시 키로 unseal → 임시 root token으로 로그인 (복원하면 사라지는 일회용)
vault operator init -key-shares=1 -key-threshold=1
vault operator unseal
vault login

# 4. 복원. 다른 클러스터의 스냅샷이라 -force. 운영 키 설정으로 바뀌며 sealed 상태가 된다
vault operator raft snapshot restore -force /tmp/restore.snap

# 5. 스냅샷의 Raft 멤버 목록을 이 노드로 교체 (안 하면 리더 선출이 안 돼 standby에 머문다)
#    id는 vault.hcl의 node_id(inventory_hostname), address는 cluster_addr의 호스트:포트
echo '[{"id":"vault-vm","address":"172.16.20.30:8201","non_voter":false}]' \
  | sudo -u vault tee /opt/vault/data/raft/peers.json >/dev/null
sudo systemctl restart vault       # 시작할 때 peers.json을 읽고 지운다

# 6. 운영 unseal key 2개로 unseal
vault operator unseal
vault operator unseal
vault status                       # Sealed false, HA Mode active
sudo shred -u /tmp/restore.snap
```

- **audit 경로가 없으면 active가 되지 않는다.** 복원된 audit 설정이 `/var/log/vault/audit.log`에 쓰지 못하면 `stopping raft active node`를 반복한다. role이 폴더를 만들므로 1번을 거치면 문제없다
- **새 VM은 TLS CA를 새로 만든다.** ESO의 ClusterSecretStore `caBundle`(DangUBI_GitOps)과 jenkins-vm의 CA 사본을 새 CA로 바꿔야 클라이언트가 접속된다. 사설 IP가 바뀌면 `server` 주소와 인증서 SAN도 함께 바꾼다
- 백업 토큰과 Swift 자격증명(`/etc/vault-backup/*`)은 새 VM에 다시 넣는다. 백업 토큰은 스냅샷에 들어 있으므로, 토큰 값이 있으면 그대로 쓸 수 있다
- 2026-12-03 로컬 Docker에서 Swift 스냅샷으로 복원 테스트 완료 (운영 unseal key로 unseal, 데이터 확인)

---
<br>

## Kubernetes setup

OpenStack VM 위에 kubeadm + containerd로 단일 Kubernetes 클러스터를 구성합니다.
role은 OS·containerd 준비, 첫 Control Plane의 init, 나머지 Control Plane과 Worker의
순차 join, OpenStack CCM·Calico 설치와 네트워크 검증을 수행합니다.
VM 생성과 SSH/sudo 접속은 확인했으며, 실제 클러스터 구축은 검증 전입니다.
빈 설정값으로는 설치를 시작하지 않습니다.

- Control Plane VM 3대: ctl1·ctl2·ctl3에 각각 배치, stacked etcd 구성
- Worker VM 4대: ctl1·ctl2·ctl3·cmp1에 각각 배치
- ctl1·ctl2·ctl3·cmp1은 물리 호스트이며, Ansible 접속 대상은 그 위의 VM
- 실행 노드: 기존 jenkins-vm. Jenkins는 해당 VM의 Docker Compose 환경을 유지
- Roles: `roles/kubernetes/` 아래 기능별 role
- Playbook: `playbooks/kubernetes/site.yml`
- Inventory: 기존 `inventory/hosts.yml`의 `kubernetes` 그룹
- 공통 설정: `inventory/group_vars/kubernetes/vars.yml`
- 대상 OS: Ubuntu 24.04, systemd, IPv4. 다른 OS와 IPv6는 현재 지원 범위에 포함하지 않음

### Role 구조와 실행 순서

`site.yml`에는 대상 호스트·실행 순서·role 호출만 두고, 검증과 설치 구현은 각 role에 둡니다.
기존 Docker·Jenkins·모니터링 role과 구분하기 위해 Kubernetes 전용 role은 모두
`roles/kubernetes/` 아래에 보관하며 `kubernetes/common`처럼 경로로 호출합니다.

```text
roles/kubernetes/
├── inventory/      # 실행 노드에서 VM 7대의 구성과 그룹 중복 검사
├── preflight/      # 전체 배치·IP와 각 VM의 OS·버전·NIC·기존 설치 상태 검사
├── common/         # swap 비활성화, 커널 모듈·sysctl·설정 디렉터리 준비
├── packages/       # APT 저장소 등록, 지정 버전 패키지 설치·hold
├── containerd/     # CRI·systemd cgroup 설정과 서비스 시작
├── api_lb/         # 선택적으로 CP의 HAProxy·Keepalived 구성
├── control_plane/  # 첫 CP의 kubeadm init과 API 응답 확인
├── join/           # 추가 CP와 Worker 가입, 임시 자격증명 정리
├── ccm/            # OpenStack 노드 연동, hostNetwork로 CNI보다 먼저 시작
├── calico/         # Tigera Operator와 VXLAN Installation 구성
├── verify/         # 7대 Ready·cloud identity·Worker Pod 통신과 DNS 검사
├── argocd/         # 구축 완료 후 별도 플레이북으로 Argo CD 설치
└── tests/          # VM에 접속하지 않는 로컬 검증
```

실행 순서는 inventory 검증 → 전체 노드의 preflight/common/packages/containerd →
CP의 API LB → 첫 CP 초기화 → 추가 CP 순차 가입 → Worker 순차 가입 → CCM → Calico → 결과 확인입니다.
첫 CP는 inventory의 `kubernetes_control_plane` 그룹에서 첫 번째로 등록한 VM입니다.
추가 CP play는 `[1:]`로 첫 CP를 제외하며, `serial: 1`로 etcd 멤버를 한 대씩 추가합니다.
템플릿과 handler는 사용하는 role 안에 두고, 공통 입력값과 기본 설정은
`inventory/group_vars/kubernetes/vars.yml` 한 곳에서 관리합니다.

### Inventory와 실행 전 확인

Control Plane 3대와 Worker 4대의 실제 IP·물리 호스트 배치를 등록했습니다.
사설망 NIC는 7대 모두 `ens3`, NIC MTU는 `1450`으로 확인했습니다.
`ansible_host`에는 jenkins-vm에서 SSH로 접근할 주소를 지정합니다.
SSH 접속 IP와 Kubernetes 내부 통신 IP는 다를 수 있습니다.
각 VM에 `kubernetes_node_ip`, `kubernetes_physical_host`, `kubernetes_interface`,
`kubernetes_nic_mtu`도 지정합니다. 사설 IP 중복·물리 호스트 분산·실제 NIC IP/MTU를 검사합니다.

기존 `all.vars`의 Ubuntu 계정과 Python 경로를 상속하므로 실제 VM 이미지와 일치하는지 확인합니다.
`ansible_connection: local`은 기존 jenkins-vm에만 적용되며, Kubernetes VM에는 SSH로 접속합니다.
jenkins-vm의 SSH 키와 대상 VM의 sudo 권한, host key 등록이 필요합니다.

아래 명령은 jenkins-vm의 `ansible` 디렉터리에서 실행합니다.
`ansible.cfg`가 기존 inventory를 지정하므로 별도의 `-i` 옵션은 필요 없습니다.

```bash
ansible-inventory --graph
ansible-playbook playbooks/kubernetes/site.yml --syntax-check --ask-vault-pass

# VM을 inventory에 등록하고 SSH 접속을 준비한 후 실행
ansible kubernetes -m ping --ask-vault-pass
```

`ping` 모듈은 ICMP ping이 아니라 SSH 접속과 대상 Python 실행을 확인합니다.
SSH/Python 실행과 sudo 권한은 7대에서 확인했으며, 클러스터 설치·통신 검증은 별도로 수행합니다.

### 비공개 변수와 Vault

일반 설정은 `inventory/group_vars/kubernetes/vars.yml`에 두고, 다음 네 값만
같은 디렉터리의 `vault.yml`에 `vault_` 접두어로 저장합니다.

- `vault_ansible_ssh_private_key_file`: Jenkins VM에서 사용하는 SSH 개인키 경로
- `vault_kubernetes_node_cidr`: 실제 VM 사설망 CIDR
- `vault_kubernetes_pod_cidr`: Calico IPPool과 kubeadm에서 사용할 Pod CIDR
- `vault_kubernetes_service_cidr`: 선택한 `/16` Service CIDR

`vault.yml.example`은 값이 비어 있는 변수 이름 안내이며, 자동 로딩 대상이 아닙니다.
새 환경에 암호화된 `vault.yml`이 없다면 최초 1회 생성합니다. 기존 파일이 있으면 다시 만들지 않습니다.
기존 `group_vars/kubernetes.yml`과 새 디렉터리를 동시에 유지하지 않습니다.
기존 파일은 삭제하고 디렉터리 구조로 옮겼으므로 브랜치 업데이트 시 삭제도 함께 반영합니다.

```bash
# 비밀번호는 로컬 프롬프트에서 직접 입력하고, 편집기에 네 변수를 작성합니다.
ansible-vault create inventory/group_vars/kubernetes/vault.yml

# 이후 수정도 복호화된 평문 파일을 따로 만들지 않고 수행합니다.
ansible-vault edit inventory/group_vars/kubernetes/vault.yml
```

파일 첫 줄이 `$ANSIBLE_VAULT;`로 시작하는지 확인한 뒤 암호화된 파일만 커밋합니다.
Vault 비밀번호와 SSH 개인키 자체는 저장소에 넣지 않습니다.
Vault 파일을 참조하는 Kubernetes 명령에는 `--ask-vault-pass`를 사용합니다.
실제 변수 내용이 출력되는 `ansible-inventory --host/--list`, debug, diff 결과를 공개하지 않습니다.
이 범위는 지정한 네 변수만 보호합니다. inventory의 노드 IP·물리 배치와 과거 Git 기록은 그대로입니다.

### 구축 전 확정할 항목

- VM의 OS·사양·사설 IP·네트워크 인터페이스, Kubernetes/containerd 버전
- CNI, Pod CIDR, Service CIDR, VM NIC MTU와 CNI의 MTU
- HAProxy·Keepalived 설치 위치, API VIP/FIP, 인증서, 보안그룹과 VIP 전환
- OpenStack CCM의 노드 연동 사용, Service·Route 컨트롤러 비활성화 설정
- CCM용 Application Credential과 CP에서 Keystone·Nova·Neutron API 접근

Cinder·local PV용 디스크·마운트·CSI 설정은 후속 스토리지 구성 단계에서 준비합니다.

`inventory/group_vars/kubernetes/vars.yml`의 빈 값을 채운 뒤 실행합니다.
Kubernetes는 `kubernetes_version`과 APT의 정확한 `kubernetes_package_version`을 함께 지정하고,
containerd도 `kubernetes_containerd_package_version`에 저장소의 정확한 `containerd.io` 버전을 지정합니다.
role은 Docker Engine을 설치하지 않습니다. containerd 1.x/2.x에 맞춰 설정 스키마를 구분하며,
Kubernetes 패키지는 kubeadm v1beta4 설정을 지원하는 1.31 이상을 전제로 합니다.
이 하한은 해당 버전의 운영 지원 또는 최신 버전과의 호환성을 보장한다는 뜻은 아닙니다.
현재 addon 사전 검증은 Kubernetes 1.36·Calico v3.33.0·CCM v1.36.0 조합으로 제한합니다.
버전 변경은 CRD·설정·공식 호환 범위를 다시 검토한 뒤 별도 업그레이드 절차로 진행합니다.

현재 선택한 초기 구축 조합은 Kubernetes `1.36.5`(APT `1.36.5-1.1`),
containerd `2.3.6` LTS(APT `2.3.6-1~ubuntu.24.04~noble`), Calico `v3.33.0`, OpenStack CCM `v1.36.0`입니다.
Calico 3.33의 테스트 범위에 Kubernetes 1.36이 포함되고, containerd 2.3은 Kubernetes 1.36의
권장 호환 범위에 포함됩니다. 이는 공식 문서상의 호환 범위이며 실제 VM 설치·통신 검증은 아직 수행하지 않았습니다.
Kubernetes 패키지는 amd64/arm64 등, 위 containerd 패키지는 Ubuntu 24.04 amd64 저장소에서 존재를 확인했습니다.

Calico role은 일반 Linux `Iptables` 데이터플레인, kube-proxy 유지,
IPv4 VXLAN Always, BGP 비활성화, workload/tunnel MTU `1400`으로 설치합니다.
노드 간 UDP 4789를 허용하고, Pod CIDR을 kubeadm과 Calico IPPool에서 일치시킵니다.
`inventory/group_vars/kubernetes/vars.yml`의 `kubernetes_calico_*`를 Installation에 반영합니다.
Kubernetes 1.36용 공식 `v3_projectcalico_org.yaml`을 server-side apply한 뒤 Tigera Operator를 설치합니다.
Operator의 hostNetwork와 taint toleration으로 초기 NotReady 상태에서도 시작할 수 있습니다.
Operator가 Installation API를 등록하면 `linuxDataplane: Iptables`, `bgp: Disabled`,
`ipPools[].encapsulation: VXLAN`, `mtu: 1400`과 NodeInternalIP 자동 감지를 명시합니다.
API server·Goldmane·Whisker 등 선택 구성은 설치하지 않습니다.
MTU 1400은 경로 MTU 1450·IPv4 VXLAN·추가 암호화 없음이라는 전제이며 실제 Pod 통신으로 확인합니다.
Pod·Service CIDR 값은 Vault에 저장하며, Service CIDR 크기는 `/16`으로 선택했습니다.
연결할 다른 네트워크와 CIDR 충돌이 없음을 사용자 확인했습니다.

근거: [Calico 요구사항](https://docs.tigera.io/calico/3.33/getting-started/kubernetes/requirements),
[containerd 호환표와 LTS](https://containerd.io/releases/),
[Kubernetes 릴리스](https://kubernetes.io/releases/),
[Calico MTU](https://docs.tigera.io/calico/latest/networking/configuring/mtu).

API LB 배치는 다음 중 하나로 선택합니다.

현재 선택은 CP 공동 설치이며, `kubernetes_manage_api_lb: true`로 설정했습니다.
API VIP의 VRRP router ID는 `51`이며 CP 3대가 같은 값을 사용합니다.
별도 LB VM은 만들지 않으며 VIP 예약·허용 주소·보안그룹·FIP 연결은 OpenStack에서 준비합니다.

- 별도 LB: `kubernetes_manage_api_lb: false`를 유지하고, LB 준비와 endpoint 도달성을 확인한 후
  `kubernetes_api_endpoint_ready: true`로 설정
- CP에 함께 설치: `kubernetes_manage_api_lb: true`로 설정하고 VIP·prefix·VRRP router ID를 지정.
  HAProxy는 기본 16443 포트에서 각 CP의 6443으로 전달하고, Keepalived는 CP 간 unicast로 VIP를 전환

공동 설치는 CP가 같은 사설 서브넷에 있다는 전제입니다. VIP 예약, Neutron 포트의 허용 주소,
FIP 연결, TCP 포트와 VRRP(IP protocol 112) 허용은 별도 OpenStack 작업입니다.
role은 보안그룹을 바꾸거나 방화벽을 해제하지 않습니다.

CIDR은 `192.0.2.0/24`처럼 IP 주소 범위를 나타냅니다. 노드·Pod·Service 주소 대역은
서로 겹치지 않게 정하고, 연결할 사내망·VPN 대역과의 충돌도 확인합니다.
NIC MTU는 네트워크 인터페이스가 전달할 수 있는 IP 패킷의 최대 바이트 크기입니다.
CNI 캡슐화에는 추가 공간이 필요할 수 있으므로 기존 Docker MTU를 그대로 적용하지 않습니다.
role은 VM NIC MTU를 변경하지 않고 입력값과 실제 값이 같은지 검사합니다.
CNI MTU 설정을 설치에 반영하며, 사내망·VPN 대역 충돌은 실행 전에 확인합니다.

### 설치와 재실행

CCM 자격 증명은 기존 Vault 네 변수와 분리하여 Jenkins의 현재 셸 환경변수로 전달합니다.
아래는 Bash 기준이며, ID·Secret을 명령어에 직접 쓰지 않습니다. Secret 입력은 화면에 표시되지 않습니다.

```bash
read -r -p 'Application Credential ID: ' OS_APPLICATION_CREDENTIAL_ID
read -r -s -p 'Application Credential Secret: ' OS_APPLICATION_CREDENTIAL_SECRET
printf '\n'
export OS_APPLICATION_CREDENTIAL_ID OS_APPLICATION_CREDENTIAL_SECRET

# VM 등록·변수 입력·SSH/sudo·OpenStack 네트워크 준비 후 전체 클러스터 실행
ansible-playbook playbooks/kubernetes/site.yml --ask-vault-pass

# 실행이 끝나면 셸에서도 지웁니다. 재실행 시 다시 입력합니다.
unset OS_APPLICATION_CREDENTIAL_ID OS_APPLICATION_CREDENTIAL_SECRET

# VM에 접속하지 않는 로컬 검증. Python 3.11 이상과 Ansible 필요
python3 roles/kubernetes/tests/verify.py
```

로컬 RPC 소켓 실행이 제한된 환경에서는 Ansible Python 환경에서
`python3 roles/kubernetes/tests/verify_addons.py --offline`으로 API 모의 응답·실제 템플릿·사전 조건을 검사할 수 있습니다.
이 검사는 실제 Ansible task 실행과 실패 시 Namespace 정리 통합 검증을 대신하지 않습니다.

`preflight`는 VM 설정을 바꾸기 전에 자격 증명 유무·프로젝트·리전·VM 이름의 유일성,
Nova VM/Flavor 조회와 Neutron 포트 조회 및 inventory의 사설 IP 일치를 CP 각각에서 검사합니다.
기존 TCP 연결 확인·VM 목록 조회만으로는 Neutron 권한까지 검증한 것이 아닙니다.
API 정책에 따라 `reader`의 조회가 거절되면 정책·프로젝트 권한을 먼저 점검하고 admin 권한을 무조건 부여하지 않습니다.
실제 ID·Secret과 인증 응답은 `no_log`로 숨기고 stdin으로 전달합니다.
해당 SSH 작업은 pipelining을 사용하며, 별도 `cloud.conf` 임시 파일을 만들지 않습니다.
CCM 설정은 `kube-system`의 `dangubi-openstack-cloud-config` Secret에 저장되며,
Secret 변경 시 Pod template의 해시가 바뀌어 CCM을 다시 시작합니다.
Kubernetes Secret의 base64는 암호화가 아니므로 해당 Secret에 대한 RBAC 접근을 제한해야 합니다.
Jenkins 자동 작업에서는 Credentials Binding으로 같은 두 환경변수를 주입할 수 있습니다.

실행 중 swap을 비활성화하고 fstab의 swap 항목을 주석 처리하며, 커널 모듈·sysctl·APT 저장소를 구성합니다.
선택한 containerd/Kubernetes 패키지는 설치 후 hold합니다. 최초 init/join 성공 노드에 관리 마커를 남겨
재실행 시 init/join을 생략합니다. 이미 가입한 노드의 패키지 버전 변경과 endpoint 변경은 중단합니다.
이 플레이북은 초기 구축용이며 `--limit`, `--check`, 노드 증설·업그레이드는 지원하지 않습니다.

기존 또는 init/join 도중 실패한 노드는 자동 reset하지 않습니다. 오류 원인을 점검한 뒤 수동 복구해야 합니다.
디스크 포맷·마운트, local PV 생성, kubeconfig의 Jenkins 배포는 수행하지 않습니다.
관리용 kubeconfig는 첫 CP의 `/etc/kubernetes/admin.conf`에 있으며 cluster-admin 권한이므로
별도 권한 관리 없이 Jenkins 작업이나 일반 사용자에게 배포하지 않습니다.
join token은 단기 발급 후 회수하고, 임시 join 설정은 성공·실패 시 삭제합니다.

### 교체한 Worker 한 대 재가입

새 VM의 SSH 주소·사설 IP·물리 호스트·NIC가 inventory와 일치하는지 확인합니다.
이름을 재사용할 때 기존 VM이 종료됐고 워크로드 정리가 끝났다면, Control Plane에서
`kubectl --kubeconfig /etc/kubernetes/admin.conf delete node <기존-worker-이름>`으로 남아 있는 기존 Node를 제거합니다.
로컬 PV를 사용 중이면 재가입 전에 새 VM의 데이터 디스크와 마운트를 확인합니다.

Jenkins VM의 `ansible` 디렉터리에서 대상 Worker 한 대를 지정합니다.

```bash
ansible-playbook -i inventory/hosts.yml playbooks/kubernetes/rejoin-worker.yml \
  --limit k8s-worker-4 --ask-vault-pass
```

첫 Control Plane의 API를 확인한 뒤 Worker를 준비하고 기존 클러스터에 가입시켜 `Ready`까지 기다립니다.
OpenStack CCM을 사용하는 경우 재가입한 Node의 `spec.providerID`가 새 VM의 UUID와 일치하는지도 확인합니다.

### 초기 구축 검증

최종 검증은 API 응답, 7개 노드 Ready, inventory와 같은 InternalIP, 실제 OpenStack VM UUID와 같은
providerID, CCM 미초기화 taint 해제, Calico·kube-proxy·CoreDNS rollout입니다.
이어서 임시 Namespace와 Worker별 HTTP Pod 1개 및 ClusterIP Service를 생성합니다.
모든 Worker에서 Kubernetes/테스트 Service DNS 조회, Service HTTP 접근과 4개 Worker의 Pod IP 접근을 검사합니다.
테스트 Namespace는 성공·실패 모두 정리하며, 이미지 다운로드·초기 조정 대기는 기본 600초입니다.
CP의 GitHub 원본 매니페스트 다운로드와 노드의 registry.k8s.io·quay.io·Docker Hub 이미지 다운로드가 가능해야 합니다.
프로세스 강제 종료나 API 불통으로 정리에 실패하면 `dangubi-network-check-`로 시작하는 Namespace를 확인합니다.
Calico/CCM 설치 도중에는 NotReady·미초기화 taint가 나타날 수 있지만, 이를 남긴 채 구축 성공으로 보고하지 않습니다.

### 클러스터 초기 구성과 서비스 배포

Ansible은 VM의 OS·containerd·kubeadm/kubelet과 클러스터 init/join, Calico·CCM과 네트워크 검증을 구성합니다.
클러스터 위의 애플리케이션 매니페스트는 별도 레포에서 관리합니다.

이 플레이북의 최종 검증이 끝난 뒤 `playbooks/kubernetes/argocd.yml`로 Argo CD를 최초 설치하고,
별도 레포의 Application을 등록해 서비스들을 동기화합니다. Application 등록은 현재 role에 포함되지 않습니다.
Cinder CSI·MetalLB 등의 후속 플랫폼 구성도 의존 순서에 맞춰 Argo CD로 관리할 수 있습니다.
Calico·CCM은 현재 Ansible이 관리하므로 같은 리소스를 Argo CD에서 동시에 관리하지 않습니다.

Argo CD는 일반 YAML뿐 아니라 Helm chart와 Kustomize 구성을 사용할 수 있습니다.
대안으로 직접 `kubectl apply`, Helm CLI, Jenkins 파이프라인을 통한 배포도 가능합니다.
같은 리소스를 Argo CD와 별도 배포 작업이 동시에 관리하지 않도록 담당을 구분합니다.
서비스 최초 배포와 별도로 DB 복제 그룹 초기화·백업·복구 설정도 필요합니다.

### Argo CD 설치

`roles/kubernetes/argocd`가 버전을 고정한 공식 `install.yaml`(비 HA)을 `argocd` Namespace에 server-side apply하고,
Workload 7개의 rollout을 확인합니다. 버전은 `inventory/group_vars/kubernetes/vars.yml`의 `kubernetes_argocd_version`에 있습니다.
공식 매니페스트의 ClusterRoleBinding이 `argocd` Namespace를 고정 참조하므로 Namespace 이름은 바꾸지 않습니다.

```bash
ansible-playbook playbooks/kubernetes/argocd.yml --syntax-check --ask-vault-pass
ansible-playbook playbooks/kubernetes/argocd.yml --ask-vault-pass
```

- 실행 대상: 첫 CP(`k8s-control-1`). CCM 자격 증명 환경변수는 필요 없습니다.
- 재실행해도 매니페스트 차이가 없으면 적용을 생략합니다.
- CP의 GitHub 원본 다운로드와 노드의 `quay.io`·`ghcr.io`·`public.ecr.aws` 이미지 다운로드가 가능해야 합니다.
- Service는 ClusterIP입니다. MetalLB·Ingress 구성 전까지는 포트 포워딩으로 접속합니다.

```bash
# k8s-control-1에서: 초기 admin 비밀번호 확인과 포트 포워딩
sudo kubectl --kubeconfig /etc/kubernetes/admin.conf -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
sudo kubectl --kubeconfig /etc/kubernetes/admin.conf -n argocd port-forward svc/argocd-server 8443:443

# 접속할 PC에서 터널을 연 뒤 https://localhost:8443 접속 (자체 서명 인증서)
ssh -L 8443:127.0.0.1:8443 ubuntu@10.20.0.111
```

로그인 후 admin 비밀번호를 변경하고 `argocd-initial-admin-secret`을 삭제합니다.

참고: [Argo CD 시작하기](https://argo-cd.readthedocs.io/en/stable/getting_started/),
[테스트된 Kubernetes 버전](https://argo-cd.readthedocs.io/en/stable/operator-manual/tested-kubernetes-versions/).

### Argo CD 자동 refresh 설정

Argo CD가 설치된 클러스터에서 `ansible/` 디렉터리를 기준으로 실행합니다. 설정값은
`playbooks/kubernetes/argocd-refresh.yml`의 `argocd_refresh_settings`에 있습니다.
기본 설정은 `timeout.reconciliation: "60s"`, `timeout.reconciliation.jitter: "0s"`입니다.

```bash
ansible-playbook playbooks/kubernetes/argocd-refresh.yml --ask-vault-pass
```

첫 번째 컨트롤 플레인에서 기존 `argocd-cm`의 두 키를 갱신하고,
application-controller와 repo-server의 롤아웃이 끝날 때까지 기다립니다.
처음 적용하거나 파드 템플릿에 기록된 설정값이 바뀌면 두 워크로드가 파드를 교체합니다.
동일한 설정으로 다시 실행하면 파드 템플릿 변경을 건너뜁니다.

### OpenStack CCM과 Query Service

CCM(Cloud Controller Manager)은 Kubernetes와 클라우드 API를 연결하는 구성 요소입니다.
OpenStack CCM은 노드의 클라우드 정보 연동 등을 담당하며, Service 컨트롤러를 사용하면
`type: LoadBalancer` Service에 대응하는 OpenStack Octavia 로드밸런서도 관리합니다.
Cinder 볼륨의 생성·연결은 별도 구성 요소인 Cinder CSI 드라이버의 역할입니다.

현재 설계에서 LoadBalancer Service는 Query API용 `query-svc`이며, MetalLB가 VIP 할당과
L2 광고를 담당합니다. Kubernetes API 앞의 HAProxy·Keepalived는 별도 진입점입니다.
CCM은 `cloud-node`와 `cloud-node-lifecycle` 컨트롤러만 사용합니다.
Service 컨트롤러는 MetalLB와의 중복 관리를 피하기 위해, Route 컨트롤러는 Calico VXLAN을 사용하므로 비활성화합니다.
Keystone 인증 주소는 `http://10.10.0.10:5000`, 리전은 `RegionOne`입니다.
`ubi` 프로젝트의 `reader` 애플리케이션 자격 증명으로 인증과 Kubernetes VM 7대 조회를 확인했습니다.
자격 증명 ID·Secret의 실제 값은 Git에 포함하지 않으며, Ansible 실행 시 환경변수로 주입합니다.
MetalLB의 L2 광고와 FIP 연결은 실제 Neutron 환경에서 동작을 검증해야 합니다.

참고: [Kubernetes CCM](https://kubernetes.io/docs/concepts/architecture/cloud-controller/),
[OpenStack CCM](https://github.com/kubernetes/cloud-provider-openstack/blob/master/docs/openstack-cloud-controller-manager/using-openstack-cloud-controller-manager.md),
[Argo CD 구성](https://argo-cd.readthedocs.io/en/stable/operator-manual/declarative-setup/).
