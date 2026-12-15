package opensearch.roles.cluster_admin

import rego.v1

# Политика для роли администратора кластера:
# - позволяет получать информацию о кластере и настраивать его параметры
# - доступа к данным индексов у неё быть не должно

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

violations contains msg if {
	count(cluster_perms) == 0
	msg := "cluster_permissions must not be empty for cluster admin role"
}

violations contains msg if {
	some perm in cluster_perms
	not perm in spec.permissions.cluster_admin.allowed_cluster_permissions
	msg := sprintf(
		"forbidden cluster_permission %q: cluster admin may only view cluster info and configure cluster settings",
		[perm],
	)
}

violations contains msg if {
	count(cluster_perms) > 0
	not has_info_permission
	msg := sprintf(
		"missing cluster info permission: cluster admin must grant at least one of %v",
		[spec.permissions.cluster_admin.required_info_permissions],
	)
}

violations contains msg if {
	count(cluster_perms) > 0
	not has_settings_permission
	msg := sprintf(
		"missing cluster settings permission: cluster admin must grant at least one of %v",
		[spec.permissions.cluster_admin.required_settings_permissions],
	)
}

violations contains msg if {
	count(index_perms) > 0
	msg := "index_permissions must be empty: cluster admin role must not have access to index data"
}

violations contains msg if {
	count(tenant_perms) > 0
	msg := "tenant_permissions must be empty for cluster admin role"
}

has_info_permission if {
	some perm in cluster_perms
	perm in spec.permissions.cluster_admin.required_info_permissions
}

has_settings_permission if {
	some perm in cluster_perms
	perm in spec.permissions.cluster_admin.required_settings_permissions
}
