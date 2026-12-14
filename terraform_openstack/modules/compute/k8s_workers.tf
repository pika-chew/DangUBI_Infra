resource "openstack_compute_instance_v2" "existing_k8s_workers" {
  for_each = var.existing_k8s_workers

  name = each.key

  network {
    port = var.instance_ports[each.value.port_name].id
  }

  lifecycle {
    # 수동 교체된 워커는 현재 VM의 이미지, Flavor, 디스크 구성을 보존합니다.
    ignore_changes  = all
    prevent_destroy = true

    postcondition {
      condition     = self.id == each.value.id && try(self.network[0].mac == var.instance_ports[each.value.port_name].mac_address, false)
      error_message = "${each.key}의 state가 기존 Neutron 포트에 연결된 Nova VM과 다릅니다. VM UUID와 포트 MAC을 확인하세요."
    }
  }
}

# 워커 1~4의 이전 UUID만 state에서 해제합니다. 워커 5는 아래 주소로 이동합니다.
removed {
  from = openstack_compute_instance_v2.k8s_workers

  lifecycle {
    destroy = false
  }
}

moved {
  from = openstack_compute_instance_v2.k8s_workers["k8s-worker-5"]
  to   = openstack_compute_instance_v2.k8s_worker_5
}

resource "openstack_compute_instance_v2" "k8s_worker_5" {
  name                = "k8s-worker-5"
  image_id            = var.ubuntu_image_id
  flavor_id           = var.expansion_flavor_ids.worker
  key_pair            = "pika1-key"
  availability_zone   = "nova"
  hypervisor_hostname = var.cmp2_hypervisor_hostname

  network {
    port = var.instance_ports["k8s-worker5-port"].id
  }

  lifecycle {
    # 인수한 VM의 기존 포트 연결은 MAC으로 검증하고 UUID 차이로 교체하지 않습니다.
    ignore_changes = [network[0].port]

    postcondition {
      condition     = try(self.network[0].mac == var.instance_ports["k8s-worker5-port"].mac_address, false)
      error_message = "k8s-worker-5 VM의 네트워크 MAC 주소가 지정한 Neutron 포트와 다릅니다."
    }
  }
}
