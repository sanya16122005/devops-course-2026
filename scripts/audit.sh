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

echo "Пройдено: $PASS, не пройдено: $FAIL"
[[ $FAIL -eq 0 ]] && exit 0 || exit 1
