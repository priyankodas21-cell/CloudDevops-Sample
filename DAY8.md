# Day 8 — Kubernetes basics

**Done when:** you can explain every field in `k8s/api.yaml` without looking.

This uses its own practice cluster, `quickorder-lab`. The main cluster (`quickorder`) keeps running, and Argo CD would undo changes you made there by hand.

## Learn

| Word | In simple words |
|---|---|
| Pod | One running copy of your app. It gets replaced, not repaired |
| ReplicaSet | Keeps the right number of identical pods running |
| Deployment | Manages ReplicaSets, so you can update and roll back |
| StatefulSet | Like a Deployment, but each pod keeps its name and its disk. For databases |
| Service | A fixed name and address in front of pods that come and go |
| ConfigMap | Settings that aren't secret |
| Secret | Passwords and similar. Only encoded by default, not encrypted, so never put one in Git |
| Namespace | A folder for grouping things |

**The scheduler** picks a node for each pod. It adds up the **requests** already on a node and only uses nodes with enough left. It looks at what pods *ask for*, not what they really use. If no node fits, the pod stays `Pending`.

## Start it

```bash
cd ~/code/quickorder
kind create cluster --config k8s/kind-lab.yaml --wait 120s     # takes a few minutes
kubectl config current-context                                 # must say kind-quickorder-lab
kubectl get nodes -L topology.kubernetes.io/zone               # 3 nodes, zones a and b

kubectl apply -f k8s/namespace.yaml
PW=$(openssl rand -hex 16)
kubectl -n orders create secret generic orders-db \
  --from-literal=POSTGRES_PASSWORD="$PW" \
  --from-literal=DATABASE_URL="postgres://quickorder:$PW@postgres:5432/quickorder"

kubectl apply -f k8s/postgres.yaml -f k8s/api.yaml
kubectl -n orders rollout status deployment/orders-api
kubectl -n orders get pods -o wide                             # which node is each pod on?
curl localhost:8090/readyz
```

## Every field in the Deployment

| Field | What it means |
|---|---|
| `apiVersion`, `kind` | Which type of object this is |
| `metadata.name`, `namespace` | Its name, and the folder it lives in |
| `replicas: 2` | Keep two pods running |
| `selector.matchLabels` | "My pods are the ones with this label." Must match the label in `template` |
| `strategy.rollingUpdate` | How to replace pods. `maxUnavailable: 0`: never go below 2 working pods. `maxSurge: 1`: start one extra at a time |
| `template` | The recipe for each pod. Changing it starts a rolling update |
| `terminationGracePeriodSeconds: 30` | Time to finish work after SIGTERM, before it is killed |
| `runAsNonRoot: true` | Refuse to start if the image would run as root |
| `image: …@sha256:…` | Exactly this image. A digest can't be moved, unlike a tag |
| `ports.name: http` | A name for port 3000, so probes and the Service can say `http` |
| `envFrom.configMapRef` | Load every ConfigMap entry as an environment variable |
| `env.valueFrom.secretKeyRef` | Take this one value from a Secret |
| `startupProbe` | Give it up to 80 s (40 × 2) to start. The other probes wait for this |
| `readinessProbe` → `/readyz` | "Can it take traffic?" It checks the database. Failing: **no traffic**, no restart |
| `livenessProbe` → `/healthz` | "Is it stuck?" It doesn't check the database. Failing: **restart** |
| `periodSeconds`, `timeoutSeconds` | How often to ask, and how long to wait for an answer |
| `resources.requests` | What the scheduler reserves. `100m` = a tenth of a CPU |
| `resources.limits.memory` | Above this, the container is killed (`OOMKilled`). No CPU limit: that would only slow it down |
| `allowPrivilegeEscalation: false` | The process can't gain more rights than it started with |

## Experiments

Open a second terminal and leave this running to watch:
```bash
kubectl -n orders get pods -w
```

**1. Rolling update** to the next release's image
```bash
NEW=ghcr.io/priyankodas21-cell/clouddevops-sample@sha256:92ed0123261e50f1cf84f79c8db01420a7580b7884c9f6f454d60e6f673b2fb1
kubectl -n orders set image deployment/orders-api api=$NEW
kubectl -n orders rollout status deployment/orders-api
kubectl -n orders get replicasets        # the old one is kept, with 0 pods
```

**2. Roll back**
```bash
kubectl -n orders rollout undo deployment/orders-api     # its warning about `kubectl apply` is fine here
```

**3. A bad release.** This image doesn't exist:
```bash
kubectl -n orders set image deployment/orders-api api=ghcr.io/priyankodas21-cell/clouddevops-sample:nope
kubectl -n orders get pods               # the new pod fails, the two old ones keep working
curl localhost:8090/readyz               # still ready
kubectl -n orders rollout undo deployment/orders-api
```

**4. Delete a pod.** The ReplicaSet makes a new one, with a new name:
```bash
kubectl -n orders delete pod "$(kubectl -n orders get pods -l app=orders-api -o jsonpath='{.items[0].metadata.name}')"
```
Now delete `postgres-0`. It comes back with the **same** name and its data.

**5. Look around**
```bash
kubectl -n orders describe pod -l app=orders-api    # read the Events at the bottom first
kubectl -n orders logs deployment/orders-api
kubectl -n orders logs deployment/orders-api --previous   # after a crash (an error if there was none)
```

**6. Ask for too much.** No node has 100 CPUs, so the new pod stays `Pending`. Its status says why (`2 Insufficient cpu`):
```bash
kubectl -n orders set resources deployment/orders-api --requests=cpu=100
kubectl -n orders get pods --field-selector status.phase=Pending \
  -o jsonpath='{.items[*].status.conditions[?(@.type=="PodScheduled")].message}{"\n"}'
kubectl -n orders rollout undo deployment/orders-api
```

`set image` and `rollout undo` are for learning. In the main cluster, both happen through Git.

## Clean up

```bash
kind delete cluster --name quickorder-lab
kubectl config use-context kind-quickorder     # back to the main cluster
```
