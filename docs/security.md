# Security Notes

This repo is a lab. The items below describe the current posture and what to change before using the pattern in a real environment.

## Current posture

| Area | Current state | Risk |
|------|---------------|------|
| Credentials | Placeholder base64 values in Git | Anyone with repo access can decode them |
| Network exposure | Mongo Express public on HTTP :8081 | Open admin console to the internet |
| Transport | No TLS | Credentials and data in cleartext |
| Images | Unpinned (`latest`) | Non-reproducible, supply-chain risk |
| Pod hardening | Defaults | Containers may run as root |
| Resource limits | None | One pod can starve others |
| Network policy | None | Any pod can reach MongoDB |
| etcd encryption | Cluster default | Secrets stored base64 in etcd |

## Hardening checklist

### Secrets
- [ ] Replace committed values; keep real secrets out of Git
- [ ] Use AWS Secrets Manager + Secrets Store CSI driver, External Secrets Operator, or Sealed Secrets
- [ ] Enable KMS envelope encryption for Kubernetes secrets on the cluster
- [ ] Rotate credentials; use a dedicated app user instead of the root user

### Network
- [ ] Restrict the public Service with `loadBalancerSourceRanges`:
  ```yaml
  spec:
    type: LoadBalancer
    loadBalancerSourceRanges:
      - 203.0.113.0/24   # your trusted CIDR
  ```
- [ ] Better: remove public exposure and use `kubectl port-forward`, or place behind an authenticated Ingress
- [ ] Terminate TLS with an ACM certificate
- [ ] Add a NetworkPolicy allowing only Mongo Express pods to reach MongoDB on 27017 (requires a CNI that enforces policy, such as the VPC CNI network policy feature or Calico)

### Mongo Express
- [ ] Override default basic-auth: set `ME_CONFIG_BASICAUTH_USERNAME` and `ME_CONFIG_BASICAUTH_PASSWORD` from a Secret
- [ ] Consider not running it in production at all; use it for dev/debug only

### Workloads
- [ ] Pin image tags or digests
- [ ] Set resource requests and limits
- [ ] Add `securityContext` (`runAsNonRoot`, `allowPrivilegeEscalation: false`, dropped capabilities) where the image supports it
- [ ] Add readiness and liveness probes

### AWS
- [ ] Use least-privilege IAM for the identity running `eksctl`
- [ ] Restrict the EKS API endpoint (private access or CIDR allow-list)
- [ ] Enable EKS control plane logging to CloudWatch
- [ ] Tag all resources for cost and ownership tracking

## Reporting

If you find a security issue in this repository, open a private security advisory on GitHub rather than a public issue.