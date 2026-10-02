# Screenshots
No screenshots were captured during the original run. To add visual proof of a working deployment, I will personally redeploy and capture the following, saving them in this folder with these names. Then reference them from the README, e.g. `![Pods running](docs/images/03-kubectl-get-all.png)`.

| # | Filename | What to capture |
|---|----------|-----------------|
| 1 | `01-eksctl-create-cluster.png` | Terminal showing the cluster created successfully |
| 2 | `02-kubectl-get-nodes.png` | Nodes in `Ready` state |
| 3 | `03-kubectl-get-all.png` | Pods Running and both Services listed |
| 4 | `04-elb-aws-console.png` | EC2 > Load Balancers showing the provisioned ELB |
| 5 | `05-mongo-express-ui.png` | Mongo Express home page in the browser |
| 6 | `06-test-database.png` | A test database/collection created via the UI |
| 7 | `07-eks-console.png` | EKS console cluster overview |
| 8 | `08-cleanup.png` | Resources deleted / cluster removed |

Additional captures for the storage work:

| # | Filename | What to capture |
|---|----------|-----------------|
| 9 | `09-pvc-bound.png` | `kubectl get pvc` showing `mongodb-pvc` **Bound** on `gp3` |
| 10 | `10-ebs-volume-console.png` | EC2 > Volumes showing the encrypted gp3 volume |
| 11 | `11-persistence-test.png` | Test database still present after `kubectl delete pod -l app=mongodb` |
| 12 | `12-github-actions-green.png` | Passing `validate` workflow run |
