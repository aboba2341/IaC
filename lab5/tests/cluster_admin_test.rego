package opensearch.roles.cluster_admin_test

import data.opensearch.roles.cluster_admin
import rego.v1

# Корректный вариант 1: роль администратора кластера из ЛР №2
test_cluster_admin_valid_lab2_role if {
	role := {
		"cluster_permissions": [
			"cluster:monitor/main",
			"cluster:monitor/health",
			"cluster:monitor/state",
			"cluster:monitor/nodes/info",
			"cluster:monitor/nodes/stats",
			"cluster:admin/settings/update",
		],
		"index_permissions": [],
		"tenant_permissions": [],
	}
	cluster_admin.allow with input as role
	count(cluster_admin.violations) == 0 with input as role
	cluster_admin.decision.allow with input as role
}

# Корректный вариант 2: компактный набор прав (monitor/* + settings/update)
test_cluster_admin_valid_compact_role if {
	role := {
		"cluster_permissions": [
			"cluster:monitor/*",
			"cluster:admin/settings/update",
		],
		"index_permissions": [],
		"tenant_permissions": [],
	}
	cluster_admin.allow with input as role
}

# Нарушение: у администратора кластера есть доступ к данным индексов
test_cluster_admin_deny_index_access if {
	role := {
		"cluster_permissions": [
			"cluster:monitor/health",
			"cluster:admin/settings/update",
		],
		"index_permissions": [{
			"index_patterns": ["logs*"],
			"allowed_actions": ["indices:data/read/*"],
		}],
		"tenant_permissions": [],
	}
	not cluster_admin.allow with input as role
	some v in cluster_admin.violations with input as role
	contains(v, "index_permissions must be empty")
}

# Нарушение: отсутствуют права на настройку параметров кластера
test_cluster_admin_deny_missing_settings_permission if {
	role := {
		"cluster_permissions": [
			"cluster:monitor/main",
			"cluster:monitor/health",
			"cluster:monitor/state",
		],
		"index_permissions": [],
		"tenant_permissions": [],
	}
	not cluster_admin.allow with input as role
	some v in cluster_admin.violations with input as role
	contains(v, "missing cluster settings permission")
}

# Нарушение: отсутствуют права на получение информации о кластере
test_cluster_admin_deny_missing_info_permission if {
	role := {
		"cluster_permissions": ["cluster:admin/settings/update"],
		"index_permissions": [],
		"tenant_permissions": [],
	}
	not cluster_admin.allow with input as role
	some v in cluster_admin.violations with input as role
	contains(v, "missing cluster info permission")
}

# Нарушение: слишком широкие права кластера (wildcard * / cluster_all)
test_cluster_admin_deny_wildcard_cluster_permission if {
	role := {
		"cluster_permissions": [
			"cluster:monitor/health",
			"cluster:admin/settings/update",
			"*",
		],
		"index_permissions": [],
		"tenant_permissions": [],
	}
	not cluster_admin.allow with input as role
	some v in cluster_admin.violations with input as role
	contains(v, "forbidden cluster_permission")
}

# Нарушение: попытка выдать права на данные индексов через cluster_permissions
test_cluster_admin_deny_index_action_in_cluster_permissions if {
	role := {
		"cluster_permissions": [
			"cluster:monitor/health",
			"cluster:admin/settings/update",
			"indices:data/read/*",
		],
		"index_permissions": [],
		"tenant_permissions": [],
	}
	not cluster_admin.allow with input as role
	some v in cluster_admin.violations with input as role
	contains(v, "forbidden cluster_permission")
}

# Нарушение: пустой список cluster_permissions
test_cluster_admin_deny_empty_cluster_permissions if {
	role := {
		"cluster_permissions": [],
		"index_permissions": [],
		"tenant_permissions": [],
	}
	not cluster_admin.allow with input as role
	some v in cluster_admin.violations with input as role
	contains(v, "cluster_permissions must not be empty")
}

# Нарушение: непустые tenant_permissions
test_cluster_admin_deny_tenant_permissions if {
	role := {
		"cluster_permissions": [
			"cluster:monitor/health",
			"cluster:admin/settings/update",
		],
		"index_permissions": [],
		"tenant_permissions": [{
			"tenant_patterns": ["global_tenant"],
			"allowed_actions": ["kibana_all_write"],
		}],
	}
	not cluster_admin.allow with input as role
	some v in cluster_admin.violations with input as role
	contains(v, "tenant_permissions must be empty")
}
