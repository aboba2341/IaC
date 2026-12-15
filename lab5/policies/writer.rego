package opensearch.roles.writer

import rego.v1

# Политика для роли записи:
# - разрешает запись только в data stream logs (и его внутренние backing-индексы .ds-logs-*)
# - права на чтение и управление кластером выдавать нельзя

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
	msg := "index_permissions must not be empty for writer role"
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
	count(index_perms) > 0
	not spec.logs_data_stream.name in all_index_patterns
	msg := sprintf("index_patterns must include data stream %q", [spec.logs_data_stream.name])
}

violations contains msg if {
	some pattern in all_index_patterns
	not pattern in spec.logs_data_stream.allowed_write_patterns
	msg := sprintf(
		"forbidden index_pattern %q: writer role may only write to data stream %q (%v)",
		[pattern, spec.logs_data_stream.name, spec.logs_data_stream.allowed_write_patterns],
	)
}

violations contains msg if {
	some action in all_index_actions
	not action in spec.permissions.writer.allowed_index_actions
	is_read_action(action)
	msg := sprintf("forbidden read action %q: writer role must not have read permissions", [action])
}

violations contains msg if {
	some action in all_index_actions
	not action in spec.permissions.writer.allowed_index_actions
	not is_read_action(action)
	msg := sprintf(
		"forbidden index action %q: writer role only permits write actions for data stream %q",
		[action, spec.logs_data_stream.name],
	)
}

violations contains msg if {
	count(index_perms) > 0
	not has_required_write_action
	msg := sprintf(
		"missing write action: writer role must grant at least one of %v",
		[spec.permissions.writer.required_write_actions],
	)
}

violations contains msg if {
	some perm in cluster_perms
	not perm in spec.permissions.writer.allowed_cluster_permissions
	msg := sprintf(
		"forbidden cluster_permission %q: writer role must not have cluster management, monitoring, or read permissions",
		[perm],
	)
}

violations contains msg if {
	count(tenant_perms) > 0
	msg := "tenant_permissions must be empty for writer role"
}

has_required_write_action if {
	some action in all_index_actions
	action in spec.permissions.writer.required_write_actions
}

is_read_action(action) if {
	lower_action := lower(action)
	some token in ["read", "search", "get", "scroll"]
	contains(lower_action, token)
}
