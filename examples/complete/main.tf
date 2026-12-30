# Copy this file, edit it, then follow the README of the module.

terraform {
  required_version = ">= 1.5"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 5.0"
    }
  }

  # Recommended: keep the Terraform state in your own storage account.
  # backend "azurerm" {
  #   resource_group_name  = "your-terraform-state-group"
  #   storage_account_name = "yourterraformstate"
  #   container_name       = "tfstate"
  #   key                  = "artie-byoc"
  # }
}

provider "azurerm" {
  features {}
  subscription_id = "SUBSCRIPTION_ID" # a subscription that holds only Artie
}

module "artie" {
  source  = "artie-labs/artie-byoc/azurerm"
  version = "1.0.0"

  # You fill in these.
  resource_group_name = "RESOURCE_GROUP" # an existing group
  location            = "eastus2"
  cluster_name        = "CLUSTER_NAME" # for example artie-yourcompany
  subnet_id           = "SUBNET_ID"    # in the same region, with a NAT gateway
  nat_cidrs           = ["NAT_GATEWAY_IP/32"]
  customer_cidrs      = ["YOUR_ADDRESS/32"] # addresses that may use kubectl

  # Artie gives you these. Paste them without changes.
  artie_issuer        = "FROM_ARTIE"
  artie_principal_arn = "FROM_ARTIE"
  external_id         = "FROM_ARTIE"
  artie_cidrs         = ["FROM_ARTIE"]

  # Optional.
  # pod_cidr     = "10.244.0.0/16" # change these two if they overlap your network or databases
  # service_cidr = "172.20.0.0/16"
  # system_pool = { zones = ["1", "2"], node_count = 2 } # if Azure blocks a zone or size for your subscription
}

output "send_to_artie" {
  value = module.artie.send_to_artie
}
