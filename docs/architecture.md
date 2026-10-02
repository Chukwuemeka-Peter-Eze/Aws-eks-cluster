# Architecture

## Overview

Two workloads run in the `mongo-app` namespace of an Amazon EKS cluster:

- **MongoDB**: the data store. Internal only, backed by an EBS volume.
- **Mongo Express**: a web admin UI for MongoDB, exposed through an AWS load balancer.

Configuration is externalized into a ConfigMap (non-sensitive) and a Secret (sensitive). Everything is packaged with Kustomize (`k8s/kustomization.yaml`).

```mermaid
flowchart TB
    Internet(("Internet")) --> ELB["AWS ELB"]
    subgraph VPC["AWS VPC (created by eksctl)"]
        subgraph EKS["EKS Cluster"]
            ELB --> SVC1["mongo-express-service<br/>LoadBalancer :8081"]
            SVC1 --> POD1["Pod mongo-express"]
            POD1 --> SVC2["mongodb-service<br/>ClusterIP :27017"]
            SVC2 --> POD2["Pod mongodb"]
            POD2 --> PVC[("PVC mongodb-pvc")]
            PVC --> SC["StorageClass gp3<br/>ebs.csi.aws.com"]
        end
        SC --> EBS[("EBS gp3 volume<br/>encrypted, single AZ")]
    end
```

## Components

| Resource | Type | Exposure | Notes |
|----------|------|----------|-------|
| `mongo-app` | Namespace | n/a | Pod Security `baseline` enforced |
| `gp3` | StorageClass | n/a | `ebs.csi.aws.com`, encrypted, `WaitForFirstConsumer`, expandable |
| `mongodb-pvc` | PersistentVolumeClaim | n/a | 5Gi, `ReadWriteOnce` |
| `mongodb-deployment` | Deployment (1 replica, `Recreate`) | Pod network only | `mongo:7.0`, probes, resource limits |
| `mongodb-service` | Service (ClusterIP) | Cluster-internal | DNS `mongodb-service:27017` |
| `mongo-express` | Deployment (1 replica) | Via Service | `mongo-express:1.0.2`, init container waits for MongoDB |
| `mongo-express-service` | Service (LoadBalancer) | Public | Provisions an AWS ELB |
| `mongodb-configmap` | ConfigMap | n/a | `database_url` |
| `mongodb-secret` | Secret (Opaque) | n/a | Root credentials and UI basic-auth credentials |

## Decision Log

**Persistent storage with EBS via the CSI driver.**
Without a volume, MongoDB's data lives in the container filesystem and disappears on any restart. EBS gives durable block storage. Current Kubernetes versions on EKS need the EBS CSI driver to provision EBS volumes, so it is installed as a managed EKS add-on in `cluster/eks-cluster.yaml`, with an IAM role bound to its service account through IRSA (`iam.withOIDC` + `wellKnownPolicies.ebsCSIController`).

**`WaitForFirstConsumer` binding.**
An EBS volume exists in exactly one Availability Zone. Delaying creation until the pod is scheduled guarantees the volume lands in the same AZ as the node that will use it.

**`Recreate` deployment strategy.**
EBS volumes are `ReadWriteOnce`. A default rolling update starts the new pod before stopping the old one, which can leave the new pod waiting forever for a volume still attached to the old one. `Recreate` avoids that deadlock at the cost of brief downtime during updates, acceptable for a single-instance database.

**Why a Deployment and not a StatefulSet?**
For a single replica a Deployment plus an explicit PVC is simpler and keeps storage visible as its own file. A MongoDB replica set needs stable identities and per-replica volumes, which is the point to move to a StatefulSet with `volumeClaimTemplates` (see roadmap).

**`subPath: db` on the data mount.**
A freshly formatted ext4 volume contains a `lost+found` directory at its root. Mounting a sub-directory keeps it out of MongoDB's data directory.

**ConfigMap for the database URL, Secret for credentials.**
Environment-specific, non-sensitive values stay separate from sensitive ones, so RBAC can restrict Secret access independently. Secrets are only base64-encoded, and are stored unencrypted in etcd unless KMS envelope encryption is enabled.

**ClusterIP for MongoDB.**
A database should never be directly reachable from outside the cluster.

**`type: LoadBalancer` for Mongo Express.**
Simplest path to a public endpoint on EKS (a Classic ELB by default). Production should prefer the AWS Load Balancer Controller with an Ingress and TLS.

**Init container for startup ordering.**
`wait-for-mongodb` polls the database port, so Mongo Express never starts against a database that is not yet listening.

**Probes use `tcpSocket` for Mongo Express.**
With basic auth enabled, `GET /` returns 401, which an `httpGet` probe treats as failure.

**`$(VAR)` interpolation for the connection URL.**
`ME_CONFIG_MONGODB_URL` is assembled from earlier env vars so no credential is hard-coded. Kubernetes only expands variables declared above in the same list.

**Kustomize.**
One `kubectl apply -k k8s/` deploys the whole stack, sets the namespace, and applies common labels. It is also the natural base for dev/prod overlays later.

**CI gate.**
`yamllint` and `kubeconform -strict` catch syntax errors and invalid or misspelled fields before they reach a cluster.

## Service Discovery

`mongodb-service` resolves through CoreDNS to the Service's ClusterIP. The selector `app: mongodb` must match the pod template labels; a mismatch is a classic cause of "connection refused" with no obvious error. Check with `kubectl get endpoints mongodb-service`.

## Remaining Gaps

See the roadmap in the [README](../README.md#known-limitations-and-roadmap): high availability, TLS and Ingress, external secret management, NetworkPolicy, backups, GitOps and observability.
