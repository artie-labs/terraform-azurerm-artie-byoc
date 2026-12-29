# Guardrails, off by default. A second layer on top of the narrow roles in deploy.tf and identities.tf: it still holds
# when someone grants one of these identities Contributor later. It does not hold against a role that can delete
# policies, such as Owner. Azure Policy checks every create and update in the subscription, also in the group that AKS
# makes for its nodes. It does not check deletes or actions such as listing keys.
#
# Terraform creates these before the cluster and before Artie can sign in, so a missing permission stops the install
# early. Azure can need up to half an hour before it enforces a new policy.
locals {
  guardrails = {
    access = {
      name        = "Artie identities cannot give access"
      description = "Artie's, the cluster's and the nodes' identities cannot create or change role grants, role definitions, policies, identities or federated logins."
      rule = {
        allOf = [
          {
            anyOf = [
              { field = "type", like = "Microsoft.Authorization/*" },
              { field = "type", like = "Microsoft.ManagedIdentity/*" },
            ]
          },
          {
            # tryGet, because a caller without this claim would otherwise be an error, and Azure denies on errors.
            value = "[tryGet(requestContext().identity, 'http://schemas.microsoft.com/identity/claims/objectidentifier')]"
            in = [
              azurerm_user_assigned_identity.deploy.principal_id,
              azurerm_user_assigned_identity.cluster.principal_id,
              azurerm_user_assigned_identity.node.principal_id,
            ]
          },
        ]
      }
    }

    # Artie is admin inside Kubernetes and could ask for nodes with a public IP. Load balancers are not affected.
    node-ip = {
      name        = "Artie nodes have no public IP"
      description = "Virtual machines cannot have their own public IP."
      rule = {
        anyOf = [
          {
            allOf = [
              { field = "type", equals = "Microsoft.Network/networkInterfaces" },
              {
                count = {
                  field = "Microsoft.Network/networkInterfaces/ipConfigurations[*]"
                  where = { field = "Microsoft.Network/networkInterfaces/ipConfigurations[*].publicIPAddress", exists = "true" }
                }
                greater = 0
              },
            ]
          },
          {
            allOf = [
              { field = "type", equals = "Microsoft.Compute/virtualMachineScaleSets" },
              {
                count = {
                  field = "Microsoft.Compute/virtualMachineScaleSets/virtualMachineProfile.networkProfile.networkInterfaceConfigurations[*].ipConfigurations[*]"
                  where = { field = "Microsoft.Compute/virtualMachineScaleSets/virtualMachineProfile.networkProfile.networkInterfaceConfigurations[*].ipConfigurations[*].publicIPAddressConfiguration", exists = "true" }
                }
                greater = 0
              },
            ]
          },
        ]
      }
    }
  }
}

resource "azurerm_policy_definition" "guardrail" {
  for_each = { for k, g in local.guardrails : k => g if var.subscription_guardrails }

  name         = "artie-${each.key}-${random_id.suffix.hex}"
  display_name = each.value.name
  description  = each.value.description
  policy_type  = "Custom"
  mode         = "All"
  policy_rule  = jsonencode({ if = each.value.rule, then = { effect = "deny" } })
}

resource "azurerm_subscription_policy_assignment" "guardrail" {
  for_each = azurerm_policy_definition.guardrail

  name                 = each.value.name
  display_name         = each.value.display_name
  subscription_id      = "/subscriptions/${data.azurerm_client_config.current.subscription_id}"
  policy_definition_id = each.value.id
}

# Everything Artie can use waits for this.
resource "terraform_data" "guardrails" {
  depends_on = [azurerm_subscription_policy_assignment.guardrail]
}
