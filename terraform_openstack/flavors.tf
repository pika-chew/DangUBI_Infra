resource "openstack_compute_flavor_v2" "expansion" {
  for_each = {
    worker        = { name = "ubi-k8s-worker-v2", vcpus = 4, ram_gib = 13, disk = 50 }
    vault         = { name = "ubi-vault-v2", vcpus = 1, ram_gib = 2, disk = 10 }
    observability = { name = "ubi-observability-v2", vcpus = 2, ram_gib = 8, disk = 60 }
  }

  name  = each.value.name
  vcpus = each.value.vcpus
  ram   = each.value.ram_gib * 1024
  disk  = each.value.disk
}
