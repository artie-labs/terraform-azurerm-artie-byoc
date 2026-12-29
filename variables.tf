variable "resource_group_name" {
  type        = string
  description = "An existing resource group for Artie. Use a subscription that holds nothing else."
}

variable "location" {
  type        = string
  description = "The Azure region of the cluster, such as eastus2. The subnet must be in the same region."
}

variable "cluster_name" {
  type        = string
  description = "AKS cluster name."

  validation {
    condition     = can(regex("^[a-z]([a-z0-9-]{0,38}[a-z0-9])?$", var.cluster_name))
    error_message = "cluster_name must start with a letter, use only lowercase letters, digits and hyphens, not end with a hyphen, and have at most 40 characters."
  }
}

variable "subnet_id" {
  type        = string
  description = "The ID of the subnet for the nodes. It needs a NAT gateway, because nodes have no public IP. If it has a network security group, allow inbound 443 from artie_cidrs and 80 from the internet, which Let's Encrypt uses."

  validation {
    condition     = can(regex("^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft.Network/virtualNetworks/[^/]+/subnets/[^/]+$", var.subnet_id))
    error_message = "subnet_id must be the full resource ID of a subnet."
  }
}

variable "nat_cidrs" {
  type        = list(string)
  description = "The public addresses of the subnet's NAT gateway: x.x.x.x/32 for one IP, or its public IP prefix. The nodes use them to reach the cluster API."

  validation {
    condition     = length(var.nat_cidrs) > 0 && alltrue([for c in var.nat_cidrs : can(cidrhost(c, 0))]) && !contains(var.nat_cidrs, "0.0.0.0/0")
    error_message = "nat_cidrs needs at least one address range, such as 203.0.113.9/32, and must not contain 0.0.0.0/0. Without it the nodes cannot join the cluster."
  }
}

variable "pod_cidr" {
  type        = string
  default     = "10.244.0.0/16"
  description = "Addresses for pods. They must not overlap your network or any database that Artie reads."
}

variable "service_cidr" {
  type        = string
  default     = "172.20.0.0/16"
  description = "Addresses for Kubernetes services. They must not overlap your network or any database that Artie reads."
}

variable "artie_cidrs" {
  type        = list(string)
  description = "Artie control plane addresses that may reach the cluster API."

  # Azure opens the API to every address when the list is empty.
  validation {
    condition     = length(var.artie_cidrs) > 0 && !contains(var.artie_cidrs, "0.0.0.0/0")
    error_message = "artie_cidrs needs Artie's addresses and must not contain 0.0.0.0/0."
  }
}

variable "customer_cidrs" {
  type        = list(string)
  default     = []
  description = "Your addresses that may reach the cluster API."

  validation {
    condition     = !contains(var.customer_cidrs, "0.0.0.0/0")
    error_message = "customer_cidrs must not contain 0.0.0.0/0."
  }
}

variable "artie_issuer" {
  type        = string
  description = "The issuer URL of Artie's AWS account. Artie gives it to you."

  validation {
    condition     = can(regex("^https://[a-z0-9-]+\\.tokens\\.sts\\.global\\.api\\.aws$", var.artie_issuer))
    error_message = "artie_issuer must look like https://<id>.tokens.sts.global.api.aws, with no slash at the end."
  }
}

variable "artie_principal_arn" {
  type        = string
  description = "The one Artie AWS role that may sign in."

  validation {
    condition     = can(regex("^arn:aws:iam::[0-9]{12}:role/[A-Za-z0-9+=,.@_-]+$", var.artie_principal_arn))
    error_message = "artie_principal_arn must look like arn:aws:iam::<12 digits>:role/<name>, with no path."
  }
}

variable "external_id" {
  type        = string
  description = "The ID that Artie gives you. Artie must send it to sign in, so access meant for another Artie customer does not work here."

  # Azure compares it exactly, so a different case would lock Artie out.
  validation {
    condition     = can(regex("^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$", var.external_id))
    error_message = "external_id must be a UUID in lowercase."
  }
}

variable "system_pool" {
  type = object({
    vm_size    = optional(string, "Standard_D2as_v6")
    zones      = optional(list(string), ["1", "2", "3"])
    node_count = optional(number, 3)
  })
  default     = {}
  description = "The small node pool for system pods. Azure blocks some sizes and zones for each subscription. To see yours: az vm list-skus --location <region> --size Standard_D2 --all --output table. Artie's own nodes are not in this pool."
}

variable "host_encryption" {
  type        = bool
  default     = true
  description = "Encrypt the system pool's temporary disks and caches. The subscription needs the EncryptionAtHost feature: az feature register --namespace Microsoft.Compute --name EncryptionAtHost."
}

variable "subscription_guardrails" {
  type        = bool
  default     = false
  nullable    = false
  description = "Experimental. Add Azure Policy rules to the whole subscription. Needs Owner on the subscription. They stop Artie from giving its nodes public IPs, and from granting access if someone gives it Contributor later."
}
