# Checked by `conftest` against the rendered manifests before anything is promoted.
package main

import rego.v1

workload if input.kind in {"Deployment", "StatefulSet"}

pod := input.spec.template.spec

deny contains msg if {
	workload
	some c in pod.containers
	not regex.match(`@sha256:[0-9a-f]{64}$`, c.image)
	msg := sprintf("%s/%s: image must be pinned by digest, got %q", [input.kind, c.name, c.image])
}

deny contains msg if {
	workload
	not pod.securityContext.runAsNonRoot
	msg := sprintf("%s/%s: pod must set runAsNonRoot", [input.kind, input.metadata.name])
}

deny contains msg if {
	workload
	some c in pod.containers
	some field in ["readinessProbe", "livenessProbe"]
	not c[field]
	msg := sprintf("%s/%s: missing %s", [input.kind, c.name, field])
}

deny contains msg if {
	workload
	some c in pod.containers
	not c.resources.limits.memory
	msg := sprintf("%s/%s: missing memory limit", [input.kind, c.name])
}

deny contains msg if {
	input.kind == "Secret"
	msg := sprintf("Secret/%s: secrets must not be in Git", [input.metadata.name])
}
