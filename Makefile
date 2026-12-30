.PHONY: migrations
migrations:
	kubectl create configmap migrations -n patientping --from-file=../patientping/migrations/ --dry-run=client -o yaml | kubectl annotate --local -f - helm.sh/hook=pre-install,pre-upgrade helm.sh/hook-weight=0 helm.sh/hook-delete-policy=before-hook-creation -o yaml > charts/patientping/templates/migrations-configmap.yaml

.PHONY: kind-up
kind-up:
	kind get clusters | grep -qx pp || kind create cluster --config cluster/kind.yaml
	make -C ../patientping build
	kind load docker-image pp-api:dev pp-web:dev --name pp
	kubectl apply -f base/namespace.yaml
	kubectl apply -f mssql/

.PHONY: app
app:
	helm upgrade --install patientping charts/patientping --namespace patientping -f charts/patientping/values-local.yaml --wait

.PHONY: argocd
argocd: kind-ecr-secret
	helm upgrade --install argocd argo-cd --repo https://argoproj.github.io/argo-helm --version 10.20.14 -n argocd --create-namespace --wait --timeout 10m
	kubectl apply -f gitops/root.yaml
.PHONY: lint
lint:
	shellcheck scripts/*.sh
	helm lint charts/patientping
	helm template patientping charts/patientping > /dev/null
	helm template patientping charts/patientping --namespace patientping -f charts/patientping/values-kind.yaml > /dev/null
	helm template patientping charts/patientping --namespace patientping -f charts/patientping/values-eks.yaml > /dev/null
	helm template patientping charts/patientping --namespace patientping -f charts/patientping/values-local.yaml > /dev/null
	docker run --rm -v "$(CURDIR):/repo" -w /repo rhysd/actionlint:1.7.12
	docker run --rm -v "$(CURDIR):/repo" -w /repo ghcr.io/gitleaks/gitleaks:v8.30.1 git --redact --no-banner .

.PHONY: kind-ecr-secret
kind-ecr-secret:
	kubectl create secret docker-registry ecr -n patientping --docker-server=586631277130.dkr.ecr.us-east-1.amazonaws.com --docker-username=AWS --docker-password=$$(aws ecr get-login-password --region us-east-1 --profile pp-readonly) --dry-run=client -o yaml | kubectl apply -f -