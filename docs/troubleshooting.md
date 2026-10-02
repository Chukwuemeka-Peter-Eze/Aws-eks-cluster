# Troubleshooting

## Diagnostic toolkit

```bash
kubectl get all
kubectl describe pod <pod-name>
kubectl logs <pod-name> [--previous]
kubectl get events --sort-by=.metadata.creationTimestamp
kubectl describe svc <service-name>
kubectl get endpoints <service-name>
```

`--previous` shows logs from the last crashed container, which is usually where the real error is.

## Pod issues

### `CreateContainerConfigError`
**Cause:** the pod references a Secret or ConfigMap key that does not exist.
**Check:** `kubectl describe pod <pod>` and read the Events section.
**Fix:** apply `mongo-secret.yaml` and `mongo-configmap.yaml`, and verify key names exactly: `mongo-root-username`, `mongo-root-password`, `database_url`.

### `CrashLoopBackOff` on mongo-express
**Cause:** it started before MongoDB was ready, or cannot reach or authenticate to it.
**Check:** `kubectl logs deployment/mongo-express --previous`
**Fix:**
```bash
kubectl rollout status deployment/mongodb-deployment
kubectl rollout restart deployment/mongo-express
```

### `ImagePullBackOff`
**Cause:** typo in image name, or Docker Hub rate limiting from shared node IPs.
**Fix:** verify the image name; for rate limits, authenticate with an `imagePullSecret` or mirror images to Amazon ECR.

### `Pending` pod
**Cause:** insufficient node capacity.
**Check:** `kubectl describe pod <pod>` for `FailedScheduling`.
**Fix:** scale the node group: `eksctl scale nodegroup --cluster mongo-eks-cluster --name ng-general --nodes 3`

## Connectivity issues

### Service has no endpoints
```bash
kubectl get endpoints mongodb-service
```
Empty output means the Service selector matches no ready pods. Confirm the Service's `selector` (`app: mongodb`) equals the pod template label.

### Authentication failed
- Ensure secrets were encoded with `echo -n` (no trailing newline).
- MongoDB only reads `MONGO_INITDB_ROOT_*` when initializing an empty data directory. If the data persisted with old credentials, they will not update from the Secret.
- Verify decoded values:
  ```bash
  kubectl get secret mongodb-secret -o jsonpath='{.data.mongo-root-username}' | base64 --decode
  ```

### Test DNS and reachability from inside the cluster
```bash
kubectl run -it --rm debug --image=busybox:1.36 --restart=Never -- nslookup mongodb-service
```

## Load balancer issues

### `EXTERNAL-IP` stuck on `<pending>`
- Wait 2 to 5 minutes.
- `kubectl describe svc mongo-express-service` and check the Events for AWS errors (IAM, subnet tagging, quota).
- Confirm the VPC subnets carry the `kubernetes.io/role/elb` tag (eksctl sets this by default).

### Hostname resolves but the page will not load
- DNS for a new ELB can take a few minutes.
- Confirm you included port `:8081`.
- Check that the pod is `Running` and `Ready`.
- Check node security group rules and any `loadBalancerSourceRanges` you added.

## Cluster issues

### `kubectl` cannot connect
```bash
aws eks update-kubeconfig --region <region> --name mongo-eks-cluster
kubectl config current-context
```

### `eksctl delete cluster` hangs or fails
Usually an orphaned load balancer or ENI blocking VPC deletion. Delete the Kubernetes Service first, wait for the ELB to disappear in the console, then retry.