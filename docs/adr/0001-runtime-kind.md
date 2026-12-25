# ADR 0001: Run the API on Kubernetes, using kind locally

- **Status:** Accepted for local use. Revisit when a cloud account is available.
- **Date:** 2026-12-25

## Context

QuickOrder is one small, stateless HTTP API. There is no cloud account yet, so everything has to run on one laptop. The project is also meant to give hands-on practice with production-style operations: rolling deploys, autoscaling, network policy and GitOps.

## Decision

Run the API as a Kubernetes Deployment in a single-node [kind](https://kind.sigs.k8s.io/) cluster. Argo CD deploys it from the separate `quickorder-config` repo. Docker Compose stays as the quick option for everyday development and integration tests.

## Alternatives considered

| Option | Why not |
|---|---|
| Docker Compose only | Much simpler, but has no rolling updates, autoscaling, disruption budgets or network policy to practise with |
| minikube or k3d | Would also work. kind was enough, and its nodes are plain Docker containers, so the registry and Git server can join the same network |
| Cloud Run or GKE | Needs a cloud account |

## Consequences

- The Kubernetes manifests can largely be reused on a managed cluster.
- The API can run several replicas (2 to 5), so it must hold no state in memory. Idempotency therefore lives in the database.
- One node means no real high availability: if the laptop stops, everything stops.
- This is far more platform than one small API needs. The reason is practice, not scale.

## Revisit when

A cloud account exists. Compare Cloud Run (less to operate, a good fit for one stateless API) with GKE (keeps the manifests and Argo CD, but costs more to run and maintain).
