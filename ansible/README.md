# Ansible для учебной VM

Роли подготавливают Ubuntu Server 24.04 amd64, создают пользователя devops с ключом, настраивают SSH и UFW, устанавливают Nginx и запускают контейнер по фиксированному SHA.

Из каталога ansible установите коллекции командой `ansible-galaxy collection install -r requirements.yml`. В обоих inventory проверьте фактический адрес VM. Публичный ключ контроллера должен находиться в `~/.ssh/devops_vm.pub`, проверенный ключ хоста в `~/.ssh/known_hosts`.

Запустите `ansible-playbook -i inventory/bootstrap.ini site.yml --syntax-check` и `ansible-playbook site.yml --syntax-check`. Для bootstrap используйте доступ пользователя student. После bootstrap повторите `ansible-playbook site.yml` с prod inventory и дважды запустите `ansible-playbook verify.yml`. Сравните PLAY RECAP двух запусков.

Для проверки восстановления удалите контейнер только на выделенном учебном стенде, зафиксируйте отказ аудита и верните желаемое состояние запуском site.yml. Несуществующий SHA проверяется через `-e app_tag=...` с последующей проверкой, что прежний контейнер остаётся запущенным.
