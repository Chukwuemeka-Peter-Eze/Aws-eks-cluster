# Deployment Guide

Step-by-step walkthrough with a validation check after each stage. Every step has a `make` shortcut shown in the README.

## 1. Prepare your workstation

```bash
aws --version
eksctl version
kubectl version --client
aws sts get-caller-identity
```

All four must succeed. If the last fails, run `aws configure`.

## 2. Validate locally (optional but recommended)

```bash
pip install yamllint
make validate
```

This runs the same checks as CI: YAML lint, Kustomize render, and Kubernetes schema validation.

## 3. Create the cluster

```bash
make cluster      # eksctl create cluster -f cluster/eks-cluster.yaml
```

eksctl creates CloudFormation stacks for the VPC and subnets, the control plane, the OIDC provider, the IAM role for the EBS CSI driver, the managed node group, and installs the `aws-ebs-csi-driver` add-on.

**Validate**

```bash
kubectl get nodes
kubectl get pods -n kube-system | grep ebs-csi
eksctl get addon --cluster mongo-eks-cluster
```

Nodes must be `Ready`, `ebs-csi-controller` and `ebs-csi-node` pods `Running`, and the add-on `ACTIVE`.

## 4. Deploy the stack

```bash
make deploy       # kubectl apply -k k8s/ + rollout status
make context      # default namespace -> mongo-app
```

What is created, in effect: namespace, `gp3` StorageClass, Secret, ConfigMap, PVC, MongoDB Deployment and Service, Mongo Express Deployment and Service.

**Validate**

```bash
kubectl get pvc                              # mongodb-pvc must be Bound
kubectl get pods                             # both Running, 1/1
kubectl logs deployment/mongodb-deployment | tail -n 20
kubectl get svc mongo-express-service -w     # wait for EXTERNAL-IP
```

Note: with `WaitForFirstConsumer`, the PVC shows `Pending` until the MongoDB pod is scheduled. That is expected; it should turn `Bound` within about a minute.

## 5. Access the UI

```bash
make url
```

Open the printed address. Log in with the basic-auth credentials from the Secret (demo: `admin` / `change-me-now`). For private access: `make port-forward` and browse to `http://localhost:8081`.

## 6. Functional and persistence test

1. In Mongo Express, create database `testdb`, a collection, and a document.
2. Kill the MongoDB pod:
   ```bash
   kubectl delete pod -l app=mongodb
   kubectl rollout status deployment/mongodb-deployment
   ```
3. Refresh the UI. The data must still be present.

This proves the full path (browser, ELB, Mongo Express, MongoDB) and durable storage (PVC, EBS).

## 7. Tear down

```bash
make destroy
```

Deletes workloads, the PVC (which deletes the EBS volume under `reclaimPolicy: Delete`) and the load balancer, then the cluster after a typed confirmation. See [Cost and Cleanup](../README.md#cost-and-cleanup).
