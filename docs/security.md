# Security Notes
This repo is a lab, hardened where it is cheap to do so. The tables below separate what is implemented from what remains.

## Implemented

| Area | Control |
|------|---------|
| Data at rest | Encrypted gp3 EBS volume (`encrypted: "true"`) |
| Network exposure | MongoDB is ClusterIP only; never reachable from outside the cluster |
| Isolation | Dedicated `mongo-app` namespace; Pod Security Admission `baseline` enforced |
| Pod hardening | `seccompProfile: RuntimeDefault` on both pods; `allowPrivilegeEscalation: false` on Mongo Express |
| UI access | Basic auth on Mongo Express via Secret-provided credentials |
| Availability / abuse | CPU and memory requests and limits; readiness and liveness probes |
| Supply chain | Pinned image tags (`mongo:7.0`, `mongo-express:1.0.2`); verify tags exist before use |
| AWS permissions | EBS CSI driver uses a dedicated IAM role via IRSA, not node-wide permissions |
| Change control | CI runs `yamllint` and `kubeconform -strict`; workflow has `contents: read` only |

## Open gaps and hardening checklist

### Secrets
- [ ] Remove demo credentials from Git; use AWS Secrets Manager with External Secrets Operator or Sealed Secrets
- [ ] Enable KMS envelope encryption for Kubernetes Secrets on the cluster
- [ ] Rotate credentials; create a least-privilege application user instead of using the root user
- [ ] Note: with persistence on, changing the Secret does not alter an already-initialized root user

### Network
- [ ] Restrict the public Service:
  ```yaml
  spec:
    type: LoadBalancer
    loadBalancerSourceRanges:
      - 203.0.113.10/32
  ```
- [ ] Better: remove public exposure and use `make port-forward`, or an authenticated Ingress
- [ ] Terminate TLS with an ACM certificate (AWS Load Balancer Controller + Ingress)
- [ ] Add a NetworkPolicy allowing only Mongo Express pods to reach MongoDB on 27017 (needs a policy-enforcing CNI, e.g. VPC CNI network policy support or Calico)

### Workloads
- [ ] Run MongoDB as non-root where the image and volume ownership allow (`runAsUser: 999`, `fsGroup: 999`)
- [ ] Drop all Linux capabilities on Mongo Express and set a read-only root filesystem if compatible
- [ ] Pin images by digest and scan them in CI (e.g. Trivy)
- [ ] Consider removing Mongo Express in production; use it for dev and debug only

### AWS
- [ ] Least-privilege IAM for the identity running `eksctl`
- [ ] Restrict the EKS API endpoint (private access or CIDR allow-list)
- [ ] Enable control plane logging to CloudWatch
- [ ] Enable scheduled EBS snapshots or `mongodump` to S3 for backups
- [ ] Tag all resources for cost and ownership

## Reporting
Please if you find a security issue in this repository, open a private security advisory on GitHub rather than a public issue.
