# Лабораторная работа №2 — Настройка безопасности OpenSearch и тестирование с Molecule

## Цель работы

Расширить собственную Ansible-роль [`opensearch`](../lab1/roles/opensearch/) из ЛР №1 задачами настройки ролевой модели безопасности (RBAC) и шаблона индекса для data stream `logs` через **Security REST API**, обеспечить безопасное хранение паролей через **Ansible Vault** и покрыть роль автоматическими тестами в **Molecule**.

---

## Часть 1. Ролевая модель и безопасность (Security REST API)

### 1.1. Включение Security-плагина

В [`lab1/roles/opensearch/defaults/main.yml`](../lab1/roles/opensearch/defaults/main.yml) добавлены и включены по умолчанию параметры безопасности:

- `opensearch_security_enabled: true` — при установке пакета `opensearch=3.8.0` передаётся `OPENSEARCH_INITIAL_ADMIN_PASSWORD` (из Ansible Vault), инициализируются TLS-сертификаты и Security-индекс, а в `opensearch.yml.j2` активируется HTTPS и `plugins.security.restapi.roles_enabled: ["all_access", "security_rest_api_access"]`.
- `opensearch_configure_rbac: true` — запускает модуль [`tasks/security.yml`](../lab1/roles/opensearch/tasks/security.yml) сразу после проверки готовности кластера (`tasks/verify.yml`).

### 1.2. Хранение паролей (Ansible Vault)

Пароли **не хранятся в открытом виде** ни в одном файле репозитория:

- Все пароли зашифрованы с помощью `ansible-vault` (`AES256`) в [`lab1/group_vars/opensearch/vault.yml`](../lab1/group_vars/opensearch/vault.yml):
  - `vault_opensearch_admin_password`
  - `vault_opensearch_writer_password`
  - `vault_opensearch_reader_password`
  - `vault_opensearch_cluster_admin_password`
- В `defaults/main.yml` переменные поддерживают как Ansible Vault, так и передачу через переменные окружения (`OPENSEARCH_ADMIN_PASSWORD`, `OPENSEARCH_WRITER_PASSWORD`, `OPENSEARCH_READER_PASSWORD`, `OPENSEARCH_CLUSTER_ADMIN_PASSWORD`).
- Файл с паролем от Vault (`lab1/.vault_pass`) добавлен в `.gitignore` (`*vault_pass*`) и не попадает в Git.
- На всех задачах, работающих с паролями или Basic Auth, выставлен `no_log: true`, чтобы учётные данные не попадали в логи Ansible/Molecule.

### 1.3. Шаблон индекса для data stream `logs`

Через `PUT /_index_template/logs-data-stream-template` создаётся шаблон индекса:

- `index_patterns: ["logs"]`
- `data_stream: {}`
- `priority: 500`
- `settings`: `number_of_shards: 1`, `number_of_replicas: 0` (оптимально для `single-node`, чтобы кластер оставался в статусе `green`)
- `mappings`: явные поля `@timestamp` (`date`) и `message` (`text`).

### 1.4. Настроенные роли, пользователи и role mappings

Все сущности создаются через официальный **Security REST API** (`/_plugins/_security/api/roles`, `/_plugins/_security/api/internalusers`, `/_plugins/_security/api/rolesmapping`) в [`tasks/security.yml`](../lab1/roles/opensearch/tasks/security.yml):

| Роль | Пользователь (role mapping) | `cluster_permissions` | `index_permissions` | Ограничения |
| :--- | :--- | :--- | :--- | :--- |
| `logs_writer_role` | `logs_writer` | `indices:data/write/bulk` *(только вход в transport bulk для индексации; без прав чтения и управления кластером)* | `logs`, `.ds-logs-*`: `indices:admin/auto_configure`, `indices:admin/create`, `indices:admin/data_stream/create`, `indices:admin/mapping/put`, `indices:data/write/index`, `indices:data/write/bulk*` | Нет прав на чтение (`403`), нет прав на запись в чужие индексы (`403`), нет прав управления/мониторинга кластера (`403`). |
| `logs_reader_role` | `logs_reader` | `[]` | `logs*`: `indices:data/read/*` | Только чтение индексов и data stream, подходящих под `logs*`. Запись (`403`), удаление (`403`) и чтение других индексов (`403`) запрещены. |
| `cluster_admin_role` | `cluster_admin` | `cluster:monitor/main`, `cluster:monitor/health`, `cluster:monitor/state`, `cluster:monitor/nodes/info`, `cluster:monitor/nodes/stats`, `cluster:admin/settings/update` | `[]` | Полный доступ к информации и настройкам кластера (`GET /`, `_cluster/health`, `GET/PUT _cluster/settings`), но полностью отсутствует доступ к данным индексов (`403` на чтение и запись в `logs*`). |

> **Почему в `logs_writer_role` указаны `.ds-logs-*` и `indices:data/write/bulk`:**
> В OpenSearch data stream `logs` хранит данные во внутренних backing-индексах вида `.ds-logs-000001`, а однодокументная запись `POST /logs/_doc` на транспортном уровне проходит через `TransportBulkAction`. При этом `indices:data/write/bulk` не даёт никаких прав управления кластером или доступа к другим индексам — фактическая запись строго ограничивается `index_permissions` только для `logs` / `.ds-logs-*` (что подтверждается негативными тестами в Сценарии 1).

### 1.5. Идемпотентность Security REST API

Перед каждым `PUT` в `tasks/security.yml` выполняется `GET` (`changed_when: false`) с проверкой текущего состояния (существование объекта, сравнение `index_patterns`, `allowed_actions`, `cluster_permissions` и `users`). Запрос `PUT` вызывается только при отсутствии объекта или расхождении конфигурации — благодаря этому повторный запуск роли (`molecule idempotence`) проходит с **`changed=0`**.

---

## Часть 2. Автоматическое тестирование в Molecule

### 2.1. Конфигурация стенда

Файлы сценария находятся в [`lab1/roles/opensearch/molecule/default/`](../lab1/roles/opensearch/molecule/default/):

- [`molecule.yml`](../lab1/roles/opensearch/molecule/default/molecule.yml) — драйвер `docker`, systemd-образ `geerlingguy/docker-ubuntu2404-ansible:latest` (`privileged: true`, `cgroupns_mode: host`, `/sys/fs/cgroup`), верификатор `ansible`.
- [`converge.yml`](../lab1/roles/opensearch/molecule/default/converge.yml) — применяет роль `opensearch` с включённым Security REST API (`opensearch_security_enabled: true`, `opensearch_heap_size: "512m"`, `opensearch_install_dashboards: false`) и расшифровывает секреты из `lab1/group_vars/opensearch/vault.yml`.
  - Для запуска OpenSearch 3.8 (OpenJDK 25 + `opensearch-agent.jar`) внутри Docker-контейнера с `cgroupns_mode: host` передана опция `opensearch_jvm_extra_options: ["-XX:-UseContainerSupport"]`, чтобы JVM корректно считывала доступную память хоста через `/proc/meminfo` без отказа доступа к cgroup-пути `/sys/fs/cgroup/docker/...`.
- [`verify.yml`](../lab1/roles/opensearch/molecule/default/verify.yml) — 38 автоматических проверок, реализующих все 4 сценария из задания.

### 2.2. Описание тестовых сценариев

- **Тестовый сценарий 0 (корректность работы сервиса, а не просто запуск процесса):**
  1. Проверка `systemd`: юнит `opensearch.service` находится в состоянии `running` и `enabled` (автозапуск после ребута).
  2. Проверка системных требований: `vm.max_map_count >= 262144`, наличие `/etc/opensearch/opensearch.yml`, `/etc/opensearch/jvm.options.d/heap.options`, `/etc/security/limits.d/99-opensearch.conf`.
  3. Проверка сетевого порта `9200` (`wait_for`).
  4. Проверка реальной защиты Security-плагином: неаутентифицированный `GET /` возвращает `401 Unauthorized`.
  5. Проверка версии (`3.8.0`), имени кластера (`iac-opensearch-cluster`) и состояния кластера (`status` ∈ `{green, yellow}`, `number_of_nodes == 1`, `timed_out == false`) под `admin`.
  6. Проверка существования и структуры шаблона индекса `logs-data-stream-template` (`index_patterns` содержит `logs`, секция `data_stream` присутствует).
  7. End-to-end smoke-test движка индексации и поиска: запись документа в отдельный индекс `other-test-index` под `admin` и успешный поиск его обратно (этот же индекс далее используется в Сценарии 2 для проверки запрета чтения чужих индексов).
- **Тестовый сценарий 1 (`logs_writer`):**
  - `POST /logs/_doc?refresh=wait_for` → `201 Created`, `result == "created"`.
  - `GET /logs/_search` → `403 Forbidden` (чтение запрещено).
  - `GET /_cluster/settings` → `403 Forbidden` (управление кластером запрещено).
  - `POST /other-test-index/_doc` → `403 Forbidden` (запись вне data stream `logs` запрещена).
- **Тестовый сценарий 2 (`logs_reader`):**
  - `GET /logs*/_search` → `200 OK`, в результатах найден именно документ `"molecule-scenario-1-log-entry"`, записанный в Сценарии 1.
  - `POST /logs/_doc` → `403 Forbidden` (запись запрещена).
  - `DELETE /_data_stream/logs` и `DELETE /logs` → `403 Forbidden` (удаление запрещено).
  - `GET /other-test-index/_search` → `403 Forbidden` (чтение индекса, не попадающего под `logs*`, запрещено).
- **Тестовый сценарий 3 (`cluster_admin`):**
  - `GET /_cluster/settings` → `200 OK`.
  - `PUT /_cluster/settings` (установка и последующий сброс transient-настройки) → `200 OK`.
  - `GET /_cluster/health` → `200 OK`, `status` ∈ `{green, yellow}`.
  - `GET /` → `200 OK`, `version.number == "3.8.0"`.
  - `GET /logs*/_search` → `403 Forbidden` (чтение данных индексов запрещено).
  - `POST /logs/_doc` → `403 Forbidden` (запись данных в индексы запрещена).

### 2.3. Команды запуска

```bash
# Создание виртуального окружения и установка Molecule
uv venv .venv
uv pip install --python .venv/bin/python "molecule>=24" "molecule-plugins[docker]" ansible docker

# Запуск полного цикла тестирования (destroy -> syntax -> create -> converge -> idempotence -> verify -> destroy)
source .venv/bin/activate
cd lab1/roles/opensearch
molecule test
```

*(Перед запуском необходимо поместить пароль от Ansible Vault в `lab1/.vault_pass` либо указать путь через `ANSIBLE_VAULT_PASSWORD_FILE`.)*

### 2.4. Результаты прогона `molecule test`

Окружение прогона: macOS 26.5.1 (Apple Silicon `arm64`), Docker Desktop 29.8.2 (`aarch64`, 4.3 ГБ RAM), `molecule 26.12.0`, `ansible-core 2.22.1`.

```text
INFO     [default > discovery] scenario test matrix: cleanup, destroy, syntax, create, converge, idempotence, verify, cleanup, destroy
INFO     [default > destroy] Executed: Successful
INFO     [default > syntax] Executed: Successful
INFO     [default > create] Executed: Successful

PLAY [Converge OpenSearch role with Security REST API] *************************
opensearch-molecule        : ok=24   changed=15   unreachable=0    failed=0    skipped=5    rescued=0    ignored=0
INFO     [default > converge] Executed: Successful

PLAY [Converge OpenSearch role with Security REST API] *************************
opensearch-molecule        : ok=19   changed=0    unreachable=0    failed=0    skipped=9    rescued=0    ignored=0
INFO     [default > idempotence] Executed: Successful

PLAY [Verify OpenSearch installation and Security RBAC (Scenarios 0-3)] ********
opensearch-molecule        : ok=38   changed=0    unreachable=0    failed=0    skipped=0    rescued=0    ignored=0
INFO     [default > verify] Executed: Successful

INFO     [default > destroy] Executed: Successful

SCENARIO RECAP
default                   : actions=9  successful=7  disabled=0  skipped=0  missing=2  failed=0
```

---

## Вывод

Роль `opensearch` расширена декларативной и идемпотентной настройкой безопасности через OpenSearch Security REST API (3 роли, 3 пользователя, role mappings, шаблон индекса для data stream `logs`) с шифрованием всех паролей в Ansible Vault. Полный цикл автоматического тестирования `molecule test` подтвердил корректность синтаксиса, полную идемпотентность (`changed=0`) и прохождение всех 38 проверок в тестовых сценариях 0–3 (`failed=0`).
