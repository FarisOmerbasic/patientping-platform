# Runbook: a pod isn't running

- **Alert / trigger:** a page or the API doesn't answer, `kubectl rollout status` doesn't finish, or `kubectl get pods` shows a pod that isn't `1/1 Running`
- **Severity:** critical when no pod of a Deployment is ready, warning when the old pods still serve
- **Owner:** Faris
- **Last tested:** 2026-12-21, and the blocked connection on 2026-12-29, on the kind cluster (Kubernetes v1.37.0)

## Symptom
Users get no page at all when every `web` pod is down, or a 502 under `/api/` when every `api` pod is. When only a new release is broken, users notice nothing, because the old pods keep serving.

## Quick checks (in order)
1. `kubectl get pods -n patientping`: good is `1/1`, `Running` and a `RESTARTS` that stays the same. `STATUS` shows only this moment, so a crashing pod can say `Running`: `RESTARTS` going up is the steady sign.
2. **The container never ran** (`Pending`, `ContainerCreating`, `ErrImagePull`, `ImagePullBackOff`): `kubectl describe pod <pod> -n patientping | tail`. The cause is in `Events:`, at the bottom, and there is no log yet.
3. **It ran and died** (`RESTARTS` goes up): `kubectl logs <pod> -n patientping --previous`, then `kubectl describe pod <pod> -n patientping | grep -A 5 'Last State'` for the reason and the exit code. `--previous` is the container before the newest one. While the pod waits for its next try, the newest one is the one that crashed, so plain `kubectl logs` shows it.
4. **It runs but isn't ready** (`Running`, `0/1`, `RESTARTS` 0): the same `describe ... | tail`. An `Unhealthy` event says what the readiness probe got back.
5. **All pods are fine:** `kubectl describe endpointslice -n patientping -l kubernetes.io/service-name=api` shows which pods the Service sends traffic to.
6. **The Service has ready pods too, and users still wait:** `kubectl logs deploy/web -n patientping | grep '\[error\]'` shows how nginx failed. `connection refused` means nothing listens on that port. `timed out ... while connecting` means the connection is blocked on the way: look for a policy with `kubectl get networkpolicy -n patientping`.

Events are kept for one hour, so read them early.

## Likely causes and fixes
| Status | Where the cause is written, and by what | Example seen | Fix |
|---|---|---|---|
| `Pending` | `Events:`, `FailedScheduling`, from the scheduler | `0/3 nodes are available: 1 node(s) had untolerated taint(s), 2 Insufficient cpu`, for a request of 100 CPUs | a request that fits on a node, or a bigger node |
| `ErrImagePull`, `ImagePullBackOff` | `Events:`, `Failed`, from the kubelet | `docker.io/library/busybox:1.99: not found` | a tag that exists |
| `ContainerCreating` that doesn't end | `Events:`, `FailedMount`, from the kubelet | `configmap "web-nginx" not found` | `make app`. The kubelet retries the mount by itself, so the pods don't need a restart |
| `Error`, `CrashLoopBackOff` | the crashed container's log, from the app itself | `panic: cannot reach database at mssql:1433`, exit code 2 | what the log names |
| `OOMKilled`, `CrashLoopBackOff` | `Last State`, `Reason: OOMKilled`, exit code 137. The log says nothing, because SIGKILL leaves no time to write | `tail /dev/zero` with a 16Mi limit | a higher memory limit, or less memory used |
| `Running`, `0/1` | `Events:`, `Unhealthy`, from the kubelet | `HTTP probe failed with statuscode: 404`, for a probe on `/ready` instead of `/readyz` | the probe's path or port, or what the page checks |
| `1/1 Running`, but `/api/` ends in a `504` after 60 s | nginx's log, `upstream timed out ... while connecting` | the policy `api-metrics` let only the namespace `monitoring` in | `kubectl describe networkpolicy <name> -n patientping` shows who may connect. Save it with `-o yaml`, then delete it, or add `web` through a pull request |

## Looking inside
The API's image has no shell, so `kubectl exec ... -- sh` fails with `executable file not found`. `kubectl debug` puts a temporary container with tools next to it, in the same pod:

```bash
kubectl debug -it <pod> -n patientping --image=busybox:1.37 --target=api
```

It shares the pod's network, so `wget -qO- localhost:8080/healthz` asks the API directly, and `--target` shows the API's processes in `ps`. Everything typed there is recorded in the container's logs, so never type a password. The temporary container stays listed until the pod is replaced.

## Escalation / rollback
- The cluster lost or changed something: with Argo CD, it puts back what `main` has within seconds, deleted objects included. Without it, `make app` does the same.
- A new release is broken: with Argo CD, revert the pull request. Without it, `helm history patientping -n patientping` lists the revisions and `helm rollback patientping <revision> -n patientping` goes back to a good one, with every object and value of the release. Then revert the change in Git, because the next `helm upgrade` would roll it out again.

Then check from outside, the way users come in. Good is `200`:

```bash
curl -s -o /dev/null -w '%{http_code}\n' 127.0.0.1:30080/api/patients
```

## Prevention
- `helm template patientping charts/patientping -f charts/patientping/values-kind.yaml | kubectl diff -n patientping -f -` compares the chart with the cluster: no output and exit code 0 when they match, exit code 1 when something is missing or different. A deleted ConfigMap breaks nothing at first, because running pods keep the files they mounted. It breaks the next pod that starts, so the diff finds it before users do.
- A readiness probe on every Deployment stops a bad release at its first new pod.
- The CI job `chart` installs the chart on a new kind cluster and asks `/api/patients` through nginx on every pull request, so a wrong address between two healthy services is found before the merge.
