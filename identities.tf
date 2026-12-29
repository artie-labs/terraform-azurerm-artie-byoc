# Custom role names are unique in the whole Entra tenant, so each install gets a new suffix.
resource "random_id" "suffix" {
  byte_length = 2
}

# AKS itself runs as this identity. AKS gives it Contributor on the node resource group. Artie is admin inside
# Kubernetes and can make it act, for example by adding a load balancer, so outside that group it gets only the three
# grants below.
resource "azurerm_user_assigned_identity" "cluster" {
  name                = "${var.cluster_name}-cluster"
  location            = var.location
  resource_group_name = var.resource_group_name
}

# Nodes run as this identity, and every pod can get its token. It must never have a role.
resource "azurerm_user_assigned_identity" "node" {
  name                = "${var.cluster_name}-node"
  location            = var.location
  resource_group_name = var.resource_group_name
}

locals {
  # The subnet can be in another resource group, and a role can only be used inside the group it is made for.
  subnet_resource_group_id = join("/", slice(split("/", var.subnet_id), 0, 5))

  cluster_roles = {
    subnet = {
      description = "Put nodes and load balancers in the Artie subnet."
      actions     = ["Microsoft.Network/virtualNetworks/subnets/read", "Microsoft.Network/virtualNetworks/subnets/join/action"]
      made_for    = local.subnet_resource_group_id
      used_on     = var.subnet_id
    }
    endpoint = {
      description = "Attach the Artie endpoint IP to a load balancer."
      actions     = ["Microsoft.Network/publicIPAddresses/read", "Microsoft.Network/publicIPAddresses/join/action"]
      made_for    = local.resource_group_id
      used_on     = azurerm_public_ip.endpoint.id
    }
    node-identity = {
      description = "Start nodes that run as the Artie node identity."
      actions     = ["Microsoft.ManagedIdentity/userAssignedIdentities/read", "Microsoft.ManagedIdentity/userAssignedIdentities/assign/action"]
      made_for    = local.resource_group_id
      used_on     = azurerm_user_assigned_identity.node.id
    }
  }
}

resource "azurerm_role_definition" "cluster" {
  for_each = local.cluster_roles

  name              = "Artie cluster ${each.key} ${random_id.suffix.hex}"
  description       = each.value.description
  scope             = each.value.made_for
  assignable_scopes = [each.value.made_for]

  permissions {
    actions = each.value.actions
  }
}

resource "azurerm_role_assignment" "cluster" {
  for_each = local.cluster_roles

  scope              = each.value.used_on
  role_definition_id = azurerm_role_definition.cluster[each.key].role_definition_resource_id
  principal_id       = azurerm_user_assigned_identity.cluster.principal_id
  principal_type     = "ServicePrincipal"
}
