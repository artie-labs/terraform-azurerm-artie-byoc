# Artie uses this identity. In Azure it can only get the connection details of this one cluster. It is admin only inside
# Kubernetes. To cut Artie off, all of these are needed, because an admin can make other Kubernetes accounts: set
# artie_cidrs to [], delete azurerm_role_assignment.deploy and azurerm_federated_identity_credential.artie_aws, and remove
# the role bindings and service accounts that Artie made. Deleting only the identity leaves a token that lives up to a day.
resource "azurerm_user_assigned_identity" "deploy" {
  name                = "${var.cluster_name}-artie-deploy"
  location            = var.location
  resource_group_name = var.resource_group_name
}

# Keyless sign-in: Artie's AWS role gets short-lived tokens for the deploy identity, and no client secret exists. Artie
# uses the same role for every customer, so the token must also carry this customer's external ID in its audience.
resource "azurerm_federated_identity_credential" "artie_aws" {
  name                      = "artie-aws"
  user_assigned_identity_id = azurerm_user_assigned_identity.deploy.id
  issuer                    = var.artie_issuer
  subject                   = var.artie_principal_arn
  audience                  = ["api://AzureADTokenExchange/${var.external_id}"]
  depends_on                = [terraform_data.guardrails]
}

resource "azurerm_role_definition" "deploy" {
  name              = "Artie deploy ${random_id.suffix.hex}"
  description       = "Get the connection details of the Artie cluster, and be admin inside Kubernetes."
  scope             = local.resource_group_id
  assignable_scopes = [local.resource_group_id]

  permissions {
    actions      = ["Microsoft.ContainerService/managedClusters/listClusterUserCredential/action"]
    data_actions = ["Microsoft.ContainerService/managedClusters/*"]
  }
}

resource "azurerm_role_assignment" "deploy" {
  scope              = azurerm_kubernetes_cluster.cluster.id
  role_definition_id = azurerm_role_definition.deploy.role_definition_resource_id
  principal_id       = azurerm_user_assigned_identity.deploy.principal_id
  principal_type     = "ServicePrincipal"
}
