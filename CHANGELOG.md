# Changelog

## 0.1.1

- `artie_cidrs` can be empty, to keep Artie away from the cluster API. The README gives all the steps to remove Artie's access.
- `artie_cidrs`, `customer_cidrs` and `nat_cidrs` accept only IPv4 ranges of /8 or smaller.
- New `audit_log` input: send the Kubernetes audit log to your Log Analytics workspace. Not tested in Azure yet.

## 0.1.0

- First version, for tests only. A test install of an earlier build made the cluster, added nodes, served traffic on the fixed IP and deleted everything. Not tested yet: sign-in as Artie, and the optional guardrails, which are off by default.
