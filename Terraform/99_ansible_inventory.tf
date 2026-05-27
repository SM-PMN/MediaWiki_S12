locals {
  # В этом блоке формируются локальные значения для генерации inventory файла Ansible
 
  # Из пути к публичному SSH-ключу получаем путь к приватному ключу для подключения Ansible
  ansible_private_key_path = trimsuffix(var.ssh_public_key_path, ".pub")

  # Сопоставляем роли ВМ и имена групп в inventory
  inventory_roles = {
    proxy   = "proxy"
    backend = "backend"
    postgre = "postgre"
    mgmt    = "infra"
  }

  # Формируем группы inventory для Ansible на основе ролей виртуальных машин
  inventory_groups = {
    for vm_role, inventory_group in local.inventory_roles :
    inventory_group => {
      hosts = {
        for key, vm in var.virtual_machines :
        vm.vm_name => {
          ansible_host = yandex_compute_instance.virtual_machine[key].network_interface[0].nat_ip_address # внешний IP-адрес ВМ для подключения по SSH
          private_ip   = yandex_compute_instance.virtual_machine[key].network_interface[0].ip_address # внутренний IP-адрес ВМ для подключения между ВМ
        }
        if vm.vm_role == vm_role
      }
    }
  }
}

# Создаем inventory файл для Ansible после того, как Terraform получит IP-адреса ВМ
resource "local_file" "ansible_inventory" {
  filename = "${path.module}/../Ansible/inventory/hosts.yml" # путь к inventory файлу Ansible

  # Формируем YAML файл inventory в том формате, который использует Ansible
  content = yamlencode({
    linux = {
      vars = {
        ansible_user                 = var.ssh_user                   # пользователь для подключения ко всем ВМ
        ansible_ssh_private_key_file = local.ansible_private_key_path # путь к приватному SSH-ключу
      }
      children = local.inventory_groups # группы хостов, сформированные по ролям ВМ
    }
  })
}
