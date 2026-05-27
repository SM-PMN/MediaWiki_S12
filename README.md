# MediaWiki_S12

Развёртывание отказоустойчивого стенда **MediaWiki** в **Yandex Cloud** с помощью **Terraform** и **Ansible**.

## Архитектура

- **nginx-proxy** — входная точка HTTP, балансировка на backend
- **nginx-backend** (×2) — PHP-FPM и приложение MediaWiki
- **PostgreSQL** (×2) — кластер под **Patroni**, координация через **etcd**
- **HAProxy** (mgmt) — единая точка доступа приложения к лидеру БД
- **Zabbix** (mgmt) — мониторинг
- **Резервное копирование** — ФС и БД MediaWiki на узле mgmt

Подробнее: [Doc/01_01_Проектирование_инфраструктуры_v2.md]

## Структура репозитория
|   Каталог    | Назначение                                               |
|--------------|----------------------------------------------------------|
| `Terraform/` | ВМ, сеть, диски; генерация `Ansible/inventory/hosts.yml` |
| `Ansible/`   | Playbook и роли конфигурирования                         |
| `Doc/`       | Проектная документация                                   |
| `scripts/`   | Вспомогательные команды (`diplom-ansible-helpers.sh`)    |

## Требования
- [Terraform](https://www.terraform.io/) ≥ 1.5
- [Ansible](https://docs.ansible.com/)
- [Yandex Cloud CLI](https://cloud.yandex.ru/docs/cli/) (`yc`), настроенный профиль
- SSH-ключ (по умолчанию `~/.ssh/id_ed25519`)
- ОС на ВМ: **Ubuntu 22.04**

## Быстрый старт
1. Готовим окружение Yandex Cloud и применяем Terraform:
   ```bash
   cd Terraform
   source tfenv.sh          # YC_TOKEN, YC_CLOUD_ID, YC_FOLDER_ID
   terraform init
   terraform apply
   ```

3. Настраиваем стенд Ansible:
   ```bash
   cd ../Ansible
   ansible-playbook playbook.yml
   ```

   Теги: `common`, `postgre`, `nginx`, `zabbix`, `backup`.

4. (Опционально) Присутствует скрипт-хелпер в shell:
   ```bash
   source scripts/diplom-ansible-helpers.sh
   ```

После `terraform apply` inventory обновляется автоматически. При пересоздании ВМ playbook сначала очищает устаревшие SSH host keys в `known_hosts`.
