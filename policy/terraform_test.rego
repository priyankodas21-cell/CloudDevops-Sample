package terraform_test

import rego.v1

import data.terraform.deny

iam(role) := {"resource": {"google_project_iam_member": {"x": [{"role": role}]}}}

topic(body) := {"resource": {"google_pubsub_topic": {"x": [body]}}}

test_editor_denied if count(deny) == 1 with input as iam("roles/editor")

test_owner_denied if count(deny) == 1 with input as iam("roles/owner")

test_role_in_for_each_denied if count(deny) == 1 with input as iam("${toset([\"roles/viewer\", \"roles/editor\"])}")

test_role_in_variable_default_denied if {
	count(deny) == 1 with input as {"variable": {"role": [{"default": "roles/editor"}]}}
}

test_narrow_role_allowed if count(deny) == 0 with input as iam("roles/run.developer")

test_open_firewall_denied if {
	count(deny) == 1 with input as {"resource": {"google_compute_firewall": {"x": [{"source_ranges": ["0.0.0.0/0"]}]}}}
}

test_missing_labels_denied if count(deny) == 1 with input as topic({"name": "t"})

test_empty_labels_denied if count(deny) == 1 with input as topic({"name": "t", "labels": {}})

test_labels_allowed if count(deny) == 0 with input as topic({"name": "t", "labels": "${var.labels}"})
