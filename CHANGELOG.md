# Changelog

## 1.0.0

First version for production. The module is the same as 0.1.1.

Tested in Azure:

- Install from the registry, and a second plan with no changes
- Artie signs in without a client secret and deploys to the cluster. Azure refuses the same sign-in with the external ID of a different customer.
- `artie_cidrs = []` stops Artie's connection to the cluster API
- `audit_log` records what Artie changes in the cluster
- Kafka on Azure disks keeps all its messages when a broker stops, and pods on different nodes share an Azure Files volume
- A full Artie pipeline from Postgres to Postgres on this cluster: a first copy of 1,000 rows, then 500 inserts, 100 updates and 50 deletes. All values in the source and the destination are the same.
- `terraform destroy` deletes everything, the node resource group included

Not tested yet:

- `subscription_guardrails = true`. It is experimental and off by default.
- An install in a new subscription. Our tests used one resource group in a subscription that we already had.

## 0.1.1

- `artie_cidrs` can be empty, to keep Artie away from the cluster API. The README gives all the steps to remove Artie's access.
- `artie_cidrs`, `customer_cidrs` and `nat_cidrs` accept only IPv4 ranges of /8 or smaller.
- New `audit_log` input: send the Kubernetes audit log to your Log Analytics workspace. Not tested in Azure yet.

## 0.1.0

- First version, for tests only. A test install of an earlier build made the cluster, added nodes, served traffic on the fixed IP and deleted everything. Not tested yet: sign-in as Artie, and the optional guardrails, which are off by default.
