# Ansible Role: opensearch

Роль устанавливает и настраивает **OpenSearch** и **OpenSearch Dashboards** (по умолчанию версии `3.8.0`) в режиме `single-node` напрямую из официальных APT-репозиториев на целевой Linux-машине (Ubuntu/Debian).

## Требования

- Целевая ОС: Ubuntu 22.04/24.04 LTS или Debian 12 (поддерживаются `amd64` и `arm64`).
- Ansible `>= 2.15` с коллекцией `ansible.posix` (для модуля `ansible.posix.sysctl`).
- Права суперпользователя (`become: true`) и доступ в интернет к `artifacts.opensearch.org`.

## Параметры роли (`defaults/main.yml`)

| Переменная | Значение по умолчанию | Обоснование вынесения в параметры |
| :--- | :--- | :--- |
| `opensearch_version` | `"3.8.0"` | Позволяет фиксировать или обновлять версию OpenSearch без правки задач. |
| `opensearch_dashboards_version` | `"3.8.0"` | Позволяет управлять версией Dashboards синхронно с OpenSearch. |
| `opensearch_cluster_name` | `"iac-opensearch-cluster"` | Уникальное имя кластера, меняется под конкретное окружение (dev/stage/prod). |
| `opensearch_node_name` | `"{{ inventory_hostname }}"` | Имя узла по умолчанию привязано к хосту из inventory, но может быть переопределено. |
| `opensearch_discovery_type` | `"single-node"` | Режим обнаружения нод; по умолчанию одноузловый, может быть изменён при масштабировании. |
| `opensearch_network_host` | `"127.0.0.1"` | Сетевой интерфейс прослушивания. По умолчанию `127.0.0.1` для безопасности (доступ через SSH-туннель), при необходимости меняется на IP хоста или `0.0.0.0`. |
| `opensearch_http_port` | `9200` | HTTP-порт API OpenSearch; вынесен для избежания конфликтов портов и гибкой маршрутизации. |
| `opensearch_heap_size` | `"1g"` | Размер JVM heap (`-Xms`/`-Xmx`); критически зависит от объёма RAM целевой машины (~25–50% RAM). |
| `opensearch_security_enabled` | `false` | Переключатель Security-плагина; в базовом режиме отключён для HTTP-доступа, легко включается при переходе к RBAC/TLS (ЛР №2). |
| `opensearch_dashboards_host` | `"127.0.0.1"` | Интерфейс, на котором слушает OpenSearch Dashboards. |
| `opensearch_dashboards_port` | `5601` | Порт веб-интерфейса OpenSearch Dashboards. |
| `opensearch_api_retries` | `30` | Ограничение числа попыток проверки готовности OpenSearch API. |
| `opensearch_api_delay` | `5` | Пауза (в секундах) между попытками проверки готовности API. |

## Внутренние переменные (`vars/main.yml`)

В `vars/main.yml` вынесены параметры реализации роли, которые не должны свободно меняться пользователем: имена системных сервисов (`opensearch`, `opensearch-dashboards`), пути конфигурационных директорий (`/etc/opensearch`, `/etc/opensearch-dashboards`), список базовых APT-зависимостей, URL официальных APT-репозиториев и GPG-ключа, а также системное требование Lucene `vm.max_map_count = 262144`.

## Пример использования

```yaml
- name: Install and configure OpenSearch
  hosts: opensearch
  become: true
  roles:
    - role: opensearch
      vars:
        opensearch_heap_size: "1g"
```
