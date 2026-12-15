package opensearch.roles_test

import data.opensearch.roles
import rego.v1

# Аудит эталонных ролей из data/roles.json (выгрузка OpenSearch Security API из ЛР №2)
test_audit_default_data_all_compliant if {
	res := roles.audit
	res.all_compliant == true
	res.roles.logs_writer_role.allow == true
	res.roles.logs_reader_role.allow == true
	res.roles.cluster_admin_role.allow == true
}

# Аудит обнаруживает нарушение, если одна из ролей в data.opensearch_roles испорчена
test_audit_detects_non_compliant_role if {
	bad_roles := {
		"logs_writer_role": {
			"cluster_permissions": ["cluster:admin/settings/update"],
			"index_permissions": [{
				"index_patterns": ["logs"],
				"allowed_actions": ["indices:data/write/index", "indices:data/read/search"],
			}],
			"tenant_permissions": [],
		},
		"logs_reader_role": {
			"cluster_permissions": [],
			"index_permissions": [{
				"index_patterns": ["logs*"],
				"allowed_actions": ["indices:data/read/*"],
			}],
			"tenant_permissions": [],
		},
		"cluster_admin_role": {
			"cluster_permissions": [
				"cluster:monitor/health",
				"cluster:admin/settings/update",
			],
			"index_permissions": [],
			"tenant_permissions": [],
		},
	}

	res := roles.audit with data.opensearch_roles as bad_roles
	res.all_compliant == false
	res.roles.logs_writer_role.allow == false
	count(res.roles.logs_writer_role.violations) >= 2
	res.roles.logs_reader_role.allow == true
	res.roles.cluster_admin_role.allow == true
}

# Аудит обнаруживает отсутствие обязательной роли в data.opensearch_roles
test_audit_detects_missing_role if {
	res := roles.audit with data.opensearch_roles as {}
	res.all_compliant == false
	res.roles.logs_writer_role.allow == false
	some v in res.roles.logs_writer_role.violations
	contains(v, "is missing from data.opensearch_roles")
}

# Универсальная точка входа check: валидный writer
test_check_router_writer_valid if {
	res := roles.check with input as {
		"role_type": "writer",
		"role": {
			"cluster_permissions": [],
			"index_permissions": [{
				"index_patterns": ["logs"],
				"allowed_actions": ["indices:data/write/index"],
			}],
			"tenant_permissions": [],
		},
	}
	res.allow == true
	count(res.violations) == 0
}

# Универсальная точка входа check: неизвестный role_type
test_check_router_unknown_role_type if {
	res := roles.check with input as {
		"role_type": "superuser",
		"role": {},
	}
	res.allow == false
	some v in res.violations
	contains(v, "unsupported or missing role_type")
}
