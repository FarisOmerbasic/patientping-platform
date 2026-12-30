# patientping-platform

[![ci](https://github.com/FarisOmerbasic/patientping-platform/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/FarisOmerbasic/patientping-platform/actions/workflows/ci.yml)

[PatientPing](https://github.com/FarisOmerbasic/patientping) on Kubernetes. The app is a Go API and a worker with SQL Server and nginx, and its code and images come from its own repository. This one holds what a cluster needs to run it: a Helm chart, SQL Server with its own disk, Argo CD so that the cluster follows Git, and monitoring with alerts. It runs on a local cluster with kind, and on EKS, made with Terraform for an hour at a time. A CI job installs the app on a new cluster before every merge.

## How it fits together

```mermaid
flowchart LR
  user([Browser]) -->|"127.0.0.1:30080"| websvc[Service web<br/>NodePort]
  subgraph ns [namespace patientping]
    websvc --> web[web, 2 pods<br/>nginx]
    web -->|"/api/"| apisvc[Service api]
    apisvc --> api[api, 2 pods<br/>Go]
    api --> db[(mssql-0<br/>SQL Server)]
    worker[worker, 1 pod] --> db
    hooks[Jobs db-init, migrate<br/>before every release] --> db
  end
```

1. nginx serves the page and passes `/api/` to the Service `api`, which sends each request to a ready API pod.
2. The API and the worker log in to SQL Server as `pp_app`, a login that can only read and write data.
3. SQL Server is a StatefulSet, so its pod always comes back with the same name and the same disk. It lives outside the chart, so no release of the app touches the data.
4. Two Jobs run as Helm hooks before every install and upgrade: `db-init` creates the database and the login, then `migrate` updates the tables. If one fails, the release stops and the old pods keep serving.

## Start it

Needs Docker, kind, kubectl, Helm and make, at least 2 GB of free memory for SQL Server alone, and `patientping` cloned next to this repository, because its images are built from there.

```bash
git clone https://github.com/FarisOmerbasic/patientping.git
git clone https://github.com/FarisOmerbasic/patientping-platform.git
cd patientping-platform
make kind-up
```

`make kind-up` creates the cluster, builds and loads the images, and starts SQL Server. SQL Server waits for its password, so make the two Secrets next. The passwords are random and never shown:

```bash
kubectl create secret generic mssql -n patientping --from-literal=MSSQL_SA_PASSWORD="Aa1$(openssl rand -hex 16)"
kubectl create secret generic db -n patientping --from-literal=DB_PASSWORD="Aa1$(openssl rand -hex 16)"
```

Then wait for the database and install the app:

```bash
kubectl rollout status statefulset/mssql -n patientping --timeout=10m
make app
```

The page is on http://127.0.0.1:30080. `kind delete cluster --name pp` removes everything, the data included.

## Let the cluster follow Git

With [Argo CD](https://argo-cd.readthedocs.io/), nobody runs `make app`: the cluster reads `main` by itself. A merge is the deploy, a revert is the rollback, and a change made by hand is put back.

```bash
make argocd
```

The root Application creates the others from the files in `gitops/`, so a new one only needs a new file there.

A new version is a pull request too. `scripts/bump-tag.sh sha-<commit>` checks that both images exist in ECR, then writes the tag into `values-kind.yaml`.

`values-kind.yaml` names images in a private Amazon ECR registry, so this part needs an AWS login that may read it. `make argocd` first stores a registry password (`make kind-ecr-secret`), then installs Argo CD and applies `gitops/root.yaml`. It can run again at any time. The password lasts 12 hours, and `make kind-ecr-secret` renews it. The namespace comes from `make kind-up`, and the two Secrets of the app are still made by hand, before `make argocd`.

## Watch it

On the local cluster, Argo CD also installs [kube-prometheus-stack](https://github.com/prometheus-community/helm-charts/tree/main/charts/kube-prometheus-stack): Prometheus, Alertmanager and Grafana. Two Secrets are made by hand before `make argocd`, Grafana's login and the address of a Discord webhook, which is read from a file so that it never stands in a command:

```bash
kubectl create namespace monitoring
kubectl create secret generic grafana -n monitoring --from-literal=admin-user=admin --from-literal=admin-password="Aa1$(openssl rand -hex 16)"
kubectl create secret generic discord -n monitoring --from-file=url=<file with the webhook address>
```

What belongs to PatientPing is in [`monitoring/`](monitoring/):

- **`api.yaml` and `worker.yaml`** tell Prometheus which Services to look at. It finds the pods behind them through Kubernetes, so a new pod needs no change.
- **`alerts.yaml`** has the two rules from `patientping`, with one difference. `APIDown` asks whether *no* pod answers: `absent(up{job="api"} == 1)`. The original, `up == 0`, stays silent when the API has no pods at all, because then there is no `up`.
- **`dashboard.yaml`** is made from the JSON file in `patientping`, and Grafana loads it by its label.

```bash
kubectl port-forward -n monitoring svc/monitoring-grafana 3000:80
```

Grafana is then on http://localhost:3000. The chart's own alert rules are switched off, so Discord only hears about PatientPing.

## A cluster on AWS

[`infra/`](infra/) makes an EKS cluster with Terraform and takes it away again. It's a VPC with two public subnets in two zones, Kubernetes 1.37 and two `c7i-flex.large` nodes, from the community modules for [VPC](https://registry.terraform.io/modules/terraform-aws-modules/vpc/aws/6.9.0) and [EKS](https://registry.terraform.io/modules/terraform-aws-modules/eks/aws/21.31.0).

Terraform also installs Argo CD and one root Application, and stops there. Argo CD brings the rest from [`gitops/eks/`](gitops/eks/): SQL Server on an EBS volume, and the app behind a load balancer.

It needs Terraform, short-lived AWS keys in the terminal, and an S3 bucket for the state, named in `backend.tf`. The role that may use `kubectl` is in `eks.tf`.

```bash
cd infra
terraform init
terraform plan -out=tfplan
terraform apply tfplan
aws eks update-kubeconfig --name pp-eks --region us-east-1 --profile pp-admin
```

The two Secrets are the only thing made by hand, with the same two lines as in [Start it](#start-it). From `apply` on nothing to the API's first answer through the load balancer, it took 16 min 6 s.

What's different from the local cluster is in `values-eks.yaml` and `gitops/eks/`:

| | kind | EKS |
|---|---|---|
| Images from ECR | a pull secret that expires after 12 hours | the nodes' IAM role may read ECR, no password |
| SQL Server's disk | a folder on the node | an EBS volume, made by the EBS CSI driver, which has its own role through Pod Identity |
| The page | port 30080 on the laptop | a load balancer, plain HTTP on port 8080 |

The load balancer has no TLS, which is fine only because the cluster lives for an hour and holds test data.

To take it away, first the things the cluster made itself, because Terraform doesn't know them, then the cluster:

```bash
kubectl delete application root -n argocd
kubectl delete pvc data-mssql-0 -n patientping
kubectl get pv   # "No resources found" before the next line
terraform destroy
```

While it's up, it costs about $0.32 an hour: $0.10 for the control plane, the rest for the nodes, the load balancer and the disk. `terraform destroy` has to run in `infra/`. In a folder without `.tf` files it also ends with `Destroy complete!`, but with `0 destroyed`, and the cluster keeps running.

Why the nodes are in public subnets: [ADR 0001](docs/adr/0001-nodes-in-public-subnets.md).

## What's in it

| Where | What |
|---|---|
| [`cluster/kind.yaml`](cluster/kind.yaml) | the local cluster: one control plane and two workers |
| [`charts/patientping/`](charts/patientping/) | the app as a Helm chart. `values.yaml` fits any cluster, `values-kind.yaml` and `values-eks.yaml` run the released images from ECR, and `values-local.yaml` runs images built on the machine, which `make app` and CI use |
| [`gitops/`](gitops/) | the Argo CD Applications: the chart, SQL Server, the monitoring stack and `monitoring/`, and `root.yaml`, which manages them. `eks/` holds the first two for EKS, and its StorageClass |
| [`mssql/`](mssql/) | SQL Server: a StatefulSet and its Service |
| [`monitoring/`](monitoring/) | what Prometheus watches, the alert rules, and the Grafana dashboard |
| [`scripts/bump-tag.sh`](scripts/bump-tag.sh) | changes the image tag for the next pull request |
| [`infra/`](infra/) | the EKS cluster, its network and Argo CD, in Terraform |
| [`Makefile`](Makefile) | `kind-up`, `app`, `argocd`, `kind-ecr-secret`, `lint`, and `migrations`, which copies the SQL files from `patientping` into the chart |
| [`ci.yml`](.github/workflows/ci.yml) | the two checks below |
| [`docs/`](docs/) | the [measurements](docs/results.md), the [decisions](docs/adr/), a [runbook for a pod that isn't running](docs/runbooks/pod-not-running.md) and a [postmortem](docs/postmortems/2026-12-29-network-policy-blocks-api.md) |

## Checks before a merge

`main` only changes through a pull request with both jobs green:

- **`lint`** reads the files: `helm lint`, `helm template` with every values file, shellcheck, actionlint and gitleaks.
- **`chart`** makes a kind cluster on the runner, builds the images, installs everything, and asks `/api/patients` through nginx. A wrong port in the nginx config passes `lint` and every probe, and fails here.

## In numbers

Measured, each with its method in [`docs/results.md`](docs/results.md):

| What | Result |
|---|---|
| From no cluster to a running app, with SQL Server's image downloaded | 3 min 14 s |
| From no cluster to everything from Git: the app, Argo CD, the monitoring | 8 min 30 s |
| A deleted API pod is replaced | in under a second |
| A release whose pods never get ready | stops at its first new pod, and the old pods keep serving |
| SQL Server's pod deleted | ready again after 13 s, with its data |
| SQL Server stopped, then started again | the API is ready again after 27 s, with no restarts |
| All API pods gone | an alert in Discord after 2 min 7 s |
| The app on EKS, from nothing to the first answer through a load balancer | 16 min 6 s |
| EKS upgraded from 1.36 to 1.37 with the app running | the API away for about 53 s, while SQL Server moved to a new node |
| The `chart` job in CI | 2 min 11 s |

## Known limits

This is a platform for practice, with test data only. Before it could hold real patients, these would have to change:

- **Plain HTTP.** The load balancer on EKS has no TLS. It needs a domain and a certificate.
- **Nodes in public subnets.** Only a security group stands between them and the internet. The reasons are in [ADR 0001](docs/adr/0001-nodes-in-public-subnets.md).
- **The EKS API can be reached from any address.** AWS still checks who is asking, but the address isn't limited.
- **SQL Server runs in the cluster, as one pod.** There's no tested backup on EKS, and while the pod moves to another node, the API is away for about a minute. A managed database would take over both.
- **Secrets are made by hand.** They can't be in Git, and nothing brings them into a new cluster yet.
- **No check from the user's side.** Both alerts look at the API from inside the cluster, so they missed a [blocked connection between nginx and the API](docs/postmortems/2026-12-29-network-policy-blocks-api.md).
- **Monitoring only on kind.** The cluster on EKS has none.
