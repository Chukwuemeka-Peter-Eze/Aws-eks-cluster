# Troubleshooting

## Diagnostic toolkit

```bash
kubectl get all,pvc
kubectl describe pod <pod-name>
kubectl logs <pod-name> [--previous]
kubectl get events --sort-by=.metadata.creationTimestamp
kubectl describe svc <service-name>
kubectl get endpoints <service-name>
```

`--previous` shows logs from the last crashed container, usually where the real error is.

## Storage issues

### PVC stuck in Pending
First check whether it is simply waiting: with `WaitForFirstConsumer` a PVC stays `Pending` until the MongoDB pod is scheduled. If the pod itself is also stuck:

```bash
kubectl describe pvc mongodb-pvc
kubectl get storageclass
kubectl get pods -n kube-system | grep ebs-csi
eksctl get addon --cluster mongo-eks-cluster
```

| Event or finding | Cause | Fix |
|------------------|-------|-----|
| `storageclass "gp3" not found` | Kustomize not applied, or StorageClass deleted | `make deploy` |
| `waiting for a volume to be created ... ebs.csi.aws.com` | EBS CSI driver not installed | `eksctl create addon --name aws-ebs-csi-driver --cluster mongo-eks-cluster --force` |
| `UnauthorizedOperation` / `AccessDenied` in `ebs-csi-controller` logs | Driver lacks IAM permissions (no IRSA role) | Ensure OIDC is enabled and the add-on has the `AmazonEBSCSIDriverPolicy` role: `eksctl utils associate-iam-oidc-provider --cluster mongo-eks-cluster --approve`, then `eksctl update addon` with `wellKnownPolicies.ebsCSIController: true` |

### Pod stuck in ContainerCreating with attach errors
The EBS volume is still attached to a previous node (for example after a node failure). It usually clears after a few minutes. Check `kubectl describe pod` events. The `Recreate` strategy already prevents the common cause, a rolling update.

### Volume and node in different Availability Zones
Symptom: `node(s) had volume node affinity conflict`. The volume exists in one AZ and no node is available there. Keep nodes in every AZ you use, or recreate the PVC (data loss).

## Pod issues

### `CreateContainerConfigError`
A referenced Secret or ConfigMap key is missing. `kubectl describe pod <pod>` shows which. Deploy with `kubectl apply -k k8s/` so all resources are created together. Keys: `mongo-root-username`, `mongo-root-password`, `mongo-express-username`, `mongo-express-password`, `database_url`.

### Mongo Express stuck in `Init:0/1`
The init container is waiting for MongoDB.
```bash
kubectl logs deployment/mongo-express -c wait-for-mongodb
kubectl get endpoints mongodb-service
kubectl get pods -l app=mongodb
```
Empty endpoints mean MongoDB is not Ready (see its logs and probe status).

### `CrashLoopBackOff` on mongo-express
```bash
kubectl logs deployment/mongo-express --previous
```
Usually authentication failure (see below) or a wrong `database_url`.

### Authentication failed
- Secret values must be encoded with `echo -n` (no trailing newline).
- With persistence enabled, `MONGO_INITDB_ROOT_*` is only read on first initialization of an empty volume. Changing the Secret afterwards does **not** change the existing root user. Either revert the Secret to the original values, change the password inside MongoDB, or delete the PVC to re-initialize (this destroys data).
- Verify decoded values:
  ```bash
  kubectl get secret mongodb-secret -o jsonpath='{.data.mongo-root-username}' | base64 --decode
  ```

### Readiness probe failing on MongoDB
`kubectl describe pod` shows probe failures. First start on a new volume can take longer than usual; the probe allows 10s per attempt. Check `kubectl logs deployment/mongodb-deployment`.

### `ImagePullBackOff`
Typo in the image tag, or Docker Hub rate limiting from shared node IPs. Verify tags exist (`docker manifest inspect mongo-express:1.0.2`); for rate limits use an `imagePullSecret` or mirror images to Amazon ECR.

### `Pending` pod (scheduling)
`kubectl describe pod` shows `FailedScheduling`, typically insufficient CPU or memory for the requests. Scale the node group:
```bash
eksctl scale nodegroup --cluster mongo-eks-cluster --name ng-general --nodes 3
```

## Connectivity issues

### Test DNS from inside the cluster
```bash
kubectl run -it --rm debug --image=busybox:1.36 --restart=Never -- nslookup mongodb-service
```

### `EXTERNAL-IP` stuck on `<pending>`
Wait 2 to 5 minutes, then `kubectl describe svc mongo-express-service` and read Events (IAM, subnet tagging, quota). eksctl tags subnets with `kubernetes.io/role/elb` by default.

### Hostname resolves but the page will not load
- New ELB DNS can take a few minutes to propagate.
- Include the port: `:8081`.
- Check any `loadBalancerSourceRanges` you added, and node security groups.
- The login prompt is expected (basic auth).

## CI issues

### `yamllint` fails
Run `yamllint .` locally and fix reported lines. Rules are in `.yamllint.yaml`; comments need two spaces before them.

### `kubeconform` reports invalid resource
Run `kubectl kustomize k8s | kubeconform -strict -summary -kubernetes-version 1.30.0 -ignore-missing-schemas -`. Strict mode flags misspelled or unknown fields.

## Cluster issues

### `kubectl` cannot connect
```bash
make kubeconfig
kubectl config current-context
```

### `eksctl delete cluster` hangs or fails
Usually an orphaned load balancer or ENI blocking VPC deletion. Run `make destroy-apps` first, wait for the ELB to disappear in the console, then retry. Also check for leftover EBS volumes.
