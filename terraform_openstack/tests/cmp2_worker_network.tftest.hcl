mock_provider "openstack" {}

run "worker5_can_advertise_postgresql_vip" {
  command = plan

  module {
    source = "./modules/network"
  }

  variables {
    project_ids = { external = "mock-admin", ubi = "mock-ubi" }
  }

  assert {
    condition = toset([
      for pair in openstack_networking_port_v2.k8s_ports["k8s-worker5-port"].allowed_address_pairs : pair.ip_address
    ]) == toset(["172.16.10.192/26", "172.16.10.203"])
    error_message = "Worker 5 포트는 워커 VIP CIDR과 PostgreSQL VIP를 모두 허용해야 합니다."
  }

  assert {
    condition = (
      one(openstack_networking_port_v2.vip_ports["postgresql-ro-vip"].fixed_ip).ip_address == "172.16.10.203" &&
      openstack_networking_floatingip_v2.floating_ips["10.20.0.125"].fixed_ip == "172.16.10.25"
    )
    error_message = "PostgreSQL VIP 예약과 Worker 5의 Floating IP 연결이 예상한 주소와 다릅니다."
  }

  assert {
    condition = (
      openstack_networking_secgroup_rule_v2.rules["sg-k8s/ingress-5432-observability"].direction == "ingress" &&
      openstack_networking_secgroup_rule_v2.rules["sg-k8s/ingress-5432-observability"].protocol == "tcp" &&
      openstack_networking_secgroup_rule_v2.rules["sg-k8s/ingress-5432-observability"].port_range_min == 5432 &&
      openstack_networking_secgroup_rule_v2.rules["sg-k8s/ingress-5432-observability"].port_range_max == 5432 &&
      openstack_networking_secgroup_rule_v2.rules["sg-k8s/ingress-5432-observability"].remote_ip_prefix == "172.16.20.20/32"
    )
    error_message = "Grafana 접속 규칙은 172.16.20.20/32에서 오는 TCP 5432를 허용해야 합니다."
  }
}
