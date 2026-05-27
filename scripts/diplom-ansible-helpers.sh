#!/usr/bin/env bash
# Универсальные хелперы Ansible: Patroni, Nginx (proxy/backend), резервное копирование MediaWiki на mgmt.
#
# Подключение руками:
#   source /path/to/diplom-ansible-helpers.sh
#
# Либо постоянное подключение через ~/.bashrc:
#   source "$HOME/Documents/sprint_12_diplom/scripts/diplom-ansible-helpers.sh"

# Здесь нужен именно bash: в обычном sh часть команд из файла не сработает.
# Если открыли файл не в bash, переменной BASH_VERSION нет — выходим с ошибкой.
if [[ -z "${BASH_VERSION:-}" ]]; then
  echo "Нужна оболочка bash." >&2
  # Сначала пробуем return (так корректно при подключении через source).
  # Если return недоступен, выполнится exit — так бывает при запуске не через bash.
  return 1 2>/dev/null || exit 1
fi

# Этот файл нельзя просто запускать как программу (./скрипт или bash скрипт).
# Его нужно подключать командой source — тогда команды вроде pg-start остаются в терминале.
# Если запустить как программу, скрипт сам завершится, а функции будут недоступны — поэтому показываем подсказку и выходим.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  echo "Использование: source $0" >&2
  exit 1
fi

# Папка, где лежит этот файл (scripts/). Берём путь из BASH_SOURCE, переходим туда и печатаем полный путь — так путь не зависит от того, откуда вы вызвали source.
_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Корень проекта диплома: на уровень выше scripts/ (там лежат Terraform, Ansible и т.д.).
DIPLOM_ROOT="$(cd "${_SCRIPT_DIR}/.." && pwd)"
ANSIBLE_DIPLOM_DIR="${DIPLOM_ROOT}/Ansible"
ANSIBLE_DIPLOM_INVENTORY="${ANSIBLE_DIPLOM_DIR}/inventory/hosts.yml"
DIPLOM_TERRAFORM_DIR="${DIPLOM_ROOT}/Terraform"
DIPLOM_PLAYBOOK="${ANSIBLE_DIPLOM_DIR}/playbook.yml"
# Абсолютный путь к этому файлу (для diplom-help и подсказки source в ~/.bashrc).
DIPLOM_HELPERS_SH="${_SCRIPT_DIR}/$(basename "${BASH_SOURCE[0]}")"
# Временная переменная больше не нужна; после source она попала бы в вашу оболочку — убираем, чтобы не засорять список переменных.
unset _SCRIPT_DIR

# Справка для новичка: все способы подключения и доступные команды.
function s12-help() {
  cat <<EOF
=== Хелперы Ansible (дипломный стенд) ===

Перед командами нужны: установленный ansible, доступ по SSH к ВМ, актуальный inventory (s12-inventory-sync после смены NAT в Yandex).

Цифра N в командах — номер из имени хоста в инвентаре: postgre-N, nginx-backend-N (пример: 1 → postgre-1).

--- Общий аудит доступности серверов ---
  s12-audit             для каждого хоста из all: ansible … -m ping, первая строка без «=> { …».

--- Инвентарь и внешние IP (эфемерный NAT в Yandex) ---
  s12-inventory-sync            обновить state Terraform и перезаписать Ansible/inventory/hosts.yml
                                (ansible_host = актуальный nat_ip). Подключает Terraform/tfenv.sh, если файл есть.
  s12-inventory-sync --nginx    то же + ansible-playbook --tags nginx (LocalSettings и прокси,
                                если сменился публичный адрес nginx-proxy)

--- Patroni (PostgreSQL-кластер) ---
  pg-start N            запустить сервис patroni на узле postgre-N
  pg-stop N             остановить patroni на узле postgre-N
  pg-status N           статус patroni
  pg-cluster N          список узлов кластера (patronictl list), можно с любого N

--- Nginx ---
  nginx-proxy-start
  nginx-proxy-stop
  nginx-proxy-status
    
  nginx-backend-start N
  nginx-backend-stop N
  nginx-backend-status N
  
--- Резервные копии MediaWiki (хост mgmt; каталог по умолчанию /srv/backups/wiki) ---
  wiki-backup-tool …    backup (полный ФС+БД+prune) | list | restore;
                        restore с этого ПК подтверждается автоматически (без префиксов в команде).
                        Имя БД по умолчанию: my_wiki (Ansible: pg_wiki_db / wiki_backup_pg_db; на mgmt в
                        wiki-backup-tool.sh подставляется при деплое). Вручную: --pg-db ИМЯ (backup | restore).
                        Имена файлов дампа: wiki-backup-tool list; шаблон …/ИМЯ_YYYYMMDD_HHMM.dump.
                        Пример полного restore:
                          wiki-backup-tool restore \\
                            --fs /srv/backups/wiki/fs/mediawiki_fs_YYYYMMDD_HHMM.tar.gz \\
                            --db /srv/backups/wiki/db/my_wiki_YYYYMMDD_HHMM.dump
                          (например …_20260417_0315… в обоих именах)
                        Только база: wiki-backup-tool restore --db /srv/backups/wiki/db/my_wiki_YYYYMMDD_HHMM.dump
                        Другая целевая БД: … restore --db ПУТЬ_к_.dump --pg-db другое_имя
                        Другой backend: добавьте --backend-ip <private_ip> (с --fs)
                        Запуск restore прямо на mgmt (ssh): интерактивный терминал или
                        WIKI_BACKUP_RESTORE_CONFIRM=yes — см. /usr/local/sbin/wiki-backup-tool.sh --help
  wiki-backup-recent    последние файлы в дереве бэкапов (find + сортировка по дате)
  wiki-backup-cron      содержимое /etc/cron.d/wiki-backup
  wiki-backup-log       хвост /var/log/wiki-backup.log

Повторно открыть эту справку: s12-help
EOF
}

# По каждому хосту из all: отдельный ping, первая строка вывода без хвоста «=> { …» (обрезка после статуса).
function s12-audit() {
  local inv="${ANSIBLE_DIPLOM_INVENTORY}"
  local h

  if ! command -v ansible &>/dev/null; then
    echo "Нужна команда ansible." >&2
    return 1
  fi

  while IFS= read -r h; do
    [[ -z "$h" ]] && continue
    ansible "$h" -i "$inv" -m ping "$@" 2>&1 | head -n 1 | sed 's/[[:space:]]*=>.*$//'
  done < <(ansible all -i "$inv" --list-hosts 2>/dev/null | sed -n 's/^[[:space:]]\{1,\}\([a-zA-Z0-9_.-][a-zA-Z0-9_.-]*\)$/\1/p')
}

# После перезагрузки ВМ без резервируемого публичного IP Yandex может выдать новый NAT.
# Terraform (99_ansible_inventory.tf) кладёт nat_ip в ansible_host; targeted apply обновляет только файл inventory.
# В каталоге Terraform подключается tfenv.sh (если есть), иначе нужны уже экспортированные YC_*.
function s12-inventory-sync() {
  local run_nginx=0
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --nginx|--apply-nginx) run_nginx=1; shift ;;
      -h|--help)
        cat <<'EOF'
s12-inventory-sync [ --nginx ]

  В каталоге Terraform: init при необходимости, затем
  terraform apply -target=local_file.ansible_inventory
  — подтягивает актуальные nat_ip из облака и перезаписывает inventory/hosts.yml.
  ВМ и диски не меняет.

  --nginx   дополнительно: ansible-playbook playbook.yml --tags nginx
            (обновить конфиги и LocalSettings, если изменился внешний IP прокси).

  Нужны: terraform, CLI yc и/или переменные YC_* (как при обычном apply).
  Если в Terraform/ лежит tfenv.sh — он подключается автоматически (как перед ручным apply).
EOF
        return 0
        ;;
      *)
        echo "s12-inventory-sync: неизвестный аргумент: $1 (см. s12-inventory-sync --help)" >&2
        return 1
        ;;
    esac
  done

  if ! command -v terraform &>/dev/null; then
    echo "Нужна команда terraform." >&2
    return 1
  fi
  if [[ ! -d "$DIPLOM_TERRAFORM_DIR" ]]; then
    echo "Нет каталога Terraform: $DIPLOM_TERRAFORM_DIR" >&2
    return 1
  fi

  (
    cd "$DIPLOM_TERRAFORM_DIR" || exit 1
    if [[ -f tfenv.sh ]]; then
      # shellcheck source=/dev/null
      source ./tfenv.sh
    elif [[ -z "${YC_TOKEN:-}" ]]; then
      echo "Внимание: YC_TOKEN не задан и Terraform/tfenv.sh не найден — terraform может не авторизоваться." >&2
      echo "Выполните: source ${DIPLOM_TERRAFORM_DIR}/tfenv.sh   или экспортируйте YC_TOKEN / YC_CLOUD_ID / YC_FOLDER_ID." >&2
    fi
    if [[ ! -d .terraform ]]; then
      echo "Первый запуск: terraform init…"
      terraform init -input=false || exit 1
    fi
    echo "Обновление inventory из облака (local_file.ansible_inventory)…"
    terraform apply -auto-approve -target=local_file.ansible_inventory
  ) || return 1

  echo "Inventory обновлён: $ANSIBLE_DIPLOM_INVENTORY"

  if [[ "$run_nginx" == 1 ]]; then
    if ! command -v ansible-playbook &>/dev/null; then
      echo "Нужна команда ansible-playbook для --nginx." >&2
      return 1
    fi
    echo "Плейбук: тег nginx (proxy + backend)…"
    ansible-playbook -i "$ANSIBLE_DIPLOM_INVENTORY" "$DIPLOM_PLAYBOOK" --tags nginx
  fi
}

_ansible_quiet() {
  ANSIBLE_STDOUT_CALLBACK=minimal ANSIBLE_NOCOLOR=1 "$@" 2>&1 | head -n 7
}

# --- Postgre / Patroni ---

_pg_patroni() {
  local action="$1"
  local num="$2"

  if [[ -z "$num" ]]; then
    echo "Укажите номер сервера" >&2
    return 1
  fi

  local host="postgre-${num}"
  local -a base=(
    ansible "$host"
    -i "$ANSIBLE_DIPLOM_INVENTORY"
    -b
  )

  case "$action" in
    start)
      _ansible_quiet "${base[@]}" -m ansible.builtin.systemd -a "name=patroni state=started"
      ;;
    stop)
      _ansible_quiet "${base[@]}" -m ansible.builtin.systemd -a "name=patroni state=stopped"
      ;;
    status)
      "${base[@]}" -m ansible.builtin.shell -a "systemctl status patroni --no-pager -l | head -n 1"
      ;;
    cluster)
      "${base[@]}" -m ansible.builtin.command -a "patronictl -c /etc/patroni/config.yml list"
      ;;
    *)
      echo "Неизвестное действие: $action" >&2
      return 1
      ;;
  esac
}

function pg-start() { _pg_patroni start "$1"; }
function pg-stop() { _pg_patroni stop "$1"; }
function pg-status() { _pg_patroni status "$1"; }
function pg-cluster() { _pg_patroni cluster "$1"; }

# --- Nginx proxy / backend ---

_nginx_ansible() {
  local role="$1"
  local action="$2"
  local num="${3:-}"

  local host
  case "$role" in
    proxy)
      host="nginx-proxy"
      ;;
    backend)
      if [[ -z "$num" ]]; then
        echo "Для backend укажите номер сервера (например 1 или 2)" >&2
        return 1
      fi
      host="nginx-backend-${num}"
      ;;
    *)
      echo "Роль должна быть proxy или backend" >&2
      return 1
      ;;
  esac

  local -a base=(
    ansible "$host"
    -i "$ANSIBLE_DIPLOM_INVENTORY"
    -b
  )

  case "$action" in
    start)
      _ansible_quiet "${base[@]}" -m ansible.builtin.service -a "name=nginx state=started"
      ;;
    stop)
      _ansible_quiet "${base[@]}" -m ansible.builtin.service -a "name=nginx state=stopped"
      ;;
    status)
      _ansible_quiet "${base[@]}" -m ansible.builtin.shell -a "systemctl status nginx --no-pager -l | head -n 1"
      ;;
    *)
      echo "Неизвестное действие: $action" >&2
      return 1
      ;;
  esac
}

function nginx-proxy-start() { _nginx_ansible proxy start; }
function nginx-proxy-stop() { _nginx_ansible proxy stop; }
function nginx-proxy-status() { _nginx_ansible proxy status; }

function nginx-backend-start() { _nginx_ansible backend start "$1"; }
function nginx-backend-stop() { _nginx_ansible backend stop "$1"; }
function nginx-backend-status() { _nginx_ansible backend status "$1"; }

# --- Резервное копирование MediaWiki (mgmt) ---

# Скрипт на mgmt: /usr/local/sbin/wiki-backup-tool.sh. Для restore без TTY хелпер сам передаёт
# WIKI_BACKUP_RESTORE_CONFIRM=yes, если переменная не задана (переопределение: export перед вызовом).
function wiki-backup-tool() {
  local -a base=(
    ansible "mgmt"
    -i "$ANSIBLE_DIPLOM_INVENTORY"
    -b
  )
  local env_prefix=""
  if [[ "${1:-}" == "restore" ]]; then
    if [[ -n "${WIKI_BACKUP_RESTORE_CONFIRM+x}" ]]; then
      env_prefix="WIKI_BACKUP_RESTORE_CONFIRM=$(printf '%q' "$WIKI_BACKUP_RESTORE_CONFIRM") "
    else
      env_prefix="WIKI_BACKUP_RESTORE_CONFIRM=yes "
    fi
  elif [[ -n "${WIKI_BACKUP_RESTORE_CONFIRM:-}" ]]; then
    env_prefix="WIKI_BACKUP_RESTORE_CONFIRM=$(printf '%q' "$WIKI_BACKUP_RESTORE_CONFIRM") "
  fi
  local remote_cmd="${env_prefix}$(printf '%q ' /usr/local/sbin/wiki-backup-tool.sh "$@")"
  _ansible_quiet "${base[@]}" -m ansible.builtin.shell -a "$remote_cmd"
}

_wiki_backup_mgmt() {
  local action="$1"

  local -a base=(
    ansible "mgmt"
    -i "$ANSIBLE_DIPLOM_INVENTORY"
    -b
  )

  case "$action" in
    recent)
      "${base[@]}" -m ansible.builtin.shell -a "find /srv/backups/wiki -type f -printf '%TY-%Tm-%Td %TT %p\\n' 2>/dev/null | sort -r | head -25"
      ;;
    cron)
      "${base[@]}" -m ansible.builtin.command -a "cat /etc/cron.d/wiki-backup"
      ;;
    log)
      "${base[@]}" -m ansible.builtin.command -a "tail -n 40 /var/log/wiki-backup.log"
      ;;
    *)
      echo "Действие: recent | cron | log" >&2
      return 1
      ;;
  esac
}

function wiki-backup-run() { wiki-backup-tool backup; }
function wiki-backup-recent() { _wiki_backup_mgmt recent; }
function wiki-backup-cron() { _wiki_backup_mgmt cron; }
function wiki-backup-log() { _wiki_backup_mgmt log; }
