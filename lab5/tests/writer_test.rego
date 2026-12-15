package opensearch.roles.writer_test

import data.opensearch.roles.writer
import rego.v1

# Корректный вариант 1: роль записи из ЛР №2 (data stream logs + backing indices .ds-logs-*)
test_writer_valid_lab2_role if {
	role := {
		"cluster_permissions": ["indices:data/write/bulk"],
		"index_permissions": [{
			"index_patterns": ["logs", ".ds-logs-*"],
			"allowed_actions": [
				"indices:admin/auto_configure",
				"indices:admin/create",
				"indices:admin/data_stream/create",
				"indices:admin/mapping/put",
				"indices:data/write/index",
				"indices:data/write/bulk*",
			],
		}],
		"tenant_permissions": [],
	}
	writer.allow with input as role
	count(writer.violations) == 0 with input as role
	writer.decision.allow with input as role
}

# Корректный вариант 2: минимальная роль записи в data stream logs без cluster_permissions
test_writer_valid_minimal_role if {
	role := {
		"cluster_permissions": [],
		"index_permissions": [{
			"index_patterns": ["logs"],
			"allowed_actions": ["indices:data/write/index"],
		}],
		"tenant_permissions": [],
	}
	writer.allow with input as role
}

# Нарушение: выданы права на чтение (search / indices:data/read/*)
test_writer_deny_read_permission if {
	role := {
		"cluster_permissions": [],
		"index_permissions": [{
			"index_patterns": ["logs"],
			"allowed_actions": [
				"indices:data/write/index",
				"indices:data/read/search",
			],
		}],
		"tenant_permissions": [],
	}
	not writer.allow with input as role
	some v in writer.violations with input as role
	contains(v, "forbidden read action")
}

# Нарушение: выданы права на управление/мониторинг кластера
test_writer_deny_cluster_management if {
	role := {
		"cluster_permissions": [
			"cluster:monitor/health",
			"cluster:admin/settings/update",
		],
		"index_permissions": [{
			"index_patterns": ["logs"],
			"allowed_actions": ["indices:data/write/index"],
		}],
		"tenant_permissions": [],
	}
	not writer.allow with input as role
	some v in writer.violations with input as role
	contains(v, "forbidden cluster_permission")
}

# Нарушение: слишком широкий шаблон индекса (logs* или *) вместо data stream logs
test_writer_deny_broad_index_pattern if {
	role := {
		"cluster_permissions": [],
		"index_permissions": [{
			"index_patterns": ["logs", "logs*", "*"],
			"allowed_actions": ["indices:data/write/index"],
		}],
		"tenant_permissions": [],
	}
	not writer.allow with input as role
	some v in writer.violations with input as role
	contains(v, "forbidden index_pattern")
}

# Нарушение: запись в сторонний индекс вместо data stream logs
test_writer_deny_other_index if {
	role := {
		"cluster_permissions": [],
		"index_permissions": [{
			"index_patterns": ["metrics"],
			"allowed_actions": ["indices:data/write/index"],
		}],
		"tenant_permissions": [],
	}
	not writer.allow with input as role
	some v in writer.violations with input as role
	contains(v, "forbidden index_pattern")
}

# Нарушение: выданы права на удаление или wildcard-действия
test_writer_deny_delete_and_wildcard_actions if {
	role := {
		"cluster_permissions": [],
		"index_permissions": [{
			"index_patterns": ["logs"],
			"allowed_actions": [
				"indices:data/write/index",
				"indices:data/write/delete",
				"indices:*",
			],
		}],
		"tenant_permissions": [],
	}
	not writer.allow with input as role
	count(writer.violations) >= 2 with input as role
}

# Нарушение: нет фактического права записи (только создание индекса)
test_writer_deny_missing_write_action if {
	role := {
		"cluster_permissions": [],
		"index_permissions": [{
			"index_patterns": ["logs"],
			"allowed_actions": ["indices:admin/create"],
		}],
		"tenant_permissions": [],
	}
	not writer.allow with input as role
	some v in writer.violations with input as role
	contains(v, "missing write action")
}

# Нарушение: пустой список index_permissions
test_writer_deny_empty_index_permissions if {
	role := {
		"cluster_permissions": [],
		"index_permissions": [],
		"tenant_permissions": [],
	}
	not writer.allow with input as role
	some v in writer.violations with input as role
	contains(v, "index_permissions must not be empty")
}

# Нарушение: пустые index_patterns или allowed_actions внутри блока index_permissions
test_writer_deny_incomplete_index_permission_entry if {
	role := {
		"cluster_permissions": [],
		"index_permissions": [
			{"index_patterns": [], "allowed_actions": ["indices:data/write/index"]},
			{"index_patterns": ["logs"], "allowed_actions": []},
		],
		"tenant_permissions": [],
	}
	not writer.allow with input as role
	some v1 in writer.violations with input as role
	contains(v1, "index_patterns must not be empty")
	some v2 in writer.violations with input as role
	contains(v2, "allowed_actions must not be empty")
}

# Нарушение: непустые tenant_permissions
test_writer_deny_tenant_permissions if {
	role := {
		"cluster_permissions": [],
		"index_permissions": [{
			"index_patterns": ["logs"],
			"allowed_actions": ["indices:data/write/index"],
		}],
		"tenant_permissions": [{
			"tenant_patterns": ["global_tenant"],
			"allowed_actions": ["kibana_all_read"],
		}],
	}
	not writer.allow with input as role
	some v in writer.violations with input as role
	contains(v, "tenant_permissions must be empty")
}
