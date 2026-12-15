package opensearch.roles.reader_test

import data.opensearch.roles.reader
import rego.v1

# Корректный вариант 1: роль чтения из ЛР №2 (logs* + indices:data/read/*)
test_reader_valid_lab2_role if {
	role := {
		"cluster_permissions": [],
		"index_permissions": [{
			"index_patterns": ["logs*"],
			"allowed_actions": ["indices:data/read/*"],
		}],
		"tenant_permissions": [],
	}
	reader.allow with input as role
	count(reader.violations) == 0 with input as role
	reader.decision.allow with input as role
}

# Корректный вариант 2: точечные права чтения (search + get) для logs*
test_reader_valid_granular_read_actions if {
	role := {
		"cluster_permissions": [],
		"index_permissions": [{
			"index_patterns": ["logs*"],
			"allowed_actions": [
				"indices:data/read/search",
				"indices:data/read/get",
			],
		}],
		"tenant_permissions": [],
	}
	reader.allow with input as role
}

# Нарушение: выданы права на запись в индекс
test_reader_deny_write_action if {
	role := {
		"cluster_permissions": [],
		"index_permissions": [{
			"index_patterns": ["logs*"],
			"allowed_actions": [
				"indices:data/read/*",
				"indices:data/write/index",
			],
		}],
		"tenant_permissions": [],
	}
	not reader.allow with input as role
	some v in reader.violations with input as role
	contains(v, "forbidden write/admin action")
}

# Нарушение: выданы права на удаление индекса
test_reader_deny_delete_action if {
	role := {
		"cluster_permissions": [],
		"index_permissions": [{
			"index_patterns": ["logs*"],
			"allowed_actions": [
				"indices:data/read/*",
				"indices:admin/delete",
			],
		}],
		"tenant_permissions": [],
	}
	not reader.allow with input as role
	some v in reader.violations with input as role
	contains(v, "forbidden write/admin action")
}

# Нарушение: доступ к индексам вне logs* (wildcard * или чужой индекс)
test_reader_deny_non_logs_index_pattern if {
	role := {
		"cluster_permissions": [],
		"index_permissions": [{
			"index_patterns": ["logs*", "other-index", "*"],
			"allowed_actions": ["indices:data/read/*"],
		}],
		"tenant_permissions": [],
	}
	not reader.allow with input as role
	some v in reader.violations with input as role
	contains(v, "forbidden index_pattern")
}

# Нарушение: выданы права уровня кластера
test_reader_deny_cluster_permissions if {
	role := {
		"cluster_permissions": ["cluster:monitor/health"],
		"index_permissions": [{
			"index_patterns": ["logs*"],
			"allowed_actions": ["indices:data/read/*"],
		}],
		"tenant_permissions": [],
	}
	not reader.allow with input as role
	some v in reader.violations with input as role
	contains(v, "forbidden cluster_permission")
}

# Нарушение: wildcard-действие * или indices:*
test_reader_deny_wildcard_action if {
	role := {
		"cluster_permissions": [],
		"index_permissions": [{
			"index_patterns": ["logs*"],
			"allowed_actions": ["*"],
		}],
		"tenant_permissions": [],
	}
	not reader.allow with input as role
	some v in reader.violations with input as role
	contains(v, "forbidden index action")
}

# Нарушение: пустые index_permissions
test_reader_deny_empty_index_permissions if {
	role := {
		"cluster_permissions": [],
		"index_permissions": [],
		"tenant_permissions": [],
	}
	not reader.allow with input as role
	some v in reader.violations with input as role
	contains(v, "index_permissions must not be empty")
}

# Нарушение: пустые index_patterns или allowed_actions внутри блока index_permissions
test_reader_deny_incomplete_index_permission_entry if {
	role := {
		"cluster_permissions": [],
		"index_permissions": [
			{"index_patterns": [], "allowed_actions": ["indices:data/read/*"]},
			{"index_patterns": ["logs*"], "allowed_actions": []},
		],
		"tenant_permissions": [],
	}
	not reader.allow with input as role
	some v1 in reader.violations with input as role
	contains(v1, "index_patterns must not be empty")
	some v2 in reader.violations with input as role
	contains(v2, "allowed_actions must not be empty")
}

# Нарушение: непустые tenant_permissions
test_reader_deny_tenant_permissions if {
	role := {
		"cluster_permissions": [],
		"index_permissions": [{
			"index_patterns": ["logs*"],
			"allowed_actions": ["indices:data/read/*"],
		}],
		"tenant_permissions": [{
			"tenant_patterns": ["global_tenant"],
			"allowed_actions": ["kibana_all_read"],
		}],
	}
	not reader.allow with input as role
	some v in reader.violations with input as role
	contains(v, "tenant_permissions must be empty")
}
