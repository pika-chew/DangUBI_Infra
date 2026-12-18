# Adopt the existing Horizon allocations into the production state.
import {
  to = module.network.openstack_networking_port_v2.vip_ports["observability-vip"]
  id = "b3d351f0-9fa1-41ff-9914-675264e54a94"
}

import {
  to = module.network.openstack_networking_floatingip_v2.floating_ips["10.20.0.142"]
  id = "db20017c-14d5-4ab7-9401-24874e6b28aa"
}

import {
  to = module.network.openstack_networking_secgroup_rule_v2.rules["sg-obs/ingress-vrrp-peers"]
  id = "8bbcac7a-8ab2-4ac7-b7bc-87678ed2c404"
}

import {
  to = module.network.openstack_networking_secgroup_rule_v2.rules["sg-k8s/ingress-5432-observability-2"]
  id = "f8842bd7-e636-4670-b126-fce7413ed117"
}
