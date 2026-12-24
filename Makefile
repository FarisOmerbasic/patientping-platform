.PHONY: migrations
migrations:
	kubectl create configmap migrations -n patientping --from-file=../patientping/migrations/ --dry-run=client -o yaml > charts/patientping/templates/migrations-configmap.yaml

.PHONY: kind-up
kind-up:
	kind get clusters | grep -qx pp || kind create cluster --config cluster/kind.yaml
	make -C ../patientping build
	kind load docker-image pp-api:dev pp-web:dev --name pp
	kubectl apply -f base/namespace.yaml
	helm upgrade --install patientping charts/patientping --namespace patientping
