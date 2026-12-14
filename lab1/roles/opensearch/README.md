# Ansible Role: opensearch

Роль устанавливает и настраивает **OpenSearch** и **OpenSearch Dashboards** (по умолчанию версии `3.8.0`) в режиме `single-node` напрямую из официальных APT-репозиториев на целевой Linux-машине (Ubuntu/Debian), а также настраивает ролевую модель безопасности (RBAC) и шаблон индекса для data stream `logs` через Security REST API.

## Требования

- Целевая ОС: Ubuntu 22.04/24.04 LTS или Debian 12 (поддерживаются `amd64` и `arm64`).
- Ansible `>= 2.15` с коллекцией `ansible.posix` (для модуля `ansible.posix.sysctl`).
- Для автотестов: `molecule`, `molecule-plugins[docker]`, коллекция `community.docker` и запущенный Docker.
- Права суперпользователя (`become: true`) и доступ к `artifacts.opensearch.org`.

## Параметры роли (`defaults/main.yml`)

| Переменная | Значение по умолчанию | Обоснование вынесения в параметры |
| :--- | :--- | :--- |
| `opensearch_version` | `"3.8.0"` | Позволяет фиксировать или обновлять версию OpenSearch без правки задач. |
| `opensearch_dashboards_version` | `"3.8.0"` | Позволяет управлять версией Dashboards синхронно с OpenSearch. |
| `opensearch_cluster_name` | `"iac-opensearch-cluster"` | Уникальное имя кластера, меняется под конкретное окружение (`dev`/`stage`/`prod`). |
| `opensearch_node_name` | `"{{ inventory_hostname }}"` | Имя узла по умолчанию привязано к хосту из inventory, но может быть переопределено. |
| `opensearch_discovery_type` | `"single-node"` | Режим обнаружения нод; по умолчанию одноузловый, может быть изменён при масштабировании. |
| `opensearch_network_host` | `"127.0.0.1"` | Сетевой интерфейс прослушивания (`127.0.0.1` по умолчанию для безопасности). |
| `opensearch_http_port` | `9200` | HTTP/HTTPS-порт API OpenSearch. |
| `opensearch_heap_size` | `"1g"` | Размер JVM heap (`-Xms`/`-Xmx`), зависит от объёма RAM целевой машины. |
| `opensearch_jvm_extra_options` | `[]` | Дополнительные опции JVM (например, `-XX:-UseContainerSupport` при тестировании в systemd-контейнере Molecule). |
| `opensearch_security_enabled` | `true` | Включение/отключение Security-плагина и HTTPS. |
| `opensearch_validate_certs` | `false` | Проверка TLS-сертификатов (отключена для самоподписанных demo-сертификатов, включается при собственном PKI). |
| `opensearch_configure_rbac` | `true` (если security включён) | Управляет применением задач Security REST API (`tasks/security.yml`). |
| `opensearch_admin_user` / `opensearch_admin_password` | `"admin"` / из Vault или ENV | Учётные данные администратора для инициализации и Security REST API (пароль не хранится в открытом виде). |
| `opensearch_writer_user` / `opensearch_writer_password` / `opensearch_writer_role` | `"logs_writer"` / Vault / `"logs_writer_role"` | Пользователь и роль с правами только на запись в data stream `logs`. |
| `opensearch_reader_user` / `opensearch_reader_password` / `opensearch_reader_role` | `"logs_reader"` / Vault / `"logs_reader_role"` | Пользователь и роль с правами только на чтение индексов `logs*`. |
| `opensearch_cluster_admin_user` / `opensearch_cluster_admin_password` / `opensearch_cluster_admin_role` | `"cluster_admin"` / Vault / `"cluster_admin_role"` | Пользователь и роль администратора кластера без доступа к данным индексов. |
| `opensearch_logs_data_stream` | `"logs"` | Имя data stream для логов. |
| `opensearch_logs_index_template_name` | `"logs-data-stream-template"` | Имя шаблона индекса для data stream. |
| `opensearch_install_dashboards` | `true` | Позволяет отключать установку Dashboards (например, в быстрых тестах OpenSearch API). |
| `opensearch_dashboards_host` / `opensearch_dashboards_port` | `"127.0.0.1"` / `5601` | Адрес и порт веб-интерфейса OpenSearch Dashboards. |
| `opensearch_api_retries` / `opensearch_api_delay` | `30` / `5` | Ограничение числа попыток и интервал ожидания готовности API. |

## Запуск автотестов Molecule

```bash
cd lab1/roles/opensearch
# Укажите путь к файлу с паролем Ansible Vault (по умолчанию lab1/.vault_pass)
ANSIBLE_VAULT_PASSWORD_FILE=../../.vault_pass molecule test
```
