# AWS EKS Cluster: MongoDB + Mongo Express on Kubernetes

![AWS EKS](https://img.shields.io/badge/AWS-EKS-FF9900?logo=amazoneks&logoColor=white)
![Kubernetes](https://img.shields.io/badge/Kubernetes-326CE5?logo=kubernetes&logoColor=white)
![MongoDB](https://img.shields.io/badge/MongoDB-47A248?logo=mongodb&logoColor=white)
![eksctl](https://img.shields.io/badge/provisioned%20with-eksctl-blue)
![License](https://img.shields.io/badge/license-see%20LICENSE-lightgrey)

Declarative Kubernetes manifests for deploying a **MongoDB** database and the **Mongo Express** web admin UI on an **Amazon EKS** cluster. Configuration and credentials are decoupled from workloads through a `ConfigMap` and a `Secret`, and the UI is exposed to the internet through an AWS Elastic Load Balancer.

This repository is a hands-on reference for the core Kubernetes primitives (Deployments, Services, ConfigMaps, Secrets) running on managed AWS infrastructure.

---

## Table of Contents

- [Architecture](#architecture)
- [Repository Structure](#repository-structure)
- [Component Reference](#component-reference)
- [Prerequisites](#prerequisites)
- [Quick Start](#quick-start)
- [Verification](#verification)
- [Accessing Mongo Express](#accessing-mongo-express)
- [Configuration](#configuration)
- [Security Considerations](#security-considerations)
- [Known Limitations and Roadmap](#known-limitations-and-roadmap)
- [Troubleshooting](#troubleshooting)
- [Cost and Cleanup](#cost-and-cleanup)
- [Documentation Index](#documentation-index)
- [Author](#author)
- [License](#license)

---

## Architecture

```mermaid
flowchart LR
    U[User / Browser] -->|HTTP :8081| ELB[AWS Elastic Load Balancer]
    subgraph EKS["Amazon EKS Cluster"]
        ELB --> MES[Service: mongo-express-service<br/>type LoadBalancer]
        MES --> ME[Deployment: mongo-express<br/>port 8081]
        ME -->|mongodb://...@mongodb-service:27017| MS[Service: mongodb-service<br/>ClusterIP :27017]
        MS --> M[Deployment: mongodb-deployment<br/>port 27017]
        CM[(ConfigMap<br/>mongodb-configmap)] -.database_url.-> ME
        SEC[(Secret<br/>mongodb-secret)] -.credentials.-> ME
        SEC -.credentials.-> M
    end
```

**Traffic flow**

1. A user hits the public DNS name of the AWS load balancer on port `8081`.
2. The load balancer forwards traffic to the `mongo-express-service` Service, which routes to the Mongo Express pod.
3. Mongo Express connects to MongoDB through the internal `mongodb-service` (ClusterIP, never exposed publicly), using credentials injected from the Secret and the endpoint injected from the ConfigMap.

See [docs/architecture.md](docs/architecture.md) for design decisions.

---

## Repository Structure

```
Aws-eks-cluster/
├── cluster/
│   └── eks-cluster.yaml        # eksctl ClusterConfig (cluster + managed node group)
├── docs/
│   ├── architecture.md         # Design decisions and component relationships
│   ├── deployment-guide.md     # Step-by-step provisioning and deployment
│   ├── security.md             # Security posture and hardening guidance
│   ├── troubleshooting.md      # Common failures and fixes
│   └── images/                 # Screenshots (see docs/images/README.md)
├── mongo-secret.yaml           # Secret: MongoDB root credentials
├── mongo-configmap.yaml        # ConfigMap: MongoDB service endpoint
├── mongo.yaml                  # Deployment + Service: MongoDB
├── mongo-express.yaml          # Deployment + Service (LoadBalancer): Mongo Express
├── LICENSE
└── README.md
```

---

## Component Reference

| File | Kind(s) | Name | Purpose |
|------|---------|------|---------|
| `mongo-secret.yaml` | Secret (Opaque) | `mongodb-secret` | Holds `mongo-root-username` and `mongo-root-password` (base64-encoded). |
| `mongo-configmap.yaml` | ConfigMap | `mongodb-configmap` | Holds `database_url` = `mongodb-service:27017`. |
| `mongo.yaml` | Deployment, Service | `mongodb-deployment`, `mongodb-service` | Single-replica MongoDB; internal ClusterIP Service on `27017`. |
| `mongo-express.yaml` | Deployment, Service | `mongo-express`, `mongo-express-service` | Web UI on `8081`, exposed via `type: LoadBalancer`. |

**Dependency order matters.** Pods referencing a Secret or ConfigMap that does not yet exist will fail with `CreateContainerConfigError`. Apply in this order:

```
mongo-secret → mongo-configmap → mongo → mongo-express
```

---

## Prerequisites

| Tool | Purpose | Check |
|------|---------|-------|
| AWS account + IAM user/role with EKS, EC2, CloudFormation, IAM permissions | Provision the cluster | `aws sts get-caller-identity` |
| [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) | Authenticate to AWS | `aws --version` |
| [eksctl](https://eksctl.io/installation/) | Create and delete the cluster | `eksctl version` |
| [kubectl](https://kubernetes.io/docs/tasks/tools/) | Interact with the cluster | `kubectl version --client` |

Configure credentials once with `aws configure` (or use SSO / environment variables).

---

## Quick Start

### 1. Clone the repository

```bash
git clone https://github.com/Chukwuemeka-Peter-Eze/Aws-eks-cluster.git
cd Aws-eks-cluster
```

### 2. Create the EKS cluster

Edit the region and sizing in `cluster/eks-cluster.yaml` if needed, then:

```bash
eksctl create cluster -f cluster/eks-cluster.yaml
```

Provisioning typically takes 15 to 20 minutes. `eksctl` updates your kubeconfig automatically. To do it manually later:

```bash
aws eks update-kubeconfig --region <region> --name <cluster-name>
```

### 3. Confirm the nodes are ready

```bash
kubectl get nodes
```

### 4. Deploy the workloads (in order)

```bash
kubectl apply -f mongo-secret.yaml
kubectl apply -f mongo-configmap.yaml
kubectl apply -f mongo.yaml
kubectl apply -f mongo-express.yaml
```

---

## Verification

```bash
kubectl get all
```

Expected result (names and ages will differ):

```
NAME                                      READY   STATUS    RESTARTS   AGE
pod/mongo-express-xxxxxxxxxx-xxxxx        1/1     Running   0          1m
pod/mongodb-deployment-xxxxxxxxxx-xxxxx   1/1     Running   0          2m

NAME                            TYPE           CLUSTER-IP      EXTERNAL-IP                                  PORT(S)          AGE
service/mongo-express-service   LoadBalancer   10.100.x.x      xxxx.<region>.elb.amazonaws.com              8081:30000/TCP   1m
service/mongodb-service         ClusterIP      10.100.x.x      <none>                                       27017/TCP        2m
```

Additional checks:

```bash
kubectl get configmap mongodb-configmap -o yaml
kubectl get secret mongodb-secret
kubectl logs deployment/mongo-express
kubectl logs deployment/mongodb-deployment
```

> The load balancer's `EXTERNAL-IP` can show `<pending>` for a couple of minutes while AWS provisions it. Watch with `kubectl get svc mongo-express-service -w`.

---

## Accessing Mongo Express

Get the load balancer DNS name:

```bash
kubectl get svc mongo-express-service -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'
```

Open `http://<load-balancer-dns>:8081` in your browser. DNS propagation for a new ELB can take a few minutes.

If the Mongo Express page prompts for basic auth, the image defaults apply unless overridden (`admin` / `pass`). Change these immediately for anything beyond a lab; see [docs/security.md](docs/security.md).

For private access without exposing anything publicly:

```bash
kubectl port-forward svc/mongo-express-service 8081:8081
# then open http://localhost:8081
```

---

## Configuration

### Decoding and changing credentials

Values in `mongo-secret.yaml` are **base64-encoded, not encrypted**. The committed values are demo placeholders (`username` / `password`).

```bash
# Encode a new value (-n avoids a trailing newline, a common source of auth failures)
echo -n 'my-new-user' | base64

# Decode an existing value
echo 'dXNlcm5hbWU=' | base64 --decode
```

Update the file (or better, create the secret imperatively so real values never touch Git):

```bash
kubectl create secret generic mongodb-secret \
  --from-literal=mongo-root-username='<user>' \
  --from-literal=mongo-root-password='<strong-password>'
```

> MongoDB only applies `MONGO_INITDB_ROOT_*` on first initialization of an empty data directory. Because this setup uses no persistent volume, restarting the pod re-initializes it with the current Secret values.

### Environment variables used

| Variable | Container | Source |
|----------|-----------|--------|
| `MONGO_INITDB_ROOT_USERNAME` | mongodb | Secret `mongo-root-username` |
| `MONGO_INITDB_ROOT_PASSWORD` | mongodb | Secret `mongo-root-password` |
| `ME_CONFIG_MONGODB_ADMINUSERNAME` | mongo-express | Secret `mongo-root-username` |
| `ME_CONFIG_MONGODB_ADMINPASSWORD` | mongo-express | Secret `mongo-root-password` |
| `DATABASE_URL` | mongo-express | ConfigMap `database_url` |
| `ME_CONFIG_MONGODB_URL` | mongo-express | Composed: `mongodb://$(USER):$(PASS)@$(DATABASE_URL)` |

Kubernetes expands `$(VAR)` references only for variables defined **earlier** in the same `env` list, which is why ordering inside `mongo-express.yaml` matters.

---

## Security Considerations

This repository is a learning and lab environment. Before adapting it for anything real, address the following (details in [docs/security.md](docs/security.md)):

- **Public exposure of an admin UI.** Mongo Express on a public load balancer gives anyone who finds the URL a database admin console. Restrict with `loadBalancerSourceRanges`, put it behind an authenticated ingress, or use `kubectl port-forward`.
- **Secrets in Git.** Base64 is an encoding, not encryption. Use AWS Secrets Manager with the Secrets Store CSI driver, External Secrets Operator, or Sealed Secrets. Never commit production credentials.
- **Unpinned images.** `mongo` and `mongo-express` resolve to `latest`. Pin explicit versions or digests for reproducible, auditable deployments.
- **No TLS.** Traffic to the load balancer is plain HTTP. Terminate TLS with an ACM certificate.
- **No resource limits or security contexts.** Add requests/limits, `runAsNonRoot`, and `readOnlyRootFilesystem` where supported.

---

## Known Limitations and Roadmap

| Limitation | Impact | Planned improvement |
|-----------|--------|---------------------|
| No `PersistentVolumeClaim` for MongoDB | **All data is lost when the pod restarts or is rescheduled.** | Add an EBS-backed PVC via the EBS CSI driver, or move to a `StatefulSet`. |
| Single MongoDB replica | No high availability | MongoDB replica set via StatefulSet or the MongoDB Community Operator. |
| No health probes | Kubernetes cannot detect an unhealthy but running container | Add `readinessProbe` and `livenessProbe`. |
| No resource requests/limits | Noisy-neighbour and scheduling risk | Define CPU/memory requests and limits. |
| `LoadBalancer` provisions a Classic ELB by default | Legacy load balancer type | Use the AWS Load Balancer Controller with NLB/ALB annotations or an Ingress. |
| Manual, imperative deployment | Not repeatable by pipeline | Kustomize overlays plus CI/CD (GitHub Actions) or GitOps (Argo CD). |
| Secrets stored in manifest | Credential exposure risk | External secret management (see above). |

---

## Troubleshooting

Quick reference; the full guide is in [docs/troubleshooting.md](docs/troubleshooting.md).

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `CreateContainerConfigError` | Secret or ConfigMap missing | Apply `mongo-secret.yaml` and `mongo-configmap.yaml` first. |
| Mongo Express `CrashLoopBackOff`, "connection refused" | MongoDB not ready yet, or wrong `database_url` | Check `kubectl logs`, confirm `mongodb-service` exists, restart the Mongo Express deployment. |
| Authentication failed | Credentials in Secret differ from what MongoDB initialized with, or trailing newline in base64 | Re-encode with `echo -n`; recreate the MongoDB pod. |
| `EXTERNAL-IP` stuck on `<pending>` | ELB still provisioning, or subnet/IAM issue | Wait a few minutes; run `kubectl describe svc mongo-express-service`. |
| Page unreachable but pod is Running | Security group, or DNS not yet propagated | Verify node security group allows the NodePort range; retry after a few minutes. |

---

## Cost and Cleanup

An EKS cluster incurs charges while it exists (control plane hourly fee, EC2 worker nodes, and the load balancer). Check current [AWS EKS pricing](https://aws.amazon.com/eks/pricing/) and tear down when finished.

**Delete Kubernetes resources first** so the AWS load balancer is removed cleanly, then the cluster:

```bash
kubectl delete -f mongo-express.yaml
kubectl delete -f mongo.yaml
kubectl delete -f mongo-configmap.yaml
kubectl delete -f mongo-secret.yaml

eksctl delete cluster -f cluster/eks-cluster.yaml
```

Skipping the first step can leave an orphaned ELB that blocks VPC deletion and keeps billing you. Afterwards, confirm in the AWS console that no stray load balancers, volumes, or CloudFormation stacks remain.

---

## Documentation Index

| Document | Description |
|----------|-------------|
| [docs/architecture.md](docs/architecture.md) | Component design, networking, and decision log |
| [docs/deployment-guide.md](docs/deployment-guide.md) | Detailed walkthrough with validation at each stage |
| [docs/security.md](docs/security.md) | Threat surface and hardening checklist |
| [docs/troubleshooting.md](docs/troubleshooting.md) | Diagnostic commands and fixes |
| [docs/images/README.md](docs/images/README.md) | Screenshot checklist for this repo |

---

## Author

**Chukwuemeka Peter Eze**
GitHub: [@Chukwuemeka-Peter-Eze](https://github.com/Chukwuemeka-Peter-Eze)

## License

Distributed under the terms of the [LICENSE](LICENSE) file in this repository.