package opensearch.roles.reader

import rego.v1

# Политика для роли чтения:
# - разрешает только чтение индексов logs*
# - запись, удаление, доступ к другим индексам и права на кластер запрещены

default allow := false

allow if {
	count(violations) == 0
}

decision := {
	"allow": allow,
	"violations": violations,
}

cluster_perms := object.get(input, "cluster_permissions", [])

index_perms := object.get(input, "index_permissions", [])

tenant_perms := object.get(input, "tenant_permissions", [])

spec := data.opensearch_spec

all_index_patterns contains pattern if {
	some perm in index_perms
	some pattern in object.get(perm, "index_patterns", [])
}

all_index_actions contains action if {
	some perm in index_perms
	some action in object.get(perm, "allowed_actions", [])
}

violations contains msg if {
	count(index_perms) == 0
	msg := "index_permissions must not be empty for reader role"
}

violations contains msg if {
	some i, perm in index_perms
	count(object.get(perm, "index_patterns", [])) == 0
	msg := sprintf("index_permissions[%d].index_patterns must not be empty", [i])
}

violations contains msg if {
	some i, perm in index_perms
	count(object.get(perm, "allowed_actions", [])) == 0
	msg := sprintf("index_permissions[%d].allowed_actions must not be empty", [i])
}

violations contains msg if {
	some pattern in all_index_patterns
	not pattern in spec.logs_data_stream.allowed_read_patterns
	msg := sprintf(
		"forbidden index_pattern %q: reader role may only read indices matching %v",
		[pattern, spec.logs_data_stream.allowed_read_patterns],
	)
}

violations contains msg if {
	some action in all_index_actions
	not action in spec.permissions.reader.allowed_index_actions
	is_write_or_admin_action(action)
	msg := sprintf("forbidden write/admin action %q: reader role must only have read permissions", [action])
}

violations contains msg if {
	some action in all_index_actions
	not action in spec.permissions.reader.allowed_index_actions
	not is_write_or_admin_action(action)
	msg := sprintf("forbidden index action %q: reader role only permits read actions", [action])
}

violations contains msg if {
	count(index_perms) > 0
	not has_required_read_action
	msg := sprintf(
		"missing read action: reader role must grant at least one of %v",
		[spec.permissions.reader.required_read_actions],
	)
}

violations contains msg if {
	some perm in cluster_perms
	msg := sprintf("forbidden cluster_permission %q: reader role must not have cluster permissions", [perm])
}

violations contains msg if {
	count(tenant_perms) > 0
	msg := "tenant_permissions must be empty for reader role"
}

has_required_read_action if {
	some action in all_index_actions
	action in spec.permissions.reader.required_read_actions
}

is_write_or_admin_action(action) if {
	lower_action := lower(action)
	some token in ["write", "delete", "create", "admin", "manage", "crud"]
	contains(lower_action, token)
}
