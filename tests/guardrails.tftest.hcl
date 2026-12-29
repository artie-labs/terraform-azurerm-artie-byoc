mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      subscription_id = "11111111-1111-4111-8111-111111111111"
      tenant_id       = "22222222-2222-4222-8222-222222222222"
    }
  }
  mock_resource "azurerm_user_assigned_identity" {
    defaults = {
      id           = "/subscriptions/11111111-1111-4111-8111-111111111111/resourceGroups/artie/providers/Microsoft.ManagedIdentity/userAssignedIdentities/mock"
      client_id    = "33333333-3333-4333-8333-333333333333"
      principal_id = "44444444-4444-4444-8444-444444444444"
    }
  }
  mock_resource "azurerm_public_ip" {
    defaults = { id = "/subscriptions/11111111-1111-4111-8111-111111111111/resourceGroups/artie/providers/Microsoft.Network/publicIPAddresses/mock" }
  }
  mock_resource "azurerm_kubernetes_cluster" {
    defaults = { id = "/subscriptions/11111111-1111-4111-8111-111111111111/resourceGroups/artie/providers/Microsoft.ContainerService/managedClusters/mock" }
  }
  mock_resource "azurerm_role_definition" {
    defaults = { role_definition_resource_id = "/subscriptions/11111111-1111-4111-8111-111111111111/providers/Microsoft.Authorization/roleDefinitions/55555555-5555-4555-8555-555555555555" }
  }
  mock_resource "azurerm_policy_definition" {
    defaults = { id = "/subscriptions/11111111-1111-4111-8111-111111111111/providers/Microsoft.Authorization/policyDefinitions/mock" }
  }
}

# Three different IDs, so a missing one shows.
override_resource {
  target = azurerm_user_assigned_identity.deploy
  values = { id = "/subscriptions/11111111-1111-4111-8111-111111111111/resourceGroups/artie/providers/Microsoft.ManagedIdentity/userAssignedIdentities/deploy", principal_id = "00000000-0000-4000-8000-00000000000d", client_id = "33333333-3333-4333-8333-333333333333" }
}
override_resource {
  target = azurerm_user_assigned_identity.cluster
  values = { id = "/subscriptions/11111111-1111-4111-8111-111111111111/resourceGroups/artie/providers/Microsoft.ManagedIdentity/userAssignedIdentities/cluster", principal_id = "00000000-0000-4000-8000-00000000000c", client_id = "33333333-3333-4333-8333-333333333333" }
}
override_resource {
  target = azurerm_user_assigned_identity.node
  values = { id = "/subscriptions/11111111-1111-4111-8111-111111111111/resourceGroups/artie/providers/Microsoft.ManagedIdentity/userAssignedIdentities/node", principal_id = "00000000-0000-4000-8000-00000000000e", client_id = "33333333-3333-4333-8333-333333333333" }
}

variables {
  resource_group_name = "artie"
  location            = "eastus2"
  cluster_name        = "artie"
  subnet_id           = "/subscriptions/11111111-1111-4111-8111-111111111111/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/v/subnets/nodes"
  nat_cidrs           = ["203.0.113.9/32"]
  artie_cidrs         = ["198.51.100.1/32"]
  artie_issuer        = "https://example.tokens.sts.global.api.aws"
  artie_principal_arn = "arn:aws:iam::111122223333:role/artie-azure-sign-in"
  external_id         = "aaaaaaaa-0000-4000-8000-000000000001"
}

run "on_by_default_for_the_whole_subscription" {
  assert {
    condition     = toset(keys(azurerm_subscription_policy_assignment.guardrail)) == toset(["access", "node-ip"])
    error_message = "Both guardrails must be on by default."
  }
  assert {
    condition     = alltrue([for a in azurerm_subscription_policy_assignment.guardrail : a.subscription_id == "/subscriptions/11111111-1111-4111-8111-111111111111"])
    error_message = "The guardrails must cover the subscription, or they miss the node resource group."
  }
  assert {
    condition     = alltrue([for d in azurerm_policy_definition.guardrail : jsondecode(d.policy_rule).then.effect == "deny" && d.mode == "All"])
    error_message = "The guardrails must deny, not only report."
  }
}

run "all_three_identities_are_listed" {
  assert {
    condition = toset(jsondecode(azurerm_policy_definition.guardrail["access"].policy_rule).if.allOf[1].in) == toset([
      "00000000-0000-4000-8000-00000000000d", "00000000-0000-4000-8000-00000000000c", "00000000-0000-4000-8000-00000000000e",
    ])
    error_message = "The access guardrail must list the deploy, cluster and node identities."
  }
  assert {
    condition     = toset([for c in jsondecode(azurerm_policy_definition.guardrail["access"].policy_rule).if.allOf[0].anyOf : c.like]) == toset(["Microsoft.Authorization/*", "Microsoft.ManagedIdentity/*"])
    error_message = "The access guardrail must cover role grants and identities."
  }
}

run "can_be_off" {
  variables { subscription_guardrails = false }
  assert {
    condition     = length(azurerm_policy_definition.guardrail) == 0 && length(azurerm_subscription_policy_assignment.guardrail) == 0
    error_message = "With subscription_guardrails = false there must be no subscription-wide resources."
  }
}
