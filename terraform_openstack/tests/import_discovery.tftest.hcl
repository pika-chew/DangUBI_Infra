# 실제 OpenStack API를 호출하지 않고 운영·인수 모드의 조회 범위를 검증합니다.
mock_provider "openstack" {
  mock_data "openstack_identity_project_v3" {
    defaults = { id = "mock-project" }
  }
  mock_data "openstack_images_image_v2" {
    defaults = { id = "mock-image" }
  }
  mock_data "openstack_compute_flavor_v2" {
    defaults = { id = "mock-flavor" }
  }
  mock_data "openstack_networking_port_v2" {
    defaults = { device_id = "" }
  }
}

run "operation_only_discovers_the_worker_network" {
  command = plan

  plan_options {
    # Provider의 포트 필터는 모의 plan에서 실제 연결 정보를 반환하지 않습니다.
    target = [
      data.openstack_networking_network_v2.existing,
      data.openstack_networking_subnet_v2.existing,
      data.openstack_networking_router_v2.existing,
      data.openstack_networking_port_v2.router_interfaces,
      data.openstack_networking_port_v2.vip_ports,
      data.openstack_networking_floatingip_v2.existing,
      data.openstack_networking_secgroup_v2.existing,
    ]
  }

  assert {
    condition = (
      toset(keys(data.openstack_networking_network_v2.existing)) == toset(["k8s-net"]) &&
      length(data.openstack_networking_subnet_v2.existing) == 0 &&
      length(data.openstack_networking_router_v2.existing) == 0 &&
      length(data.openstack_networking_port_v2.router_interfaces) == 0 &&
      length(data.openstack_networking_port_v2.vip_ports) == 0 &&
      length(data.openstack_networking_floatingip_v2.existing) == 0 &&
      length(data.openstack_networking_secgroup_v2.existing) == 0
    )
    error_message = "기본 운영 모드에서 워커의 기존 네트워크만 조회해야 합니다."
  }

}

run "import_discovery_only_reads_existing_network_resources" {
  command = plan

  variables {
    import_existing = true
  }

  plan_options {
    # 조회 범위를 검증하고 실제 인수 대상 리소스는 plan 대상에서 제외합니다.
    target = [
      data.openstack_networking_floatingip_v2.existing,
      data.openstack_networking_port_v2.vip_ports,
      data.openstack_networking_secgroup_v2.existing,
    ]
  }

  assert {
    condition = toset(keys(data.openstack_networking_floatingip_v2.existing)) == toset([
      "10.20.0.110", "10.20.0.111", "10.20.0.112", "10.20.0.113",
      "10.20.0.121", "10.20.0.122", "10.20.0.123", "10.20.0.124",
      "10.20.0.130", "10.20.0.140", "10.20.0.150", "10.20.0.160", "10.20.0.170",
    ])
    error_message = "Floating IP 인수 조회에는 기존 주소 13개만 포함되어야 합니다."
  }

  assert {
    condition = toset(keys(data.openstack_networking_port_v2.vip_ports)) == toset([
      "k8s-api-vip", "query-vip", "argo-vip", "postgresql-ro-vip",
    ])
    error_message = "VIP 포트 인수 조회에 기존 PostgreSQL VIP 예약 포트가 포함되어야 합니다."
  }

  assert {
    condition = toset(keys(data.openstack_networking_secgroup_v2.existing)) == toset([
      "sg-argocd", "sg-jenkins", "sg-k8s", "sg-obs", "sg-ssh", "sg-vault",
    ])
    error_message = "보안 그룹 인수 조회에는 기존 그룹 6개만 포함되어야 합니다."
  }
}
