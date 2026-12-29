# Artie BYOC on Azure

This Terraform module creates the resources that [Artie](https://www.artie.com) needs in your Azure subscription. You apply it. Artie gets a keyless login that is admin inside the new AKS cluster. Outside Kubernetes, its own login has one permission: to read the connection details of that cluster. Through Kubernetes, it can also make AKS add nodes, disks and load balancers.

**Versions 0.x are for tests. Do not use them for production.** Artie's sign-in and the optional guardrails are not tested in Azure yet.

## What it creates

- An AKS cluster in your subnet, with a small pool for system pods. AKS adds and removes the other nodes.
- Three managed identities: one for Artie, one for the cluster and one for the nodes
- A federated login that trusts one Artie AWS role with your external ID. No client secret exists.
- Four custom roles, each used on one resource
- A fixed public IP for Artie's HTTPS endpoint
- Only with `audit_log`: a setting that sends the Kubernetes audit log to your Log Analytics workspace
- Only with `subscription_guardrails = true`: two Azure Policy rules on the subscription

AKS makes a second resource group, `<cluster_name>-nodes`, for the nodes, their disks and the load balancer.

The module does not create a virtual network, a subnet or a NAT gateway.

## What each identity can do

| Identity | Permission | On |
|---|---|---|
| `<cluster>-artie-deploy`: Artie signs in as this | `managedClusters/listClusterUserCredential/action`, and all actions inside Kubernetes (`managedClusters/*` data actions) | This cluster |
| `<cluster>-cluster`: AKS runs as this | `subnets/read`, `subnets/join/action` | Your node subnet |
| | `publicIPAddresses/read`, `publicIPAddresses/join/action` | The fixed IP |
| | `userAssignedIdentities/read`, `userAssignedIdentities/assign/action` | The node identity |
| | Contributor, which AKS gives it | The node resource group |
| `<cluster>-node`: nodes and pods can use this | None | |

Artie is admin inside Kubernetes, so it can make the cluster identity act, for example to add a load balancer in the node resource group.

Without the guardrails below, Artie can also give its nodes public IPs.

## Optional guardrails (experimental)

Set `subscription_guardrails = true` to add a second layer. It is off by default, because we have not tested it in Azure yet. A policy applies to everything in the subscription, so use it only in a subscription that holds nothing else.

1. The three identities cannot create or change role grants, role definitions, policies, identities or federated logins.
2. Virtual machines in the subscription cannot have their own public IP. Load balancers are not affected.

The rules still apply if someone gives one of these identities the Contributor role later. They do not protect you from a role that can delete policies, such as Owner, User Access Administrator or Resource Policy Contributor. Never give these identities such a role.

Azure Policy does not check deletes, or actions such as `listKeys`. Azure can need up to 30 minutes before it applies a new policy.

## Audit log

AKS does not keep a Kubernetes audit log by default. To see what Artie changes in the cluster, give the module your Log Analytics workspace:

```
audit_log = { workspace_id = "WORKSPACE_RESOURCE_ID" }
```

The log contains changes and sign-ins. It does not contain `get` and `list` requests. Azure charges for the log. We have not tested this setting in Azure yet.

## Before you start

1. Use a subscription that holds only Artie, and get Owner on it. You do not need a Microsoft Entra administrator. Install the Azure CLI and run `az login`.
2. Register the resource providers. A new subscription does not have them:

   ```
   for p in Microsoft.ContainerService Microsoft.Compute Microsoft.Network Microsoft.ManagedIdentity; do
     az provider register --subscription SUBSCRIPTION_ID --namespace $p --wait
   done
   ```

   If you use `audit_log`, also register `Microsoft.Insights`.

3. Register the host encryption feature, or set `host_encryption = false`:

   ```
   az feature register --subscription SUBSCRIPTION_ID --namespace Microsoft.Compute --name EncryptionAtHost
   ```

   Wait until `az feature show` with the same arguments shows `Registered`. Then register `Microsoft.Compute` again.
4. Create a resource group, a virtual network, and a subnet with a NAT gateway that has a fixed public IP. Give that address to the module in `nat_cidrs`, for example `203.0.113.9/32`. If the subnet has a network security group, allow inbound 443 from the Artie addresses, and 80 from the internet for Let's Encrypt. The cluster uses `10.244.0.0/16` for pods and `172.20.0.0/16` for services. If your network or a database that Artie reads uses these addresses, set `pod_cidr` and `service_cidr` before you install.
5. Find the machine sizes and zones that your subscription can use. If `Standard_D2as_v6` is not free in zones 1, 2 and 3, set `system_pool`:

   ```
   az vm list-skus --subscription SUBSCRIPTION_ID --location REGION --size Standard_D2 --all --output table
   ```

6. Examine the vCPU quota of the region. A new subscription can have a small quota.
7. Install Terraform 1.5 or later.

## Install

1. Copy `examples/complete/main.tf` into an empty folder. Write your values and the values from Artie.
2. Run `terraform init`, then `terraform apply`. It takes about 10 minutes.
3. Send the `send_to_artie` output to Artie.

Keep the Terraform state. You need it for updates and to delete the resources.

Owner on the subscription is not enough for kubectl. Give yourself the role "Azure Kubernetes Service RBAC Cluster Admin" on the cluster, and put your address in `customer_cidrs`.

## Remove Artie's access

Do all the steps. Artie was admin inside Kubernetes, so it was able to make other Kubernetes accounts. Those accounts do not use Azure roles.

1. Set `artie_cidrs = []` and run `terraform apply`. Artie's addresses cannot connect to the cluster API after this.
2. Delete the role assignment of `<cluster>-artie-deploy` on the cluster. Azure applies this in about 10 minutes. Do not delete only the identity: a token that exists can stay valid for up to one day.
3. Delete the federated login:

   ```
   az identity federated-credential delete --subscription SUBSCRIPTION_ID --resource-group RESOURCE_GROUP --identity-name CLUSTER_NAME-artie-deploy --name artie-aws
   ```

4. Examine the accounts in the cluster. Delete the role bindings and service accounts that Artie made:

   ```
   kubectl get clusterrolebindings,rolebindings,serviceaccounts --all-namespaces
   ```

Do not run `terraform apply` after step 2: it makes the role assignment and the federated login again.

Artie's software continues to run in the cluster. To stop it, and to be sure that no access stays, delete the cluster.

## Delete

1. Artie removes its software from the cluster.
2. Run `terraform destroy`. It takes about 10 minutes. This also deletes the node resource group and all the disks in it.

Terraform can show "Still destroying" for the custom roles for about 8 minutes. This is normal. Let it finish.

## Inputs and outputs

See `variables.tf` and `outputs.tf`.
