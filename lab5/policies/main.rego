package opensearch.roles

import data.opensearch.roles.cluster_admin
import data.opensearch.roles.reader
import data.opensearch.roles.writer
import rego.v1

# Универсальная проверка одной роли, переданной в input:
# {
#   "role_type": "writer" | "reader" | "cluster_admin",
#   "role": { "cluster_permissions": [...], "index_permissions": [...], "tenant_permissions": [] }
# }
check := {
	"role_type": role_type,
	"allow": count(check_violations) == 0,
	"violations": check_violations,
} if {
	role_type := object.get(input, "role_type", "")
}

check_violations := v if {
	input.role_type == "writer"
	v := writer.violations with input as object.get(input, "role", {})
} else := v if {
	input.role_type == "reader"
	v := reader.violations with input as object.get(input, "role", {})
} else := v if {
	input.role_type == "cluster_admin"
	v := cluster_admin.violations with input as object.get(input, "role", {})
} else := {sprintf(
	"unsupported or missing role_type %q: expected one of [writer, reader, cluster_admin]",
	[object.get(input, "role_type", "")],
)}

# Аудит всех ролей, загруженных в OPA data (data.opensearch_roles)
# в формате ответа OpenSearch Security API: GET /_plugins/_security/api/roles
audit := {
	"all_compliant": all_roles_compliant,
	"roles": audited_roles,
}

audited_roles[role_name] := result if {
	some role_name, role_type in data.opensearch_spec.role_mapping
	role_def := object.get(data.opensearch_roles, role_name, null)
	result := evaluate_stored_role(role_name, role_type, role_def)
}

evaluate_stored_role(role_name, role_type, role_def) := {
	"role_type": role_type,
	"allow": false,
	"violations": {sprintf("role %q is missing from data.opensearch_roles", [role_name])},
} if {
	role_def == null
}

evaluate_stored_role(_, role_type, role_def) := res if {
	role_def != null
	res := check with input as {
		"role_type": role_type,
		"role": role_def,
	}
}

all_roles_compliant if {
	count(audited_roles) > 0
	every _, res in audited_roles {
		res.allow == true
	}
} else := false
