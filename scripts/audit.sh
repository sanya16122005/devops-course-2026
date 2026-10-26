#!/usr/bin/env bash
# Аудит конфигурации devops-vm.
# Запуск на сервере из корня репозитория: scripts/audit.sh
# Код возврата: 0 — все проверки пройдены, 1 — есть непройденные проверки.
# CERT_MIN_DAYS — минимальный остаток срока действия сертификата в днях (по умолчанию 30).
set -uo pipefail
PASS=0; FAIL=0
CERT_MIN_DAYS="${CERT_MIN_DAYS:-30}"

check() {
    local desc="$1" expected="$2" actual="$3"
    if [[ "$actual" == "$expected" ]]; then
        echo " [OK]   $desc"; ((PASS++))
    else
        echo " [FAIL] $desc (ожидалось: '$expected', получено: '$actual')"; ((FAIL++))
    fi
}

echo "Аудит конфигурации: $(hostname -f), $(date '+%Y-%m-%d %H:%M')"

echo "[1] Служба SSH"
SSHD_T="$(sudo sshd -T 2>/dev/null)"
check "Вход от имени root запрещён"        "no" "$(awk '/^permitrootlogin /{print $2}'        <<<"$SSHD_T")"
check "Парольная аутентификация отключена" "no" "$(awk '/^passwordauthentication /{print $2}' <<<"$SSHD_T")"
# TODO 1: порт отличен от 22
SSH_PORT="$(awk '/^port /{print $2; exit}' <<<"$SSHD_T")"
check "Порт SSH отличен от 22" "не 22" "$([[ -n "$SSH_PORT" && "$SSH_PORT" != "22" ]] && echo "не 22" || echo "${SSH_PORT:-пусто}")"
# TODO 2: MaxAuthTries равно 3
check "MaxAuthTries равно 3" "3" "$(awk '/^maxauthtries /{print $2}' <<<"$SSHD_T")"

echo "[2] Межсетевой экран"
UFW_V="$(sudo ufw status verbose 2>/dev/null)"
check "Межсетевой экран активен" "active" "$(awk '/^Status:/{print $2}' <<<"$UFW_V")"
# TODO 3: политика по умолчанию для входящего трафика — deny
check "Политика входящего трафика — deny" "deny" "$(sed -n 's/^Default: \([a-z]*\) (incoming).*/\1/p' <<<"$UFW_V")"

echo "[3] Учётные записи"
awk -F: '$3>=1000 && $3<65534 {printf "        %s (uid=%s)\n",$1,$3}' /etc/passwd

echo "[4] Веб-сервер"
SITE_DIR="/var/www/devops-site"
CERT="/etc/ssl/certs/devops.crt"
KEY="/etc/ssl/private/devops.key"
check "Служба nginx активна" "active" "$(systemctl is-active nginx 2>/dev/null)"
check "Конфигурация nginx корректна (nginx -t)" "0" "$(sudo nginx -t >/dev/null 2>&1; echo $?)"
check "Сертификат действует ещё не менее ${CERT_MIN_DAYS} дн." "0" \
      "$(openssl x509 -checkend $((CERT_MIN_DAYS * 86400)) -noout -in "$CERT" >/dev/null 2>&1; echo $?)"
WW_COUNT="$(sudo find "$SITE_DIR" -perm -o+w 2>/dev/null | wc -l)"
KEY_MODE="$(sudo stat -c '%a' "$KEY" 2>/dev/null || echo 'нет файла')"
check "Нет файлов с записью для всех; права ключа 600" "файлов o+w: 0; ключ: 600" \
      "файлов o+w: ${WW_COUNT}; ключ: ${KEY_MODE}"

echo "[5] Контейнеризация"
check "Служба docker активна" "active" "$(systemctl is-active docker 2>/dev/null)"
DB_HEALTH="$(docker inspect -f '{{.State.Health.Status}}' app-db-1 2>/dev/null)"
check "Контейнер СУБД в состоянии healthy" "healthy" "${DB_HEALTH:-нет контейнера}"
EXPOSED="$(ss -tln | awk 'NR>1 {print $4}' | grep -E ':(5000|5432)$' | grep -v '^127\.0\.0\.1:' | sort -u | paste -sd ' ' -)"
check "Порты 5000 и 5432 только на 127.0.0.1" "" "$EXPOSED"
check "Права файла ~/app/.env равны 600" "600" "$(stat -c '%a' "$HOME/app/.env" 2>/dev/null || echo 'нет файла')"

echo "Пройдено: $PASS, не пройдено: $FAIL"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1
