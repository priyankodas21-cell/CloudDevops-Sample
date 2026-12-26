# Checked by `conftest --parser hcl2 --namespace terraform` against infra/gcp.
# These read the code, not a plan, so they need no cloud account. The price: they can't see a
# value that only exists at plan time, such as a role passed in with -var.
package terraform

import rego.v1

# Every string anywhere in the file, so a banned value is also found inside a list, a local or a
# variable default.
strings contains s if {
	walk(input, [_, s])
	is_string(s)
}

deny contains msg if {
	some s in strings
	some role in regex.find_n(`\broles/(owner|editor)\b`, s, -1)
	msg := sprintf("%s gives access to almost everything: use a narrower role", [role])
}

deny contains msg if {
	some s in strings
	some range in ["0.0.0.0/0", "::/0"]
	contains(s, range)
	msg := sprintf("%s opens this to the whole internet", [range])
}

# The types used here that support labels. Add new ones when you use them.
labelled_types := {
	"google_artifact_registry_repository",
	"google_cloud_run_v2_service",
	"google_pubsub_subscription",
	"google_pubsub_topic",
	"google_secret_manager_secret",
	"google_sql_database_instance",
	"google_storage_bucket",
}

deny contains msg if {
	some type in labelled_types
	some name, blocks in input.resource[type]
	some block in blocks
	object.get(block, "labels", {}) in [{}, null]
	msg := sprintf("%s.%s: missing labels", [type, name])
}
