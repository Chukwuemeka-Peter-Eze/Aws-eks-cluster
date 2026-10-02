# Deployment Guide

A step-by-step walkthrough with a validation check after each stage.

## 1. Prepare your workstation

```bash
aws --version
eksctl version
kubectl version --client
aws sts get-caller-identity
```

All four must succeed. If the last command fails, run `aws configure`.

## 2. Create the cluster

```bash
eksctl create cluster -f cluster/eks-cluster.yaml
```

What happens behind the scenes: eksctl creates CloudFormation stacks for the VPC and subnets, the EKS control plane, IAM roles, and the managed node group.

**Validate**

```bash
kubectl get nodes
kubectl get pods -A
```

Nodes should be `Ready` and CoreDNS / kube-proxy / aws-node pods `Running`.

## 3. Deploy the Secret and ConfigMap

```bash
kubectl apply -f mongo-secret.yaml
kubectl apply -f mongo-configmap.yaml
```

**Validate**

```bash
kubectl get secret mongodb-secret
kubectl get configmap mongodb-configmap -o yaml
```

## 4. Deploy MongoDB

```bash
kubectl apply -f mongo.yaml
kubectl rollout status deployment/mongodb-deployment
```

**Validate**

```bash
kubectl get pods -l app=mongodb
kubectl get svc mongodb-service
kubectl logs deployment/mongodb-deployment | tail -n 20
```

Look for a "Waiting for connections" log line.

## 5. Deploy Mongo Express

```bash
kubectl apply -f mongo-express.yaml
kubectl rollout status deployment/mongo-express
```

**Validate**

```bash
kubectl get pods -l app=mongo-express
kubectl logs deployment/mongo-express | tail -n 20
kubectl get svc mongo-express-service -w
```

Wait until `EXTERNAL-IP` shows a hostname.

## 6. Access the UI

```bash
kubectl get svc mongo-express-service -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'
```

Browse to `http://<hostname>:8081`.

## 7. Functional test

In Mongo Express, create a database (for example `testdb`) and a collection, then insert a document. This proves the end-to-end path: browser, ELB, Mongo Express, MongoDB.

To demonstrate the persistence limitation honestly:

```bash
kubectl delete pod -l app=mongodb
```

After the pod is recreated, the test data will be gone. This is expected without a PVC.

## 8. Tear down

See [Cost and Cleanup](../README.md#cost-and-cleanup). Always delete the Service before the cluster.