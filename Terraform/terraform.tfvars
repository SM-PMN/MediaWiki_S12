ssh_user              = "ubuntu"
ssh_public_key_path   = "~/.ssh/id_ed25519.pub"
subnet_cidr_blocks    = ["192.168.10.0/24"]

# Ключи карты (proxy, backend, …) — произвольные уникальные идентификаторы for_each.
# vm_role: только proxy | backend | postgre | mgmt
virtual_machines = {
  proxy = {
    vm_name = "nginx-proxy"
    vm_role = "proxy"
    # vm_cpu, ram, disk, template — опционально
  }
  nginx-backend-1 = {
    vm_name = "nginx-backend-1"
    vm_role = "backend"
  }
  nginx-backend-2 = {
    vm_name = "nginx-backend-2"
    vm_role = "backend"
  }
  postgre-1 = {
    vm_name = "postgre-1"
    vm_role = "postgre"
  }
  postgre-2 = {
    vm_name = "postgre-2"
    vm_role = "postgre"
  }
  infra = {
    vm_name = "mgmt"
    vm_role = "mgmt"
  }
}
