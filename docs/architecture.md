# Architecture

## Overview

Two workloads run in the default namespace of an Amazon EKS cluster:

- **MongoDB**: the data store. Internal only.
- **Mongo Express**: a web-based admin interface for MongoDB. Public via an AWS load balancer.

Shared configuration is externalized into a ConfigMap (non-sensitive) and a Secret (sensitive).

```mermaid
flowchart TB
    Internet((Internet)) --> ELB[AWS ELB]
    subgraph VPC["AWS VPC (created by eksctl)"]
        subgraph EKS["EKS Cluster"]
            ELB --> SVC1[mongo-express-service<br/>LoadBalancer :8081]
            SVC1 --> POD1[Pod: mongo-express]
            POD1 --> SVC2[mongodb-service<br/>ClusterIP :27017]
            SVC2 --> POD2[Pod: mongodb]
        end
    end
```

## Components

| Resource | Type | Exposure | Notes |
|----------|------|----------|-------|
| `mongodb-deployment` | Deployment (1 replica) | Pod network only | Image `mongo`; root user from Secret |
| `mongodb-service` | Service (ClusterIP) | Cluster-internal | Stable DNS name `mongodb-service:27017` |
| `mongo-express` | Deployment (1 replica) | Via Service | Image `mongo-express`; port 8081 |
| `mongo-express-service` | Service (LoadBalancer) | Public | Provisions an AWS ELB; `nodePort: 30000` |
| `mongodb-configmap` | ConfigMap | n/a | `database_url` |
| `mongodb-secret` | Secret (Opaque) | n/a | Root username and password |

## Decision Log

**Why a ConfigMap for the database URL?**
The endpoint is environment-specific and non-sensitive. Keeping it out of the Deployment lets the same manifest be reused across environments by changing only the ConfigMap.

**Why a Secret for credentials?**
Separates sensitive values from workload definitions and lets RBAC control who can read them. Note: Secrets are base64-encoded and stored unencrypted in etcd unless envelope encryption (KMS) is enabled on the cluster.

**Why ClusterIP for MongoDB?**
A database should never be directly reachable from outside the cluster. Only Mongo Express, inside the cluster, can reach it through the Service DNS name.

**Why `type: LoadBalancer` for Mongo Express?**
On EKS this triggers AWS to provision a load balancer automatically, giving a public DNS endpoint with no extra components. It is the simplest option for a lab. For production, prefer the AWS Load Balancer Controller with an Ingress and TLS.

**Why does the URL use `$(VAR)` interpolation?**
`ME_CONFIG_MONGODB_URL` is assembled from three earlier env vars so no credential is hard-coded in the manifest. Kubernetes only expands references to variables declared above in the same list.

**Why a managed node group via eksctl?**
AWS manages node lifecycle and AMI updates, and eksctl creates the VPC, subnets, IAM roles, and node group declaratively from one file.

## Service Discovery

Inside the cluster, `mongodb-service` resolves through CoreDNS to the Service's ClusterIP. The Service's selector `app: mongodb` matches the labels on the MongoDB pod template, which is how traffic reaches the right pod. A mismatch between the Service selector and pod labels is a classic cause of "connection refused" with no obvious error.

## Current Limitations

See the roadmap table in the [README](../README.md#known-limitations-and-roadmap). The most important: MongoDB has no persistent storage, so data does not survive pod restarts.