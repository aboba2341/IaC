# Лабораторная работа №1 — Ansible (OpenSearch & OpenSearch Dashboards 3.8)

## Цель работы

Разработать собственную Ansible-роль `opensearch` для установки и настройки **OpenSearch 3.8.0** и **OpenSearch Dashboards 3.8.0** в режиме `single-node` напрямую на целевую Linux-машину (без использования Docker/контейнеров), обеспечив параметризацию, шаблонизацию конфигов через Jinja2, корректную работу `handlers`, автозапуск после перезагрузки, проверку готовности через REST API и идемпотентность.

---

## 1. Используемое окружение

- **Управляющий узел (Control Node):** macOS 26.5.1 (Apple Silicon `arm64`), `ansible [core 2.22.1]` (пакет `ansible 15.1.0`, Python 3.15.3).
- **Целевой узел (Managed Node):** виртуальная машина на базе **Multipass** (`opensearch-lab`) под управлением нативного гипервизора Apple Virtualization:
  - ОС: **Ubuntu 24.04.5 LTS** (`Linux 6.8.0-147-generic aarch64`);
  - Ресурсы: `2 vCPU`, `3.5 GiB RAM`, `20 GiB disk`;
  - IP-адрес: `192.168.252.2`, доступ по SSH по ключу под пользователем `ubuntu` с правами `sudo` (`become: true`).

Команда создания целевой VM:

```bash
multipass launch 24.04 \
  --name opensearch-lab \
  --cpus 2 \
  --memory 3.5G \
  --disk 20G \
  --cloud-init multipass-cloud-init.yaml
```

---

## 2. Структура проекта и роли

```text
lab1/
├── README.md
├── ansible.cfg
├── inventory.ini
├── playbook.yml
├── media/
│   ├── dashboards-home.jpg
│   └── cluster-health.jpg
└── roles/
    └── opensearch/
        ├── README.md
        ├── defaults/
        │   └── main.yml
        ├── vars/
        │   └── main.yml
        ├── files/
        │   └── opensearch-limits.conf
        ├── templates/
        │   ├── opensearch.yml.j2
        │   ├── heap.options.j2
        │   └── opensearch_dashboards.yml.j2
        ├── tasks/
        │   ├── main.yml
        │   ├── system.yml
        │   ├── opensearch.yml
        │   ├── dashboards.yml
        │   └── verify.yml
        ├── handlers/
        │   └── main.yml
        ├── meta/
        │   └── main.yml
        └── tests/
            ├── inventory
            └── test.yml
```

### Назначение всех стандартных директорий роли

- **`defaults/main.yml`** — пользовательские параметры с минимальным приоритетом, которые можно переопределять из playbook, inventory или `-e` без правки задач и шаблонов.
- **`vars/main.yml`** — внутренние параметры реализации роли (имена systemd-сервисов, пути конфигураций, URL официальных APT-репозиториев и ключа подписи, базовые APT-зависимости, системный параметр `vm.max_map_count = 262144`).
- **`files/opensearch-limits.conf`** — статический файл PAM-лимитов (`nofile 65536`, `memlock unlimited`) для пользователя `opensearch`, копируемый модулем `ansible.builtin.copy` в `/etc/security/limits.d/99-opensearch.conf`.
- **`templates/`** — Jinja2-шаблоны конфигураций:
  - `opensearch.yml.j2` — основной конфиг узла OpenSearch;
  - `heap.options.j2` — drop-in файл размера JVM heap (`/etc/opensearch/jvm.options.d/heap.options`);
  - `opensearch_dashboards.yml.j2` — конфиг OpenSearch Dashboards (с согласованным режимом HTTP/HTTPS и Security-плагина).
- **`tasks/`** — задачи разбиты по логическим этапам и подключаются из `main.yml` через `import_tasks`:
  - `system.yml` — установка зависимостей (`ca-certificates`, `curl`, `gnupg`, `apt-transport-https`, `python3-debian`), настройка `vm.max_map_count` через `ansible.posix.sysctl`, копирование PAM-лимитов, подключение официальных APT-репозиториев через современный модуль `ansible.builtin.deb822_repository` и обновление кэша APT только при изменении репозиториев;
  - `opensearch.yml` — установка зафиксированной версии `opensearch={{ opensearch_version }}`, генерация конфигов из шаблонов, включение автозапуска и старт сервиса `opensearch`, применение отложенных handlers через `meta: flush_handlers`;
  - `dashboards.yml` — установка зафиксированной версии `opensearch-dashboards={{ opensearch_dashboards_version }}`, генерация конфига из шаблона, включение автозапуска и старт сервиса `opensearch-dashboards`;
  - `verify.yml` — проверка готовности кластера через REST API `GET /_cluster/health` с ограниченным числом попыток (`retries` / `delay`).
- **`handlers/main.yml`** — обработчики перезапуска `Restart OpenSearch` и `Restart OpenSearch Dashboards`.
- **`meta/main.yml`** — метаданные роли (поддерживаемые платформы Ubuntu/Debian, минимальная версия Ansible, теги).
- **`tests/`** — минимальный `inventory` и `test.yml` для локальной проверки синтаксиса и роли.
- **`README.md`** — документация самой роли.

---

## 3. Параметризация роли и обоснование выбора

| Переменная (`defaults/main.yml`) | Значение по умолчанию | Обоснование выбора |
| :--- | :--- | :--- |
| `opensearch_version` | `"3.8.0"` | Фиксация версии гарантирует воспроизводимость; позволяет обновить версию без редактирования задач. |
| `opensearch_dashboards_version` | `"3.8.0"` | Синхронное управление версией Dashboards независимо от хардкода в тасках. |
| `opensearch_cluster_name` | `"iac-opensearch-cluster"` | Идентификатор кластера зависит от среды (`dev`/`stage`/`prod`). |
| `opensearch_node_name` | `"{{ inventory_hostname }}"` | Автоматически берёт имя хоста из inventory, но может быть переопределено вручную. |
| `opensearch_discovery_type` | `"single-node"` | По умолчанию одноузловой режим по ТЗ, при расширении до кластера меняется параметром. |
| `opensearch_network_host` | `"127.0.0.1"` | По умолчанию сервис слушает loopback (безопасный доступ через SSH-туннель); при необходимости переопределяется на IP хоста или `0.0.0.0`. |
| `opensearch_http_port` | `9200` | Порт HTTP API OpenSearch; вынесен для гибкой сетевой настройки. |
| `opensearch_heap_size` | `"1g"` | Размер JVM heap (`-Xms`/`-Xmx`) напрямую зависит от объёма RAM конкретной машины (~25–50% ОЗУ). |
| `opensearch_security_enabled` | `false` | Единый флаг для OpenSearch и Dashboards: в ЛР №1 по умолчанию отключён для HTTP-доступа, при переходе к ЛР №2 (RBAC/TLS) переключается в `true`. |
| `opensearch_dashboards_host` | `"127.0.0.1"` | Интерфейс прослушивания веб-интерфейса Dashboards. |
| `opensearch_dashboards_port` | `5601` | Порт веб-интерфейса Dashboards. |
| `opensearch_api_retries` | `30` | Ограничение количества попыток проверки готовности OpenSearch API. |
| `opensearch_api_delay` | `5` | Интервал (в секундах) между попытками проверки API. |

### Почему не возникает лишних перезапусков (логика `handlers`)

1. При **первичной установке** на чистую машину сначала рендерятся конфигурационные файлы (`opensearch.yml`, `heap.options`), а затем задача `Enable and start OpenSearch service` (`state: started`) запускает сервис **уже с готовыми конфигами** и регистрирует `opensearch_service_start`. В `handlers/main.yml` добавлено условие:
   ```yaml
   when: not (opensearch_service_start is defined and opensearch_service_start.changed)
   ```
   Поэтому на первом запуске `Restart OpenSearch` пропускается (`skipping`) — сервис стартует ровно один раз без лишнего рестарта.
2. Если в рамках одного прогона изменились сразу несколько шаблонов (например, и `opensearch.yml`, и `heap.options`), Ansible объединяет одинаковые уведомления `notify: Restart OpenSearch`, выполняя **ровно один** перезапуск в точке `meta: flush_handlers`.
3. При **повторном запуске** без изменений конфигов уведомления не формируются, и перезапуск не выполняется.

---

## 4. Команды запуска и результаты выполнения

### Проверка подключения по SSH через Ansible

```bash
cd lab1
ansible opensearch -m ping
```

Вывод:

```text
opensearch-node-1 | SUCCESS => {
    "ansible_facts": {
        "discovered_interpreter_python": "/usr/bin/python3.12"
    },
    "changed": false,
    "ping": "pong"
}
```

### Первый запуск плейбука (чистая VM)

```bash
ansible-playbook playbook.yml
```

Вывод:

```text
PLAY [Install and configure OpenSearch and OpenSearch Dashboards] **************

TASK [Gathering Facts] *********************************************************
ok: [opensearch-node-1]

TASK [opensearch : Install prerequisite packages] ******************************
changed: [opensearch-node-1]

TASK [opensearch : Configure vm.max_map_count for OpenSearch] ******************
changed: [opensearch-node-1]

TASK [opensearch : Configure PAM resource limits for opensearch user] **********
changed: [opensearch-node-1]

TASK [opensearch : Add OpenSearch APT repository] ******************************
changed: [opensearch-node-1]

TASK [opensearch : Add OpenSearch Dashboards APT repository] *******************
changed: [opensearch-node-1]

TASK [opensearch : Refresh APT cache after repository changes] *****************
changed: [opensearch-node-1]

TASK [opensearch : Install OpenSearch package] *********************************
changed: [opensearch-node-1]

TASK [opensearch : Deploy OpenSearch main configuration] ***********************
changed: [opensearch-node-1]

TASK [opensearch : Ensure JVM options drop-in directory exists] ****************
changed: [opensearch-node-1]

TASK [opensearch : Deploy OpenSearch JVM heap options] *************************
changed: [opensearch-node-1]

TASK [opensearch : Enable and start OpenSearch service] ************************
changed: [opensearch-node-1]

TASK [opensearch : Flush handlers to apply OpenSearch config changes before API check] ***

RUNNING HANDLER [opensearch : Restart OpenSearch] ******************************
skipping: [opensearch-node-1]

TASK [opensearch : Install OpenSearch Dashboards package] **********************
changed: [opensearch-node-1]

TASK [opensearch : Deploy OpenSearch Dashboards configuration] *****************
changed: [opensearch-node-1]

TASK [opensearch : Enable and start OpenSearch Dashboards service] *************
changed: [opensearch-node-1]

TASK [opensearch : Flush handlers for OpenSearch Dashboards] *******************

RUNNING HANDLER [opensearch : Restart OpenSearch Dashboards] *******************
skipping: [opensearch-node-1]

TASK [opensearch : Wait for OpenSearch cluster health API to respond] **********
ok: [opensearch-node-1]

TASK [opensearch : Display OpenSearch cluster health summary] ******************
ok: [opensearch-node-1] => {
    "msg": "Cluster 'iac-opensearch-cluster' is ready with status 'green' (nodes: 1)"
}

PLAY RECAP *********************************************************************
opensearch-node-1          : ok=17   changed=14   unreachable=0    failed=0    skipped=2    rescued=0    ignored=0
```

### Повторный запуск (проверка идемпотентности)

```bash
ansible-playbook playbook.yml
```

Вывод (`changed=0` — ни одна задача не внесла лишних изменений и не перезапустила сервисы):

```text
PLAY [Install and configure OpenSearch and OpenSearch Dashboards] **************

TASK [Gathering Facts] *********************************************************
ok: [opensearch-node-1]

TASK [opensearch : Install prerequisite packages] ******************************
ok: [opensearch-node-1]

TASK [opensearch : Configure vm.max_map_count for OpenSearch] ******************
ok: [opensearch-node-1]

TASK [opensearch : Configure PAM resource limits for opensearch user] **********
ok: [opensearch-node-1]

TASK [opensearch : Add OpenSearch APT repository] ******************************
ok: [opensearch-node-1]

TASK [opensearch : Add OpenSearch Dashboards APT repository] *******************
ok: [opensearch-node-1]

TASK [opensearch : Refresh APT cache after repository changes] *****************
skipping: [opensearch-node-1]

TASK [opensearch : Install OpenSearch package] *********************************
ok: [opensearch-node-1]

TASK [opensearch : Deploy OpenSearch main configuration] ***********************
ok: [opensearch-node-1]

TASK [opensearch : Ensure JVM options drop-in directory exists] ****************
ok: [opensearch-node-1]

TASK [opensearch : Deploy OpenSearch JVM heap options] *************************
ok: [opensearch-node-1]

TASK [opensearch : Enable and start OpenSearch service] ************************
ok: [opensearch-node-1]

TASK [opensearch : Flush handlers to apply OpenSearch config changes before API check] ***

TASK [opensearch : Install OpenSearch Dashboards package] **********************
ok: [opensearch-node-1]

TASK [opensearch : Deploy OpenSearch Dashboards configuration] *****************
ok: [opensearch-node-1]

TASK [opensearch : Enable and start OpenSearch Dashboards service] *************
ok: [opensearch-node-1]

TASK [opensearch : Flush handlers for OpenSearch Dashboards] *******************

TASK [opensearch : Wait for OpenSearch cluster health API to respond] **********
ok: [opensearch-node-1]

TASK [opensearch : Display OpenSearch cluster health summary] ******************
ok: [opensearch-node-1] => {
    "msg": "Cluster 'iac-opensearch-cluster' is ready with status 'green' (nodes: 1)"
}

PLAY RECAP *********************************************************************
opensearch-node-1          : ok=16   changed=0    unreachable=0    failed=0    skipped=1    rescued=0    ignored=0
```

### Проверка автоматического применения изменений через `handlers`

При изменении параметра без редактирования роли (`-e opensearch_heap_size=1280m`) обновляется только шаблон `heap.options` и перезапускается только `opensearch` (`opensearch-dashboards` не перезапускается):

```bash
ansible-playbook playbook.yml -e opensearch_heap_size=1280m
```

Фрагмент вывода:

```text
TASK [opensearch : Deploy OpenSearch JVM heap options] *************************
changed: [opensearch-node-1]

TASK [opensearch : Enable and start OpenSearch service] ************************
ok: [opensearch-node-1]

TASK [opensearch : Flush handlers to apply OpenSearch config changes before API check] ***

RUNNING HANDLER [opensearch : Restart OpenSearch] ******************************
changed: [opensearch-node-1]
...
PLAY RECAP *********************************************************************
opensearch-node-1          : ok=17   changed=2    unreachable=0    failed=0    skipped=1    rescued=0    ignored=0
```

После теста значение возвращено к `1g` стандартным запуском `ansible-playbook playbook.yml`.

---

## 5. Проверка работоспособности OpenSearch и Dashboards

### Проверка `GET /` и `GET /_cluster/health`

```bash
curl -s http://127.0.0.1:9200/
```

```json
{
  "name" : "opensearch-node-1",
  "cluster_name" : "iac-opensearch-cluster",
  "cluster_uuid" : "kdtwvRkHTGq_c8Yd_unQ1A",
  "version" : {
    "distribution" : "opensearch",
    "number" : "3.8.0",
    "build_type" : "deb",
    "build_hash" : "e5a3c5691be87af6c12dbe3e158c59c04ee72973",
    "build_date" : "2026-08-01T18:47:24.736284252Z",
    "build_snapshot" : false,
    "lucene_version" : "10.5.0",
    "minimum_wire_compatibility_version" : "2.19.0",
    "minimum_index_compatibility_version" : "2.0.0"
  },
  "tagline" : "The OpenSearch Project: https://opensearch.org/"
}
```

```bash
curl -s http://127.0.0.1:9200/_cluster/health?pretty
```

```json
{
  "cluster_name" : "iac-opensearch-cluster",
  "status" : "green",
  "timed_out" : false,
  "number_of_nodes" : 1,
  "number_of_data_nodes" : 1,
  "discovered_master" : true,
  "discovered_cluster_manager" : true,
  "active_primary_shards" : 4,
  "active_shards" : 4,
  "relocating_shards" : 0,
  "initializing_shards" : 0,
  "unassigned_shards" : 0,
  "delayed_unassigned_shards" : 0,
  "number_of_pending_tasks" : 0,
  "number_of_in_flight_fetch" : 0,
  "task_max_waiting_in_queue_millis" : 0,
  "active_shards_percent_as_number" : 100.0
}
```

### Проверка автозапуска после перезагрузки VM

```bash
multipass restart opensearch-lab
ssh ubuntu@192.168.252.2 "systemctl is-enabled opensearch opensearch-dashboards && systemctl is-active opensearch opensearch-dashboards"
```

```text
enabled
enabled
active
active
```

После перезагрузки оба сервиса стартуют автоматически, `GET /_cluster/health` возвращает `"status": "green"`, а OpenSearch Dashboards отвечает `HTTP 200` на `/api/status`.

### Проверка OpenSearch Dashboards (через SSH-туннель)

```bash
ssh -N -L 5601:127.0.0.1:5601 -L 9200:127.0.0.1:9200 ubuntu@192.168.252.2
```

Главная страница **OpenSearch Dashboards 3.8** (`http://localhost:5601/app/home#/`):

![OpenSearch Dashboards Home](media/dashboards-home.jpg)

Результат выполнения `GET _cluster/health` в консоли **Dev Tools** внутри OpenSearch Dashboards:

![GET _cluster/health in Dev Tools](media/cluster-health.jpg)

---

## Вывод

Разработана воспроизводимая, параметризованная и полностью идемпотентная Ansible-роль `opensearch` с использованием всех стандартных директорий роли по назначению. Выполнены установка и настройка OpenSearch 3.8.0 и OpenSearch Dashboards 3.8.0 на Ubuntu 24.04 LTS в режиме `single-node`, подтверждены идемпотентность (`changed=0` при повторном прогоне), корректная работа `handlers` без лишних перезапусков, автозапуск после перезагрузки машины и доступность кластера через REST API (`status: green`) и веб-интерфейс Dashboards.
