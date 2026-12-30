# Postmortem: a network policy kept nginx away from the API (2026-12-29)

- **Status:** final
- **Severity:** SEV-1 if it were production, because nobody could see any patient. This was a practice incident on the local kind cluster, with the cause unknown to the person on call
- **Duration:** 00:14
- **Author:** Faris

Blameless: focus on systems and process, not people.

## Summary
A `NetworkPolicy` that was applied by hand allowed only the namespace `monitoring` to connect to the API. The page still opened, but nginx could no longer reach the API, so no patients were shown. No alert fired, and Argo CD said `Synced` and `Healthy`. nginx's log led to the policy, and deleting it brought the API back at once.

## Impact
- Every request under `/api/` waited 60 seconds and then got a `504`, for 13 min 37 s.
- The page itself kept answering, because nginx serves it without the API.
- No data was lost. The worker and SQL Server were not affected.

## Timeline (UTC)
| Time | Event |
|---|---|
| 20:04:21 | Fault: the policy `api-metrics` is applied by hand |
| 20:05:26 | nginx logs the first `upstream timed out (110: Operation timed out) while connecting to upstream` |
| 20:06:32 | Detected: a user reports that the page opens and the patients never load. No alert |
| 20:07 to 20:09 | All pods are `1/1 Running` with 0 restarts, and the Service `api` has two ready addresses |
| 20:12:30 | nginx's log is read. It timed out while connecting, so something blocks the connection on the way |
| 20:13:00 | The policy is found with `kubectl get networkpolicy`. It is 8 minutes old |
| 20:16:41 | Root cause identified: the policy lets in only `monitoring`, and `web` isn't on its list |
| 20:17:58 | Resolved: a copy of the policy is saved, the policy is deleted, and `/api/patients` answers `200` again |

Time to detect: 2 min 11 s, by a user. Time to fix: 11 min 26 s from then.

## Root cause
A pod with no `NetworkPolicy` accepts connections from everywhere. As soon as a policy for incoming traffic selects it, only what the policy lists may connect, and everything else is dropped without an answer. `api-metrics` selected the API's pods and listed one source: pods in the namespace `monitoring`, on port 8080. nginx runs in `patientping`, so its connections were dropped.

1. Why did no patients load? Because nginx couldn't connect to the API and gave up after 60 seconds.
2. Why couldn't it connect? Because a network policy dropped its connections.
3. Why did the policy drop them? Because it listed only Prometheus's namespace, and `web` was missing.
4. Why did nobody see that before the users? Because it was applied by hand, with no pull request and no test.
5. Why did no tool report it? Because each one looked somewhere else:
   - `APIDown` asks whether Prometheus gets an answer from the API, and Prometheus was on the list.
   - `HighErrorRate` reads the errors that the API counts itself, and the requests never reached the API.
   - Argo CD compares only the objects that Git lists, so an extra object isn't a difference.

## What went well, what went poorly, where we got lucky
- **Went well:**
  - The search went along the request's way: the pods, the Service, nginx's log.
  - The guess ("it gets blocked on the way") came before any change.
  - A copy of the policy was saved before it was deleted.
- **Went poorly:**
  - A user noticed it, not an alert.
  - The runbook ended at "all pods are fine", and had nothing about a blocked connection.
  - Several minutes went to the exact form of `kubectl describe networkpolicy`.
- **Got lucky:**
  - It was reported after 2 minutes. At night, nobody would have noticed.

## Action items
| Action | Type (prevent / detect / mitigate) | Issue |
|---|---|---|
| Network policies come through a pull request. The CI job `chart` asks `/api/patients` through nginx on a new cluster, so a policy without `web` turns it red | prevent | open, with the first policy in the chart |
| A check from the user's side: ask `/api/patients` through nginx every few seconds, and alert when it isn't `200` for a minute (Blackbox Exporter) | detect | open |
| The runbook `pod-not-running.md` says what to do when all pods are fine and nginx times out | mitigate | this PR |
