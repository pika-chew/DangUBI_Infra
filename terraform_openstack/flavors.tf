locals {
  vault_expansion_flavor = { vcpus = 1, ram_gib = 2, disk = 10 }
}

resource "openstack_compute_flavor_v2" "expansion" {
  for_each = {
    worker = { name = "ubi-k8s-worker-v2", vcpus = 4, ram_gib = 13, disk = 50 }
    vault  = merge(local.vault_expansion_flavor, { name = "ubi-vault-v2" })
    vault_ctl = merge(local.vault_expansion_flavor, {
      name = "ubi-vault-ctl-v2"
      # Nova의 AggregateInstanceExtraSpecsFilter가 agg-aa-laptops의 메타데이터와 비교합니다.
      extra_specs = { "aggregate_instance_extra_specs:placement_pool" = "os-ctl" }
    })
    observability = { name = "ubi-observability-v2", vcpus = 2, ram_gib = 8, disk = 60 }
  }

  name        = each.value.name
  vcpus       = each.value.vcpus
  ram         = each.value.ram_gib * 1024
  disk        = each.value.disk
  extra_specs = try(each.value.extra_specs, null)
}

# Keep expansion flavors private and let the ubi project use and look them up.
resource "openstack_compute_flavor_access_v2" "expansion_ubi" {
  for_each = openstack_compute_flavor_v2.expansion

  flavor_id = each.value.id
  tenant_id = data.openstack_identity_project_v3.projects["ubi"].id
}
