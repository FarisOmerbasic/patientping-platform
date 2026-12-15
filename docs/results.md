# Results

Measured numbers for the platform. Targets are set before measuring, and a result that misses its target stays in the table with the reason. Earlier measurements are in this file's Git history.

## The local cluster

| Metric | Target | Result | Measured on | How it's measured |
|---|---|---|---|---|
| A kind cluster from `cluster/kind.yaml` | | 32 s for one control plane and two workers on Kubernetes v1.37.0 (kind v0.33.0), with the node image (1.34 GB) already on the laptop. The first run, which downloaded the image, took 2 min 34 s | 2026-12-12 | `time kind create cluster --config cluster/kind.yaml`, then `kubectl wait --for=condition=Ready nodes --all` |
| A deleted API pod is replaced | two pods `Running` again within 10 s | Met: the new pod was `Running` while its age still read `0s`, so in under a second | 2026-12-14 | `kubectl delete pod <name> -n patientping --wait=false && timeout 15 kubectl get pods -n patientping -w`, on the Deployment `api` with 2 replicas |
| The whole local platform from nothing | | 55 s for the cluster, both images built from Docker's cache and loaded into all three nodes, and every file in `base/` applied, with the node image already on the laptop. Right after it, four pods `Running` with no restarts, and `/api/patients` answered `[]` through nginx on the NodePort | 2026-12-15 | `kind delete cluster --name pp`, then `time make kind-up`, then `kubectl get pods -n patientping && curl -s 127.0.0.1:30080/api/patients` |
