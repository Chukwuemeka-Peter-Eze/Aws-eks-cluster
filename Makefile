SHELL          := /bin/bash
.DEFAULT_GOAL  := help

CLUSTER_CONFIG ?= cluster/eks-cluster.yaml
CLUSTER_NAME   ?= mongo-eks-cluster
REGION         ?= eu-west-1
K8S_DIR        ?= k8s
NAMESPACE      ?= mongo-app
K8S_SCHEMA_VER ?= 1.30.0

.PHONY: help cluster kubeconfig context validate deploy status url port-forward logs-mongo logs-ui destroy-apps destroy

help: ## Show available targets
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-14s %s\n", $$1, $$2}'

cluster: ## Create the EKS cluster (takes 15-20 minutes)
	eksctl create cluster -f $(CLUSTER_CONFIG)

kubeconfig: ## Point kubectl at the cluster
	aws eks update-kubeconfig --region $(REGION) --name $(CLUSTER_NAME)

context: ## Set the default namespace for kubectl in the current context
	kubectl config set-context --current --namespace=$(NAMESPACE)

validate: ## Lint YAML and validate rendered manifests against Kubernetes schemas
	yamllint .
	kubectl kustomize $(K8S_DIR) | kubeconform -strict -summary -kubernetes-version $(K8S_SCHEMA_VER) -ignore-missing-schemas -

deploy: ## Deploy everything with Kustomize and wait for rollouts
	kubectl apply -k $(K8S_DIR)
	kubectl -n $(NAMESPACE) rollout status deployment/mongodb-deployment --timeout=300s
	kubectl -n $(NAMESPACE) rollout status deployment/mongo-express --timeout=300s

status: ## Show workloads, storage and services
	kubectl -n $(NAMESPACE) get all,pvc
	kubectl get storageclass gp3

url: ## Print the Mongo Express URL
	@kubectl -n $(NAMESPACE) get svc mongo-express-service -o jsonpath='http://{.status.loadBalancer.ingress[0].hostname}:8081{"\n"}'

port-forward: ## Access Mongo Express privately on http://localhost:8081
	kubectl -n $(NAMESPACE) port-forward svc/mongo-express-service 8081:8081

logs-mongo: ## Tail MongoDB logs
	kubectl -n $(NAMESPACE) logs -f deployment/mongodb-deployment

logs-ui: ## Tail Mongo Express logs
	kubectl -n $(NAMESPACE) logs -f deployment/mongo-express

destroy-apps: ## Delete workloads, PVC (and its EBS volume) and the load balancer
	kubectl delete -k $(K8S_DIR) --ignore-not-found

destroy: destroy-apps ## Delete the apps, then the whole cluster (asks for confirmation)
	@read -r -p "Type the cluster name ($(CLUSTER_NAME)) to confirm deletion: " c; [ "$$c" = "$(CLUSTER_NAME)" ] || { echo "Aborted."; exit 1; }
	eksctl delete cluster -f $(CLUSTER_CONFIG) --wait
