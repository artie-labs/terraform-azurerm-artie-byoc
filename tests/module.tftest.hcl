# Offline: the Azure provider is a mock, so these check what we ask for, not what Azure accepts.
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

variables {
  resource_group_name = "artie"
  location            = "eastus2"
  cluster_name        = "artie"
  subnet_id           = "/subscriptions/11111111-1111-4111-8111-111111111111/resourceGroups/network/providers/Microsoft.Network/virtualNetworks/v/subnets/nodes"
  nat_cidrs           = ["203.0.113.9/32"]
  artie_cidrs         = ["198.51.100.1/32"]
  customer_cidrs      = ["198.51.100.2/32"]
  artie_issuer        = "https://example.tokens.sts.global.api.aws"
  artie_principal_arn = "arn:aws:iam::111122223333:role/artie-azure-sign-in"
  external_id         = "aaaaaaaa-0000-4000-8000-000000000001"
}

run "cluster_is_locked_down" {
  assert {
    condition     = azurerm_kubernetes_cluster.cluster.local_account_disabled && !azurerm_kubernetes_cluster.cluster.run_command_enabled
    error_message = "Local accounts and run command must be off."
  }
  assert {
    condition     = azurerm_kubernetes_cluster.cluster.azure_active_directory_role_based_access_control[0].azure_rbac_enabled
    error_message = "Azure must decide who is Kubernetes admin."
  }
  assert {
    condition     = toset(azurerm_kubernetes_cluster.cluster.api_server_access_profile[0].authorized_ip_ranges) == toset(["198.51.100.1/32", "198.51.100.2/32", "203.0.113.9/32"])
    error_message = "The API must be open only to Artie, the customer and the NAT gateway."
  }
  assert {
    condition     = !azurerm_kubernetes_cluster.cluster.default_node_pool[0].node_public_ip_enabled && azurerm_kubernetes_cluster.cluster.network_profile[0].outbound_type == "userAssignedNATGateway"
    error_message = "Nodes must be private and leave through the customer's NAT gateway."
  }
  assert {
    condition     = azurerm_kubernetes_cluster.cluster.default_node_pool[0].host_encryption_enabled && azurerm_kubernetes_cluster.cluster.node_provisioning_profile[0].mode == "Auto"
    error_message = "Host encryption and node autoprovisioning must be on."
  }
  assert {
    condition     = azurerm_kubernetes_cluster.cluster.node_resource_group == "artie-nodes" && output.node_resource_group == "artie-nodes"
    error_message = "The node resource group must have a name the customer can predict."
  }
}

run "artie_can_only_reach_the_cluster" {
  assert {
    condition     = toset(azurerm_role_definition.deploy.permissions[0].actions) == toset(["Microsoft.ContainerService/managedClusters/listClusterUserCredential/action"])
    error_message = "Artie's role must hold one Azure action."
  }
  assert {
    condition     = toset(azurerm_role_definition.deploy.permissions[0].data_actions) == toset(["Microsoft.ContainerService/managedClusters/*"])
    error_message = "Artie's role must be admin only inside Kubernetes."
  }
  assert {
    condition     = azurerm_role_assignment.deploy.scope == azurerm_kubernetes_cluster.cluster.id
    error_message = "Artie's role must be on the cluster, not the group."
  }
  assert {
    condition     = azurerm_federated_identity_credential.artie_aws.audience[0] == "api://AzureADTokenExchange/aaaaaaaa-0000-4000-8000-000000000001" && length(azurerm_federated_identity_credential.artie_aws.audience) == 1
    error_message = "The audience must hold this customer's ID and nothing else."
  }
  assert {
    condition     = azurerm_federated_identity_credential.artie_aws.subject == var.artie_principal_arn && azurerm_federated_identity_credential.artie_aws.issuer == var.artie_issuer
    error_message = "Only Artie's role may sign in."
  }
}

run "cluster_identity_is_narrow" {
  assert {
    condition = toset(flatten([for r in azurerm_role_definition.cluster : r.permissions[0].actions])) == toset([
      "Microsoft.Network/virtualNetworks/subnets/read",
      "Microsoft.Network/virtualNetworks/subnets/join/action",
      "Microsoft.Network/publicIPAddresses/read",
      "Microsoft.Network/publicIPAddresses/join/action",
      "Microsoft.ManagedIdentity/userAssignedIdentities/read",
      "Microsoft.ManagedIdentity/userAssignedIdentities/assign/action",
    ])
    error_message = "The cluster identity has an action that is not in the list."
  }
  assert {
    condition     = azurerm_role_assignment.cluster["subnet"].scope == var.subnet_id && azurerm_role_assignment.cluster["endpoint"].scope == azurerm_public_ip.endpoint.id && azurerm_role_assignment.cluster["node-identity"].scope == azurerm_user_assigned_identity.node.id
    error_message = "Each grant must be on one resource."
  }
  assert {
    condition     = endswith(azurerm_role_definition.cluster["subnet"].scope, "/resourceGroups/network")
    error_message = "The subnet role must be made in the subnet's own resource group."
  }
}

run "settings_can_change" {
  variables {
    system_pool     = { vm_size = "Standard_D2s_v6", zones = ["1", "2"], node_count = 2 }
    host_encryption = false
    customer_cidrs  = []
  }
  assert {
    condition     = azurerm_kubernetes_cluster.cluster.default_node_pool[0].vm_size == "Standard_D2s_v6" && toset(azurerm_kubernetes_cluster.cluster.default_node_pool[0].zones) == toset(["1", "2"]) && !azurerm_kubernetes_cluster.cluster.default_node_pool[0].host_encryption_enabled
    error_message = "The customer must be able to choose the machine size, zones and host encryption."
  }
}

run "refuses_an_open_api" {
  command = plan
  variables { artie_cidrs = [] }
  expect_failures = [var.artie_cidrs]
}

run "refuses_the_whole_internet" {
  command = plan
  variables { customer_cidrs = ["0.0.0.0/0"] }
  expect_failures = [var.customer_cidrs]
}

run "refuses_no_nat_address" {
  command = plan
  variables { nat_cidrs = [] }
  expect_failures = [var.nat_cidrs]
}

run "refuses_an_uppercase_id" {
  command = plan
  variables { external_id = "AAAAAAAA-0000-4000-8000-000000000001" }
  expect_failures = [var.external_id]
}

run "refuses_an_address_with_no_range" {
  command = plan
  variables { nat_cidrs = ["203.0.113.9"] }
  expect_failures = [var.nat_cidrs]
}

run "takes_a_nat_prefix" {
  variables { nat_cidrs = ["203.0.113.16/28"] }
  assert {
    condition     = contains(azurerm_kubernetes_cluster.cluster.api_server_access_profile[0].authorized_ip_ranges, "203.0.113.16/28")
    error_message = "A NAT gateway with a public IP prefix must work."
  }
}
