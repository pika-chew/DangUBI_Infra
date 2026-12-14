# 실행은 이 폴더에서 합니다. 같은 폴더의 모든 .tf 파일을 함께 읽습니다.
terraform {
  required_version = ">= 1.10.0, < 2.0.0"

  required_providers {
    openstack = {
      source  = "terraform-provider-openstack/openstack"
      version = "~> 3.4.0"
    }
  }
}

# 인증과 리전은 OpenRC의 OS_* 환경 변수 또는 OS_CLOUD 설정에서 읽습니다.
provider "openstack" {}

module "compute" {
  source = "./modules/compute"

  instance_ports = module.network.instance_ports

  # 기존 VM은 루트 디스크를 줄이는 resize를 피하기 위해 현재 Flavor를 사용합니다.
  ubuntu_image_id         = data.openstack_images_image_v2.ubuntu.id
  observability_flavor_id = data.openstack_compute_flavor_v2.flavors["observability"].id
  vault_flavor_id         = data.openstack_compute_flavor_v2.flavors["vault"].id
  jenkins_flavor_id       = data.openstack_compute_flavor_v2.flavors["jenkins"].id
  k8s_control_flavor_id   = data.openstack_compute_flavor_v2.flavors["k8s_control"].id
  existing_k8s_workers = {
    for name, port in local.existing_worker_ports : port.vm_name => {
      id        = data.openstack_compute_instance_v2.existing[name].id
      port_name = name
    }
  }

  expansion_flavor_ids     = { for role, flavor in openstack_compute_flavor_v2.expansion : role => flavor.id }
  cmp2_hypervisor_hostname = var.cmp2_hypervisor_hostname
}
