#!/usr/bin/env bash
# Доставка статического ресурса на devops-vm
# Использование: scripts/deploy.sh [--dry-run]
set -euo pipefail

REMOTE="${REMOTE:-devops}"                  # псевдоним из ~/.ssh/config (ПР № 5, шаг 1.6)
REMOTE_DIR="/var/www/devops-site"
SITE_URL="${SITE_URL:-https://devops.local}"
CA_CERT="${CA_CERT:-${HOME}/devops.crt}"

err() { echo "deploy: $*" >&2; }

# Требование 2: работа из любого каталога репозитория
REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || { err "запуск вне Git-репозитория"; exit 1; }
cd "$REPO_ROOT"
LOCAL_DIR="${REPO_ROOT}/site/"

# 1. Разбор аргумента --dry-run (требование 1)
DRY_RUN=0
case "${1:-}" in
    "")        ;;
    --dry-run) DRY_RUN=1 ;;
    *)         err "неизвестный аргумент: $1"; echo "Использование: $0 [--dry-run]" >&2; exit 1 ;;
esac

# 2. Проверки (требования 4 и 5)
if [[ ! -f "${LOCAL_DIR}index.html" ]]; then
    err "файл site/index.html не найден — доставка отменена (иначе --delete удалит главную страницу)"
    exit 1
fi
# изменения отслеживаемых файлов (рабочая копия и индекс) и неотслеживаемые файлы в site/
if ! git diff --quiet || ! git diff --cached --quiet \
   || [[ -n "$(git ls-files --others --exclude-standard -- site/)" ]]; then
    err "есть незафиксированные изменения — доставка отменена:"
    git status --short >&2
    exit 1
fi

COMMIT="$(git rev-parse --short HEAD)"

# 3. Синхронизация (требования 3, 8, 9): один вызов rsync = одно SSH-соединение,
#    BatchMode исключает интерактивный запрос пароля
RSYNC_OPTS=(-az --delete "--chmod=D755,F644" -e "ssh -o BatchMode=yes -o ConnectTimeout=5")
[[ $DRY_RUN -eq 1 ]] && RSYNC_OPTS+=(--dry-run -v)
echo "deploy: коммит ${COMMIT} -> ${REMOTE}:${REMOTE_DIR}$([[ $DRY_RUN -eq 1 ]] && echo ' (пробный запуск)')"
if ! rsync "${RSYNC_OPTS[@]}" "$LOCAL_DIR" "${REMOTE}:${REMOTE_DIR}/"; then
    err "ошибка rsync (проверьте ключ, доступность ${REMOTE} и права на ${REMOTE_DIR})"
    exit 1
fi

# 4. При --dry-run — завершение без проверки доступности
if [[ $DRY_RUN -eq 1 ]]; then
    echo "deploy: пробный запуск завершён, состояние сервера не изменено"
    exit 0
fi

# 5. Проверка доступности с проверкой сертификата (требование 6)
if ! curl -fsS --max-time 10 --cacert "$CA_CERT" -o /dev/null "$SITE_URL/"; then
    err "ресурс ${SITE_URL} недоступен после доставки"
    exit 1
fi

# Требование 7
echo "deploy: OK, доставлен коммит ${COMMIT}"
