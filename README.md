# AWS EKS Cluster: MongoDB + Mongo Express on Kubernetes

[![validate](https://github.com/Chukwuemeka-Peter-Eze/Aws-eks-cluster/actions/workflows/validate.yaml/badge.svg)](https://github.com/Chukwuemeka-Peter-Eze/Aws-eks-cluster/actions/workflows/validate.yaml)
![AWS EKS](https://img.shields.io/badge/AWS-EKS-FF9900?logo=amazoneks&logoColor=white)
![Kubernetes](https://img.shields.io/badge/Kubernetes-326CE5?logo=kubernetes&logoColor=white)
![Kustomize](https://img.shields.io/badge/Kustomize-326CE5?logo=kubernetes&logoColor=white)
![MongoDB](https://img.shields.io/badge/MongoDB-47A248?logo=mongodb&logoColor=white)

Production-minded reference deployment of **MongoDB** and the **Mongo Express** admin UI on **Amazon EKS**. The cluster is provisioned declaratively with `eksctl`, workloads are packaged with **Kustomize**, MongoDB data lives on an encrypted **EBS gp3** volume through the **EBS CSI driver**, and every change is linted and schema-validated by **GitHub Actions**.

---

## Table of Contents

- [Highlights](#highlights)
- [Architecture](#architecture)
- [Repository Structure](#repository-structure)
- [Prerequisites](#prerequisites)
- [Quick Start](#quick-start)
- [Verification](#verification)
- [Proving Data Persistence](#proving-data-persistence)
- [Accessing Mongo Express](#accessing-mongo-express)
- [Configuration](#configuration)
- [Makefile Reference](#makefile-reference)
- [CI](#ci)
- [Security Considerations](#security-considerations)
- [Known Limitations and Roadmap](#known-limitations-and-roadmap)
- [Troubleshooting](#troubleshooting)
- [Cost and Cleanup](#cost-and-cleanup)
- [Documentation Index](#documentation-index)
- [Author](#author) · [License](#license)

---

## Highlights

| Area | Implementation |
|------|----------------|
| Infrastructure as code | `eksctl` ClusterConfig: VPC, control plane, managed node group, OIDC, EBS CSI add-on |
| Persistent storage | gp3 `StorageClass` (encrypted, `WaitForFirstConsumer`) + `PersistentVolumeClaim` mounted at `/data/db` |
| Packaging | Kustomize base, single command deploy: `kubectl apply -k k8s/` |
| Isolation | Dedicated `mongo-app` namespace with Pod Security `baseline` enforced |
| Reliability | Readiness/liveness probes, resource requests and limits, init container that waits for MongoDB, `Recreate` strategy for RWO volumes |
| Config separation | `ConfigMap` for endpoints, `Secret` for credentials, no hard-coded values in workloads |
| Reproducibility | Pinned image tags (`mongo:7.0`, `mongo-express:1.0.2`) |
| Quality gates | `yamllint` + `kubeconform` against Kubernetes schemas on every push and PR |
| Operability | `Makefile` wrapping the full lifecycle, from cluster creation to guarded teardown |

---

## Architecture

```mermaid
flowchart LR
    U["User / Browser"] -->|"HTTP :8081"| ELB["AWS Elastic Load Balancer"]
    subgraph EKS["Amazon EKS Cluster (namespace mongo-app)"]
        ELB --> MES["Service mongo-express-service<br/>type LoadBalancer"]
        MES --> ME["Deployment mongo-express<br/>port 8081"]
        ME -->|"mongodb connection :27017"| MS["Service mongodb-service<br/>ClusterIP :27017"]
        MS --> M["Deployment mongodb-deployment<br/>port 27017"]
        M --> PVC[("PVC mongodb-pvc<br/>5Gi gp3")]
        PVC --> EBS[("AWS EBS volume<br/>encrypted")]
        CM[("ConfigMap<br/>mongodb-configmap")] -."database_url".-> ME
        SEC[("Secret<br/>mongodb-secret")] -."credentials".-> ME
        SEC -."credentials".-> M
    end
```

**Traffic flow**

1. A user reaches the load balancer's public DNS name on port `8081`.
2. The load balancer forwards to `mongo-express-service`, which routes to the Mongo Express pod.
3. Mongo Express connects to MongoDB through the internal `mongodb-service` (ClusterIP, never public), using credentials from the Secret and the endpoint from the ConfigMap.
4. MongoDB persists to an EBS volume provisioned dynamically through the PVC, so data survives pod restarts and rescheduling.

Design rationale is in [docs/architecture.md](docs/architecture.md).

---

## Repository Structure

```
Aws-eks-cluster/
├── .github/workflows/
│   └── validate.yaml          # CI: yamllint + kustomize build + kubeconform
├── cluster/
│   └── eks-cluster.yaml       # eksctl ClusterConfig (cluster, OIDC, EBS CSI add-on, node group)
├── k8s/
│   ├── kustomization.yaml     # Entry point: kubectl apply -k k8s/
│   ├── namespace.yaml         # mongo-app namespace (Pod Security: baseline)
│   ├── storageclass.yaml      # gp3 EBS StorageClass (EBS CSI driver)
│   ├── mongo-secret.yaml      # Secret: credentials (demo values)
│   ├── mongo-configmap.yaml   # ConfigMap: MongoDB endpoint
│   ├── mongo-pvc.yaml         # PersistentVolumeClaim for MongoDB data
│   ├── mongo.yaml             # Deployment + Service: MongoDB
│   └── mongo-express.yaml     # Deployment + Service (LoadBalancer): Mongo Express
├── docs/
│   ├── architecture.md        # Design decisions and component relationships
│   ├── deployment-guide.md    # Step-by-step walkthrough with validation
│   ├── security.md            # Security posture and hardening checklist
│   ├── troubleshooting.md     # Diagnostic commands and fixes
│   └── images/                # Screenshots (see docs/images/README.md)
├── .yamllint.yaml             # Lint rules
├── Makefile                   # Lifecycle automation
├── LICENSE
└── README.md
```

---

## Prerequisites

| Tool | Purpose | Check |
|------|---------|-------|
| AWS account with permissions for EKS, EC2, IAM, CloudFormation | Provision the cluster | `aws sts get-caller-identity` |
| [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) | Authenticate to AWS | `aws --version` |
| [eksctl](https://eksctl.io/installation/) | Create and delete the cluster | `eksctl version` |
| [kubectl](https://kubernetes.io/docs/tasks/tools/) (1.14+ for Kustomize) | Interact with the cluster | `kubectl version --client` |
| make | Run the lifecycle targets | `make --version` |
| *(optional)* yamllint, kubeconform | Local validation | `yamllint --version` |

---

## Quick Start

```bash
git clone https://github.com/Chukwuemeka-Peter-Eze/Aws-eks-cluster.git
cd Aws-eks-cluster

make cluster      # create the EKS cluster (15-20 min)
make context      # default kubectl namespace -> mongo-app
make deploy       # apply everything and wait for rollouts
make status       # workloads, PVC and services
make url          # print the Mongo Express URL
```

The same steps without `make`:

```bash
eksctl create cluster -f cluster/eks-cluster.yaml
kubectl apply -k k8s/
kubectl config set-context --current --namespace=mongo-app
kubectl get all,pvc
```

---

## Verification

```bash
kubectl get all,pvc
```

Expected result (names and ages will differ):

```
NAME                                      READY   STATUS    RESTARTS   AGE
pod/mongo-express-xxxxxxxxxx-xxxxx        1/1     Running   0          2m
pod/mongodb-deployment-xxxxxxxxxx-xxxxx   1/1     Running   0          3m

NAME                            TYPE           CLUSTER-IP     EXTERNAL-IP                          PORT(S)          AGE
service/mongo-express-service   LoadBalancer   10.100.x.x     xxxx.<region>.elb.amazonaws.com      8081:30000/TCP   2m
service/mongodb-service         ClusterIP      10.100.x.x     <none>                               27017/TCP        3m

NAME                                STATUS   VOLUME                                     CAPACITY   STORAGECLASS
persistentvolumeclaim/mongodb-pvc   Bound    pvc-xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx   5Gi        gp3
```

The PVC must show **Bound**. `EXTERNAL-IP` may read `<pending>` for a few minutes while AWS provisions the load balancer (`kubectl get svc mongo-express-service -w`).

---

## Proving Data Persistence

1. Open Mongo Express and create a database, e.g. `testdb`, with a collection and a document.
2. Delete the MongoDB pod:
   ```bash
   kubectl delete pod -l app=mongodb
   kubectl rollout status deployment/mongodb-deployment
   ```
3. Refresh Mongo Express. `testdb` is still there, because the EBS volume was re-attached to the replacement pod.

---

## Accessing Mongo Express

```bash
make url            # http://<elb-dns>:8081
make port-forward   # private access on http://localhost:8081, no public exposure needed
```

Basic-auth credentials come from the `mongo-express-username` / `mongo-express-password` keys in the Secret (demo: `admin` / `change-me-now`). Change them before exposing the service to anyone.

---

## Configuration

| Variable | Container | Source |
|----------|-----------|--------|
| `MONGO_INITDB_ROOT_USERNAME` / `_PASSWORD` | mongodb | Secret `mongo-root-username` / `mongo-root-password` |
| `ME_CONFIG_MONGODB_ADMINUSERNAME` / `_ADMINPASSWORD` | mongo-express | Secret (same keys) |
| `DATABASE_URL` | mongo-express, init container | ConfigMap `database_url` |
| `ME_CONFIG_MONGODB_URL` | mongo-express | Composed: `mongodb://$(USER):$(PASS)@$(DATABASE_URL)` |
| `ME_CONFIG_BASICAUTH_USERNAME` / `_PASSWORD` | mongo-express | Secret `mongo-express-username` / `mongo-express-password` |

Kubernetes expands `$(VAR)` only for variables declared **earlier** in the same `env` list, so ordering in `mongo-express.yaml` matters.

**Credentials.** Values in `k8s/mongo-secret.yaml` are base64-encoded demo placeholders, not encryption. Encode new values with `echo -n 'value' | base64` (the `-n` avoids a trailing newline, a common cause of auth failures). MongoDB applies `MONGO_INITDB_ROOT_*` only when initializing an **empty** data directory; with persistence enabled, changing the Secret later will **not** change the existing root user. See [docs/security.md](docs/security.md) for the production approach.

**Storage.** Resize by editing `storage` in `k8s/mongo-pvc.yaml` and re-applying (the StorageClass has `allowVolumeExpansion: true`). EBS volumes can only grow.

---

## Makefile Reference

Run `make help` for the live list.

| Target | Action |
|--------|--------|
| `cluster` | Create the EKS cluster from `cluster/eks-cluster.yaml` |
| `kubeconfig` | Update kubeconfig for an existing cluster |
| `context` | Set the default namespace to `mongo-app` |
| `validate` | `yamllint` + `kustomize` render + `kubeconform` (same checks as CI) |
| `deploy` | `kubectl apply -k k8s/` and wait for both rollouts |
| `status` | Show workloads, PVC, services and StorageClass |
| `url` | Print the Mongo Express URL |
| `port-forward` | Private access on `localhost:8081` |
| `logs-mongo` / `logs-ui` | Tail container logs |
| `destroy-apps` | Delete workloads, PVC (and its EBS volume) and the load balancer |
| `destroy` | `destroy-apps`, then delete the cluster after a typed confirmation |

---

## CI

[`.github/workflows/validate.yaml`](.github/workflows/validate.yaml) runs on every push to `main` and on pull requests:

1. **YAML lint:** `yamllint` using [`.yamllint.yaml`](.yamllint.yaml).
2. **Kustomize build + schema validation:** renders `k8s/` and validates every resource against the Kubernetes OpenAPI schemas with `kubeconform -strict`.

Run the same locally with `make validate`. The workflow uses least-privilege permissions (`contents: read`) and cancels superseded runs.

---

## Security Considerations

Hardening already in place: encrypted EBS volumes, ClusterIP-only database, namespace isolation with Pod Security `baseline`, `seccompProfile: RuntimeDefault`, privilege escalation disabled on the UI container, basic auth on Mongo Express, resource limits, pinned images, and CI schema checks.

Still open (tracked in the roadmap and in [docs/security.md](docs/security.md)):

- **Public admin UI over HTTP.** Restrict with `loadBalancerSourceRanges`, use `make port-forward`, or place behind an authenticated Ingress with TLS (ACM).
- **Secrets in Git.** Demo values only. Production should use AWS Secrets Manager with External Secrets Operator or Sealed Secrets, plus KMS envelope encryption for etcd.
- **No NetworkPolicy.** Any pod in the cluster can reach MongoDB.

---

## Known Limitations and Roadmap

| Item | Status | Next step |
|------|--------|-----------|
| Persistent storage | Done: gp3 PVC via EBS CSI | Scheduled backups (EBS snapshots / `mongodump` CronJob to S3) |
| Health probes, resources, pinned images | Done | n/a |
| Packaging and CI validation | Done: Kustomize + GitHub Actions | Add dev/prod overlays |
| Single MongoDB instance | No HA | StatefulSet replica set or the MongoDB Community Operator |
| Classic ELB over HTTP | AWS Load Balancer Controller, Ingress, ACM TLS |
| Secrets stored in manifests | External Secrets Operator + AWS Secrets Manager |
| No NetworkPolicy | Allow only Mongo Express to reach MongoDB on 27017 |
| Manual deploys | GitOps with Argo CD or Flux |
| Observability | Prometheus + Grafana, MongoDB exporter, CloudWatch Container Insights |

---

## Troubleshooting

Quick reference; full guide in [docs/troubleshooting.md](docs/troubleshooting.md).

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| PVC stuck in `Pending` | EBS CSI driver add-on missing, or StorageClass absent | Confirm the add-on, `kubectl describe pvc mongodb-pvc`; see guide |
| Pod `Pending` with volume/AZ errors | Volume created in a different AZ than any node | Keep `WaitForFirstConsumer`; ensure nodes exist in the volume's AZ |
| `CreateContainerConfigError` | Secret or ConfigMap missing | Use `kubectl apply -k k8s/` so all resources land together |
| Mongo Express stuck in `Init:0/1` | MongoDB not ready or unreachable | `make logs-mongo`; check `kubectl get endpoints mongodb-service` |
| Authentication failed after changing the Secret | Root user already initialized on the persistent volume | Create the user inside MongoDB, or delete the PVC to re-initialize (data loss) |
| `EXTERNAL-IP` `<pending>` | ELB still provisioning | Wait; `kubectl describe svc mongo-express-service` |

---

## Cost and Cleanup

An EKS cluster bills while it exists (control plane hourly fee, EC2 nodes, EBS volume, load balancer). See [AWS EKS pricing](https://aws.amazon.com/eks/pricing/).

```bash
make destroy
```

This deletes the Kubernetes resources first (removing the AWS load balancer and the EBS volume cleanly), then the cluster, after you type the cluster name to confirm. Skipping the first step can leave an orphaned ELB that blocks VPC deletion. Afterwards, confirm in the AWS console that no load balancers, volumes or CloudFormation stacks remain.

---

## Documentation Index

| Document | Description |
|----------|-------------|
| [docs/architecture.md](docs/architecture.md) | Component design, storage, networking and decision log |
| [docs/deployment-guide.md](docs/deployment-guide.md) | Detailed walkthrough with validation at each stage |
| [docs/security.md](docs/security.md) | Security posture and hardening checklist |
| [docs/troubleshooting.md](docs/troubleshooting.md) | Diagnostic commands and fixes |
| [docs/images/README.md](docs/images/README.md) | Screenshot checklist |

---

## Author

**Chukwuemeka Peter Eze** · GitHub: [@Chukwuemeka-Peter-Eze](https://github.com/Chukwuemeka-Peter-Eze)

## License

Distributed under the terms of the [LICENSE](LICENSE) file in this repository.
