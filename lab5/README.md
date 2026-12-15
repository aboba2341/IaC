# Лабораторная работа №5 — Open Policy Agent (OPA) и Rego для проверки ролей безопасности OpenSearch

Набор политик на языке **Rego (v1)** для проверки определений ролей безопасности **OpenSearch Security API** с использованием OpenSearch-данных в OPA (`data`) и самостоятельным развёртыванием сервера OPA.

Политики совместимы с RBAC-моделью, реализованной в [Лабораторной работе №2](../lab2/README.md) (`logs_writer_role`, `logs_reader_role`, `cluster_admin_role` для OpenSearch 3.8).

---

## 1. Выбор и обоснование способа развёртывания OPA

OPA развёрнут как отдельный сервис через **Docker Compose** (`docker-compose.yml`) на базе официального образа `openpolicyagent/opa:1.23.2` (Rego v1).

**Почему выбран именно Docker Compose:**

| Критерий | Docker Compose (`openpolicyagent/opa:1.23.2`) | Локальный бинарник / systemd | Kubernetes |
|---|---|---|---|
| Воспроизводимость | Полная: фиксированная версия образа, единая команда `docker compose up -d` на macOS и Linux | Зависит от ОС, архитектуры и ручной установки | Избыточно для локальной проверки политик |
| Декларативность (IaC) | Конфигурация запуска, порты, тома и healthcheck хранятся в Git | Требует отдельных unit-файлов / плейбуков | Требует кластера (kind/k3s/minikube) |
| Потребление ресурсов | ~30–50 МБ RAM, старт < 1 с | Минимальное | Сотни МБ – несколько ГБ RAM |
| Эксплуатация | Встроенный `--watch` (автоперезагрузка политик и `data`), REST API на `:8181`, нативный `healthcheck` через `/opa eval` без установки `curl`/`wget` в distroless-образ | Ручной reload / настройка мониторинга | Высокий порог входа для демонстрации |

---

## 2. Структура проекта

```text
lab5/
├── docker-compose.yml                 # Развёртывание OPA-сервера (:8181) с --watch и healthcheck
├── data/
│   ├── opensearch.json                # Справочник прав и ограничений OpenSearch (data.opensearch_spec)
│   └── roles.json                     # Выгрузка ролей в формате OpenSearch Security API (data.opensearch_roles)
├── policies/
│   ├── writer.rego                    # Политика для роли записи (data stream logs)
│   ├── reader.rego                    # Политика для роли чтения (индексы logs*)
│   ├── cluster_admin.rego             # Политика для роли администратора кластера
│   └── main.rego                      # Единая точка входа: check (по input) и audit (по data.opensearch_roles)
├── tests/
│   ├── writer_test.rego               # 11 юнит-тестов роли записи (валидные и нарушающие кейсы)
│   ├── reader_test.rego               # 10 юнит-тестов роли чтения (валидные и нарушающие кейсы)
│   ├── cluster_admin_test.rego        # 9 юнит-тестов роли администратора кластера
│   └── main_test.rego                 # 5 юнит-тестов маршрутизатора check и аудита data.opensearch_roles
├── examples/
│   ├── writer-valid.json              # Минимальный валидный input для роли записи
│   ├── writer-invalid.json            # Невалидный input (чтение + права кластера + *)
│   ├── reader-valid.json              # Минимальный валидный input для роли чтения
│   ├── reader-invalid.json            # Невалидный input (запись, удаление, чужой индекс, кластер)
│   ├── cluster-admin-valid.json       # Минимальный валидный input для администратора кластера
│   └── cluster-admin-invalid.json     # Невалидный input (доступ к данным logs* и нет settings/update)
├── scripts/
│   └── sync_opensearch_roles.sh       # Загрузка ролей из живого OpenSearch API в OPA Data API + аудит
└── README.md
```

---

## 3. Использование OpenSearch в качестве `data`

В OPA данные отделены от логики политик и разделены на два независимых пространства имён:

1. **`data.opensearch_spec`** (`data/opensearch.json`) — модель безопасности OpenSearch 3.8:
   - целевой data stream `logs` и допустимые шаблоны записи (`["logs", ".ds-logs-*"]`) и чтения (`["logs*"]`);
   - допустимые и обязательные действия для каждой из трёх ролей (`writer`, `reader`, `cluster_admin`);
   - соответствие имён ролей OpenSearch их типам (`role_mapping`).
2. **`data.opensearch_roles`** (`data/roles.json` или динамическая загрузка через `PUT /v1/data/opensearch_roles`) — определения ролей в точном JSON-формате ответа OpenSearch Security REST API (`GET /_plugins/_security/api/roles`).

Для интеграции с живым кластером OpenSearch (например, развёрнутым в ЛР №1–2) предусмотрен скрипт [`scripts/sync_opensearch_roles.sh`](scripts/sync_opensearch_roles.sh), который забирает роли из `/_plugins/_security/api/roles`, загружает их в OPA через `PUT /v1/data/opensearch_roles` и сразу запускает аудит `/v1/data/opensearch/roles/audit`.

---

## 4. Описание политик Rego

Каждая политика предоставляет правила `allow` (`true`/`false`), `violations` (множество понятных сообщений о нарушениях) и `decision` (`{"allow": ..., "violations": [...]}`).

### 4.1. Роль записи (`policies/writer.rego` — `package opensearch.roles.writer`)
Проверяет требования:
- `index_permissions` не пуст, каждый блок содержит `index_patterns` и `allowed_actions`;
- в `index_patterns` присутствует data stream `logs`, а все шаблоны строго ограничены `["logs", ".ds-logs-*"]` (шаблоны `*`, `logs*`, сторонние индексы запрещены);
- все `allowed_actions` относятся только к разрешённым операциям записи/автоконфигурации data stream и содержат минимум одно действие записи (`indices:data/write/index`, `indices:data/write/bulk*`, `write`);
- **запрещены** любые права на чтение (`indices:data/read/*`, `search`, `read`, `get`), удаление (`delete`) и wildcard-действия (`*`, `indices:*`);
- **запрещены** права управления и мониторинга кластера в `cluster_permissions` (допускается либо пустой список `[]`, либо только техническое transport-разрешение `indices:data/write/bulk`, необходимое OpenSearch для bulk-записи в data stream и не дающее прав чтения/управления кластером);
- `tenant_permissions` должен быть пуст.

### 4.2. Роль чтения (`policies/reader.rego` — `package opensearch.roles.reader`)
Проверяет требования:
- `index_permissions` не пуст, каждый блок содержит `index_patterns` и `allowed_actions`;
- все `index_patterns` ограничены `logs*` (доступ к `*`, `other-index` и другим индексам запрещён);
- все `allowed_actions` относятся строго к операциям чтения (`indices:data/read/*`, `search`, `get` и т.д.) и содержат минимум одно действие чтения;
- **запрещены** запись, удаление, административные и wildcard-действия;
- `cluster_permissions` и `tenant_permissions` должны быть пустыми.

### 4.3. Роль администратора кластера (`policies/cluster_admin.rego` — `package opensearch.roles.cluster_admin`)
Проверяет требования:
- `cluster_permissions` не пуст;
- присутствуют права на **получение информации о кластере** (`cluster:monitor/main`, `cluster:monitor/health`, `cluster:monitor/state`, `cluster:monitor/*` и т.д.);
- присутствуют права на **настройку параметров кластера** (`cluster:admin/settings/update`, `cluster:admin/settings/*`);
- все перечисленные права находятся в белом списке (запрещены wildcard `*`, `cluster_all`, а также индексные права внутри `cluster_permissions`);
- `index_permissions` и `tenant_permissions` **строго пустые** (доступа к данным индексов нет).

### 4.4. Единая точка входа (`policies/main.rego` — `package opensearch.roles`)
- `check` — проверка произвольной роли из `input` вида `{"role_type": "writer|reader|cluster_admin", "role": {...}}`;
- `audit` — аудит всех ролей из `data.opensearch_roles` с итоговым флагом `all_compliant` и разбором нарушений по каждой роли (включая обнаружение отсутствующих ролей).

---

## 5. Запуск OPA и проверка

Все команды выполняются из директории `lab5/`:

```bash
cd lab5
```

### 5.1. Запуск сервера OPA

```bash
docker compose up -d
docker compose ps
curl -s http://127.0.0.1:8181/health
```

Фактический результат запуска:

```text
NAME           IMAGE                        COMMAND                  SERVICE   CREATED         STATUS                   PORTS
iac-lab5-opa   openpolicyagent/opa:1.23.2   "/opa run --server -…"   opa       5 seconds ago   Up 5 seconds (healthy)   0.0.0.0:8181->8181/tcp, [::]:8181->8181/tcp
```

### 5.2. Статическая проверка, форматирование и юнит-тесты Rego

```bash
# Строгая проверка синтаксиса и типов Rego v1
docker run --rm -v "$PWD:/work:ro" openpolicyagent/opa:1.23.2 check --strict /work/policies /work/tests

# Проверка форматирования Rego
docker run --rm -v "$PWD:/work:ro" openpolicyagent/opa:1.23.2 fmt --list /work/policies /work/tests

# Запуск всех 35 юнит-тестов с подробным выводом
docker run --rm -v "$PWD:/work:ro" openpolicyagent/opa:1.23.2 test -v /work/policies /work/data /work/tests
```

Фактический результат:
- `opa check --strict` — **0 ошибок**;
- `opa fmt --list` — **0 замечаний**;
- `opa test -v` — **PASS: 35/35**;
- покрытие политик (`opa test --coverage`): **100%** по всем 4 файлам (`writer.rego`, `reader.rego`, `cluster_admin.rego`, `main.rego`).

```text
--------------------------------------------------------------------------------
PASS: 35/35
Total coverage: 100 %
  /work/policies/cluster_admin.rego: 100%
  /work/policies/main.rego: 100%
  /work/policies/reader.rego: 100%
  /work/policies/writer.rego: 100%
```

### 5.3. Демонстрация проверки через REST API OPA (минимальные входные данные)

#### Роль записи — валидный и невалидный примеры

```bash
# Валидная роль записи
curl -s -X POST http://127.0.0.1:8181/v1/data/opensearch/roles/writer/decision \
  -H "Content-Type: application/json" \
  -d "{\"input\": $(cat examples/writer-valid.json)}" | python3 -m json.tool

# Невалидная роль записи (чтение + права кластера + *)
curl -s -X POST http://127.0.0.1:8181/v1/data/opensearch/roles/writer/decision \
  -H "Content-Type: application/json" \
  -d "{\"input\": $(cat examples/writer-invalid.json)}" | python3 -m json.tool
```

Ответы OPA:

```json
{
    "result": {
        "allow": true,
        "violations": []
    }
}
```

```json
{
    "result": {
        "allow": false,
        "violations": [
            "forbidden cluster_permission \"cluster:admin/settings/update\": writer role must not have cluster management, monitoring, or read permissions",
            "forbidden cluster_permission \"cluster:monitor/health\": writer role must not have cluster management, monitoring, or read permissions",
            "forbidden index_pattern \"*\": writer role may only write to data stream \"logs\" ([\"logs\", \".ds-logs-*\"])",
            "forbidden read action \"indices:data/read/search\": writer role must not have read permissions"
        ]
    }
}
```

#### Роль чтения — валидный и невалидный примеры

```bash
# Валидная роль чтения
curl -s -X POST http://127.0.0.1:8181/v1/data/opensearch/roles/reader/decision \
  -H "Content-Type: application/json" \
  -d "{\"input\": $(cat examples/reader-valid.json)}" | python3 -m json.tool

# Невалидная роль чтения (запись, удаление, чужой индекс, права кластера)
curl -s -X POST http://127.0.0.1:8181/v1/data/opensearch/roles/reader/decision \
  -H "Content-Type: application/json" \
  -d "{\"input\": $(cat examples/reader-invalid.json)}" | python3 -m json.tool
```

Ответы OPA:

```json
{
    "result": {
        "allow": true,
        "violations": []
    }
}
```

```json
{
    "result": {
        "allow": false,
        "violations": [
            "forbidden cluster_permission \"cluster:monitor/health\": reader role must not have cluster permissions",
            "forbidden index_pattern \"other-index\": reader role may only read indices matching [\"logs*\"]",
            "forbidden write/admin action \"indices:admin/delete\": reader role must only have read permissions",
            "forbidden write/admin action \"indices:data/write/index\": reader role must only have read permissions"
        ]
    }
}
```

#### Роль администратора кластера — валидный и невалидный примеры

```bash
# Валидная роль администратора кластера
curl -s -X POST http://127.0.0.1:8181/v1/data/opensearch/roles/cluster_admin/decision \
  -H "Content-Type: application/json" \
  -d "{\"input\": $(cat examples/cluster-admin-valid.json)}" | python3 -m json.tool

# Невалидная роль администратора (доступ к данным logs* и отсутствие settings/update)
curl -s -X POST http://127.0.0.1:8181/v1/data/opensearch/roles/cluster_admin/decision \
  -H "Content-Type: application/json" \
  -d "{\"input\": $(cat examples/cluster-admin-invalid.json)}" | python3 -m json.tool
```

Ответы OPA:

```json
{
    "result": {
        "allow": true,
        "violations": []
    }
}
```

```json
{
    "result": {
        "allow": false,
        "violations": [
            "index_permissions must be empty: cluster admin role must not have access to index data",
            "missing cluster settings permission: cluster admin must grant at least one of [\"cluster:admin/settings/update\", \"cluster:admin/settings/*\"]"
        ]
    }
}
```

### 5.4. Аудит ролей из `data.opensearch_roles` и обнаружение дрейфа конфигурации

```bash
# Аудит эталонных ролей, загруженных из data/roles.json
curl -s http://127.0.0.1:8181/v1/data/opensearch/roles/audit | python3 -m json.tool
```

```json
{
    "result": {
        "all_compliant": true,
        "roles": {
            "cluster_admin_role": {
                "allow": true,
                "role_type": "cluster_admin",
                "violations": []
            },
            "logs_reader_role": {
                "allow": true,
                "role_type": "reader",
                "violations": []
            },
            "logs_writer_role": {
                "allow": true,
                "role_type": "writer",
                "violations": []
            }
        }
    }
}
```

Имитация дрейфа роли в OpenSearch (обновление `data.opensearch_roles` через OPA Data API):

```bash
curl -s -X PUT http://127.0.0.1:8181/v1/data/opensearch_roles/logs_reader_role \
  -H "Content-Type: application/json" \
  -d @examples/reader-invalid.json

curl -s http://127.0.0.1:8181/v1/data/opensearch/roles/audit | python3 -m json.tool
```

OPA мгновенно фиксирует нарушение (`all_compliant: false`) и перечисляет все несоответствия по `logs_reader_role`.

### 5.5. Остановка сервиса

```bash
docker compose down
```
