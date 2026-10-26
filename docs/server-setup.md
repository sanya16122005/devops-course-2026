# Конфигурация виртуальной машины devops-vm

Документ описывает конфигурацию учебного сервера и позволяет восстановить её со снимка
`01-clean-install`. Команды с пометкой **[VM]** выполняются на сервере, **[Хост]** — на хостовой
системе (Windows 11: PowerShell для SSH, WSL 1 для rsync). Исходные данные для Ansible-ролей (ПР № 11).

## 1. Параметры машины

| Параметр | Значение |
|---|---|
| Средство виртуализации | Oracle VirtualBox 7.x |
| Имя машины / имя узла | `devops-vm` |
| ОС | Ubuntu Server 24.04 LTS (64-bit), без графической подсистемы, OpenSSH server установлен при инсталляции |
| Оперативная память | 2048 МБ |
| Процессор | 2 ядра |
| Диск | 25 ГБ, динамически расширяемый (VDI), разметка «Use an entire disk» |
| Учётная запись при установке | `student` (группа `sudo`) |

## 2. Сетевые интерфейсы

| Адаптер | Тип | Интерфейс в ОС | Адрес | Назначение |
|---|---|---|---|---|
| 1 | NAT | `enp0s3` | `10.0.2.15/24` (DHCP VirtualBox) | доступ в Интернет (apt, Docker Hub); SSH с хоста через проброс порта |
| 2 | Host-only (`VirtualBox Host-Only Ethernet Adapter`, сеть `192.168.56.0/24`) | `enp0s8` | `192.168.56.101/24` (DHCP host-only) | обращение с хоста напрямую: веб-сервер, имя `devops.local` |

Проверка: `ip -brief address`. Адрес Host-only назначается по DHCP; если он отличается от
`192.168.56.101`, его нужно поправить в файле hosts хоста (раздел 5.3).

## 3. Правило проброса портов

Адаптер 1 (NAT) → «Дополнительно» → «Проброс портов»:

| Имя | Протокол | Адрес хоста | Порт хоста | Адрес гостя | Порт гостя |
|---|---|---|---|---|---|
| ssh | TCP | 127.0.0.1 | 2222 | — | **2222** (до усиления SSH было 22) |

## 4. Учётные записи

| Имя | Группы | Способ аутентификации по SSH |
|---|---|---|
| `student` | `student`, `sudo` | вход по SSH запрещён (`AllowUsers devops`); используется только в консоли VirtualBox |
| `devops` | `devops`, `sudo`, `docker` | только по ключу ed25519 `~/.ssh/devops_vm` (хост), пароль нужен только для `sudo` |
| `root` | — | вход по SSH запрещён (`PermitRootLogin no`) |

Восстановление **[VM]** (в консоли VirtualBox или по `ssh student@127.0.0.1 -p 2222`, пока порт 22):

```bash
sudo adduser devops                  # задать пароль, остальные поля — Enter
sudo usermod -aG sudo devops
groups devops                        # devops : devops sudo
```

Ключ **[Хост]** (создаётся один раз, хранится на хосте; при восстановлении повторно не создаётся):

```powershell
ssh-keygen -t ed25519 -C "devops-vm-key" -f $env:USERPROFILE\.ssh\devops_vm
type $env:USERPROFILE\.ssh\devops_vm.pub | ssh devops@127.0.0.1 -p 2222 "mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys"
```

Права на сервере: `~/.ssh` — `700`, `~/.ssh/authorized_keys` — `600` (`stat -c '%a %n' ~/.ssh ~/.ssh/authorized_keys`).

Файл `~/.ssh/config` на хосте (`C:\Users\user\.ssh\config`, копия в WSL — `~/.ssh/config`):

```
Host devops
    HostName 127.0.0.1
    Port 2222
    User devops
    IdentityFile ~/.ssh/devops_vm
    IdentitiesOnly yes
```

## 5. Служба SSH

Основной файл `/etc/ssh/sshd_config` не изменяется (эталон сохранён как `/etc/ssh/sshd_config.backup`).
Изменения — в дополняющем файле **`/etc/ssh/sshd_config.d/99-hardening.conf`**:

| Директива | Значение | Назначение |
|---|---|---|
| `Port` | `2222` | нестандартный порт |
| `PermitRootLogin` | `no` | запрет входа root |
| `PasswordAuthentication` | `no` | только ключи |
| `PubkeyAuthentication` | `yes` | вход по открытому ключу |
| `PermitEmptyPasswords` | `no` | запрет пустых паролей |
| `MaxAuthTries` | `3` | попыток аутентификации за соединение |
| `LoginGraceTime` | `30` | секунд на аутентификацию |
| `AllowUsers` | `devops` | единственный разрешённый пользователь |
| `X11Forwarding` | `no` | без проброса X11 |
| `ClientAliveInterval` | `300` | проверка клиента раз в 5 мин |
| `ClientAliveCountMax` | `2` | разрыв после 2 неотвеченных проверок |

Восстановление **[VM]** (текущую сессию не закрывать, проверять новым подключением):

```bash
sudo cp /etc/ssh/sshd_config /etc/ssh/sshd_config.backup
sudo tee /etc/ssh/sshd_config.d/99-hardening.conf >/dev/null <<'CONF'
Port 2222
PermitRootLogin no
PasswordAuthentication no
PubkeyAuthentication yes
PermitEmptyPasswords no
MaxAuthTries 3
LoginGraceTime 30
AllowUsers devops
X11Forwarding no
ClientAliveInterval 300
ClientAliveCountMax 2
CONF
# 50-cloud-init.conf с PasswordAuthentication yes читается раньше 99-го — закомментировать
grep -r "PasswordAuthentication" /etc/ssh/sshd_config.d/ /etc/ssh/sshd_config
sudo sed -i 's/^PasswordAuthentication yes/#PasswordAuthentication yes/' /etc/ssh/sshd_config.d/50-cloud-init.conf 2>/dev/null
sudo sshd -t && echo "Конфигурация корректна"
sudo sshd -T | grep -Ei "^(port|permitrootlogin|passwordauthentication|maxauthtries|allowusers)"
# в Ubuntu 24.04 порт задаёт ssh.socket — переключаемся на ssh.service
sudo systemctl disable --now ssh.socket
sudo systemctl enable --now ssh.service
sudo systemctl restart ssh
sudo ss -tlnp | grep sshd            # 0.0.0.0:2222 и [::]:2222
```

После этого в VirtualBox изменить «Порт гостя» правила `ssh` на `2222` (раздел 3) и проверить с хоста `ssh devops`.

### 5.3. Локальное доменное имя

Хост, файл `C:\Windows\System32\drivers\etc\hosts` (редактируется Блокнотом от имени администратора):

```
192.168.56.101    devops.local
```

Затем `ipconfig /flushdns`; в WSL — `wsl --shutdown` и новый терминал (WSL 1 копирует hosts Windows в `/etc/hosts` при запуске).

Сервер **[VM]**:

```bash
sudo hostnamectl set-hostname devops-vm
sudo sed -i 's/^127.0.1.1.*/127.0.1.1 devops-vm.devops.local devops-vm/' /etc/hosts
hostname -f                          # devops-vm.devops.local
```

## 6. Правила межсетевого экрана

Политики по умолчанию: **deny (incoming)**, **allow (outgoing)**, disabled (routed). Журналирование: `medium`.

| № | Порт | Действие | Комментарий |
|---|---|---|---|
| 1 | 2222/tcp | LIMIT IN | SSH rate-limited (6+ соединений за 30 с — блокировка) |
| 2 | 80/tcp | ALLOW IN | HTTP |
| 3 | 443/tcp | ALLOW IN | HTTPS |

(и такие же правила `(v6)` для IPv6.) Восстановление **[VM]** — строго в этом порядке, разрешающее правило до `enable`:

```bash
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw limit 2222/tcp comment 'SSH rate-limited'
sudo ufw allow 80/tcp comment 'HTTP'
sudo ufw allow 443/tcp comment 'HTTPS'
sudo ufw enable
sudo ufw logging medium
sudo ufw status verbose
```

Не использовать `sudo ufw allow ssh` — это порт 22 из `/etc/services`, а не фактический 2222.

## 7. Снимки состояния

| Снимок | Момент создания |
|---|---|
| `01-clean-install` | после установки ОС и `apt upgrade`, до любой настройки (ПР № 5, раздел 3.4) |
| `02-keys-configured` | создана учётная запись `devops`, вход по ключу, `~/.ssh/config` (ПР № 5, задание 1) |
| `03-ssh-hardened` | применён `99-hardening.conf`, порт 2222, проброс 2222→2222 (ПР № 5, задание 2) |
| `04-nginx-https` | Nginx, HTTPS с самоподписанным сертификатом, контент доставлен rsync (ПР № 6, задание 2) |
| `05-docker-compose` | Docker Engine, проект `~/app` (приложение + PostgreSQL) запущен (ПР № 7, задание 2) |

## 8. Веб-сервер

| Параметр | Значение |
|---|---|
| Пакет | `nginx` из репозитория Ubuntu (`sudo apt install -y nginx`), версия 1.24.0 |
| Процессы | master — `root`, worker — `www-data` |
| Конфигурация ресурса | `/etc/nginx/sites-available/devops-site`, ссылка в `/etc/nginx/sites-enabled/devops-site`; копия в репозитории — `configs/nginx/devops-site` |
| Стандартный ресурс | отключён: удалена ссылка `/etc/nginx/sites-enabled/default` (файл в `sites-available` сохранён) |
| Каталог ресурса | `/var/www/devops-site`, владелец `devops:devops`, каталог `755`, файлы `644` |
| Журналы | `/var/log/nginx/devops-site.access.log`, `/var/log/nginx/devops-site.error.log` |
| Сертификат | `/etc/ssl/certs/devops.crt`, `root:root`, `644`, самоподписанный, SAN `DNS:devops.local`, RSA 2048, срок 365 дней |
| Закрытый ключ | `/etc/ssl/private/devops.key`, `root:root`, `600` (читает только master-процесс) |
| Протоколы | TLSv1.2, TLSv1.3; HTTP (80) → 301 на HTTPS (443); HSTS не используется |
| Доставка содержимого | `scripts/deploy.sh` (rsync `--delete --chmod=D755,F644`, одно SSH-соединение) |

Восстановление **[VM]**:

```bash
sudo apt update && sudo apt install -y nginx rsync
sudo mkdir -p /var/www/devops-site
sudo chown -R devops:devops /var/www/devops-site
sudo openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
  -keyout /etc/ssl/private/devops.key \
  -out /etc/ssl/certs/devops.crt \
  -subj "/CN=devops.local" \
  -addext "subjectAltName=DNS:devops.local"
sudo chmod 600 /etc/ssl/private/devops.key
# конфигурация — содержимое configs/nginx/devops-site из репозитория
sudo cp ~/devops-course-2026/configs/nginx/devops-site /etc/nginx/sites-available/devops-site
sudo ln -s /etc/nginx/sites-available/devops-site /etc/nginx/sites-enabled/
sudo rm /etc/nginx/sites-enabled/default
sudo nginx -t && sudo systemctl reload nginx
```

**[Хост, WSL]**: `scp devops:/etc/ssl/certs/devops.crt ~/devops.crt`, затем `scripts/deploy.sh`.
Если сертификат перевыпущен, `~/devops.crt` на хосте нужно скопировать заново.

## 9. Контейнеризация

| Параметр | Значение |
|---|---|
| Docker Engine | из официального репозитория `download.docker.com` (пакеты `docker-ce`, `docker-ce-cli`, `containerd.io`, `docker-buildx-plugin`, `docker-compose-plugin`); пакет `docker.io` не используется; версия — `docker version --format '{{.Server.Version}}'` (не ниже 28.0) |
| Группа `docker` | только `devops` (у него есть `sudo`; участник группы `docker` фактически равен root) |
| Проект на сервере | `~/app` = `/home/devops/app` (доставляется из `app/` репозитория: `rsync -avz --delete --exclude=.env app/ devops:app/`) |
| Имя проекта Compose | `app` → контейнеры `app-db-1`, `app-app-1`, сеть `app_backend`, том `app_db_data` |
| Файл секретов | `/home/devops/app/.env`, владелец `devops`, права `600`, создаётся только на сервере из `.env.example`, в Git не попадает (`.gitignore`, `.dockerignore`) |
| Образы | `devops-app:1.0` (сборка из `app/Dockerfile`, база `python:3.12-slim`, пользователь `app`), `postgres:16-alpine` |
| Публикуемые порты | `127.0.0.1:5000 → app:5000`; порт СУБД `5432` не публикуется |
| Тома | `app_db_data` → `/var/lib/postgresql/data` |
| Перезапуск | `restart: unless-stopped` у обоих сервисов |
| Обратный прокси | `location /app/ { proxy_pass http://127.0.0.1:5000/; ... }` в HTTPS-блоке `devops-site` (заголовки Host, X-Real-IP, X-Forwarded-For, X-Forwarded-Proto) |

Восстановление **[VM]**:

```bash
# 1. Docker Engine (docs.docker.com/engine/install/ubuntu)
for pkg in docker.io docker-doc docker-compose docker-compose-v2 podman-docker containerd runc; do sudo apt-get remove -y $pkg; done
sudo apt-get update && sudo apt-get install -y ca-certificates curl
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo usermod -aG docker devops       # затем выйти и зайти заново
docker run --rm hello-world

# 2. Проект ([Хост, WSL] из корня репозитория: rsync -avz --delete --exclude=.env app/ devops:app/)
cd ~/app
cp .env.example .env && chmod 600 .env
sed -i "s/^POSTGRES_PASSWORD=.*/POSTGRES_PASSWORD=$(openssl rand -hex 16)/" .env
docker compose up -d --build
docker compose ps                    # db (healthy), app Up

# 3. Обратный прокси: конфигурация configs/nginx/devops-site уже содержит location /app/
sudo nginx -t && sudo systemctl reload nginx
```

Проверка **[Хост]**: `curl --cacert ~/devops.crt https://devops.local/app/` → `Hello from Docker, Sterligov! Visits: N`.

## Проверка

```bash
# [VM] из корня копии репозитория
scripts/audit.sh; echo $?            # 0
```
