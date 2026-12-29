# The common keys are the same in every cloud. Values that only one cloud has are in cloud_specific.
output "send_to_artie" {
  description = "Send these values to Artie."
  value = {
    cloud           = "azure"
    account         = data.azurerm_client_config.current.subscription_id
    region          = var.location
    cluster_name    = azurerm_kubernetes_cluster.cluster.name
    deploy_identity = azurerm_user_assigned_identity.deploy.client_id
    state_bucket    = null
    pod_identities  = {}
    cloud_specific = {
      tenant_id        = data.azurerm_client_config.current.tenant_id
      resource_group   = var.resource_group_name
      endpoint_ip_name = azurerm_public_ip.endpoint.name
      endpoint_ip      = azurerm_public_ip.endpoint.ip_address
    }
  }
}

output "node_resource_group" {
  description = "The second resource group, which AKS makes for the nodes, disks and load balancer. Add it to your budget."
  value       = azurerm_kubernetes_cluster.cluster.node_resource_group
}
