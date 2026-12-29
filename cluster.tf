# The customer applies this module in their own subscription. It creates everything Artie needs but must not control:
# the identities, their permissions, the cluster and the static IP. Artie then installs its software inside the cluster
# with the deploy identity, which is admin only inside Kubernetes.

data "azurerm_client_config" "current" {}

locals {
  resource_group_id = "/subscriptions/${data.azurerm_client_config.current.subscription_id}/resourceGroups/${var.resource_group_name}"
}

resource "azurerm_kubernetes_cluster" "cluster" {
  name                = var.cluster_name
  location            = var.location
  resource_group_name = var.resource_group_name
  # AKS makes this second group for the nodes, their disks and the load balancer. It deletes it with the cluster.
  node_resource_group = "${var.cluster_name}-nodes"
  dns_prefix          = var.cluster_name
  sku_tier            = "Standard"

  # No local admin account. It is a certificate that nobody can take back.
  local_account_disabled = true
  # Run command would run pods for anyone with that Azure permission, past the API address list.
  run_command_enabled = false
  # AKS turns this on for new versions and does not allow turning it off.
  oidc_issuer_enabled = true

  # AKS upgrades the cluster and nodes. Artie needs no upgrade permission.
  automatic_upgrade_channel = "stable"
  node_os_upgrade_channel   = "NodeImage"

  azure_active_directory_role_based_access_control {
    azure_rbac_enabled = true
    tenant_id          = data.azurerm_client_config.current.tenant_id
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.cluster.id]
  }

  kubelet_identity {
    client_id                 = azurerm_user_assigned_identity.node.client_id
    object_id                 = azurerm_user_assigned_identity.node.principal_id
    user_assigned_identity_id = azurerm_user_assigned_identity.node.id
  }

  # AKS adds and removes nodes. Artie picks machines inside Kubernetes and gets no node pool permission.
  node_provisioning_profile {
    mode = "Auto"
  }

  default_node_pool {
    name                         = "system"
    vm_size                      = var.system_pool.vm_size
    zones                        = var.system_pool.zones
    node_count                   = var.system_pool.node_count
    vnet_subnet_id               = var.subnet_id
    only_critical_addons_enabled = true
    host_encryption_enabled      = var.host_encryption
    node_public_ip_enabled       = false
    # Lets a change of vm_size or zones replace the pool, not the cluster.
    temporary_name_for_rotation = "systemtmp"

    upgrade_settings {
      max_surge = "10%"
    }
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = "cilium"
    network_policy      = "cilium"
    load_balancer_sku   = "standard"
    outbound_type       = "userAssignedNATGateway"
    pod_cidr            = var.pod_cidr
    service_cidr        = var.service_cidr
    dns_service_ip      = cidrhost(var.service_cidr, 10)
  }

  api_server_access_profile {
    authorized_ip_ranges = distinct(concat(var.artie_cidrs, var.customer_cidrs, var.nat_cidrs))
  }

  # The cluster needs its subnet, IP and node identity from the first minute.
  depends_on = [azurerm_role_assignment.cluster, terraform_data.guardrails]
}

# What people and programs change in the cluster (kube-audit-admin), and who signs in (guard).
resource "azurerm_monitor_diagnostic_setting" "audit" {
  count = var.audit_log == null ? 0 : 1

  name                       = "artie-audit"
  target_resource_id         = azurerm_kubernetes_cluster.cluster.id
  log_analytics_workspace_id = var.audit_log.workspace_id

  enabled_log {
    category = "kube-audit-admin"
  }
  enabled_log {
    category = "guard"
  }
}

# The HTTPS endpoint that Artie's control plane calls. Artie points a Kubernetes load balancer at it. In a region with
# availability zones Azure makes it zone-redundant.
resource "azurerm_public_ip" "endpoint" {
  name                = "${var.cluster_name}-endpoint"
  location            = var.location
  resource_group_name = var.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
}
