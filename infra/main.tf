# Read the existing resource group created in Stage 2.3 (not managed by Terraform)
data "azurerm_resource_group" "rg" {
  name = "rg-iac-demo"
}

# Virtual network with address range 10.20.0.0/16
resource "azurerm_virtual_network" "vnet" {
  name                = "vnet-iac-demo-nzn"
  location            = var.location
  resource_group_name = data.azurerm_resource_group.rg.name
  address_space       = ["10.20.0.0/16"]
  tags                = var.tags
}

# Subnet for application resources
resource "azurerm_subnet" "app" {
  name                 = "snet-app"
  resource_group_name  = data.azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = ["10.20.1.0/24"]
}

# Network security group; Azure's default rules block inbound internet traffic
resource "azurerm_network_security_group" "app" {
  name                = "nsg-app"
  location            = var.location
  resource_group_name = data.azurerm_resource_group.rg.name
  tags                = var.tags
}

# Attach the NSG to the subnet
resource "azurerm_subnet_network_security_group_association" "app" {
  subnet_id                 = azurerm_subnet.app.id
  network_security_group_id = azurerm_network_security_group.app.id
}

# Storage account with secure settings
resource "azurerm_storage_account" "data" {
  # Findings accepted with a documented reason (reviewed in the pull request)
  #checkov:skip=CKV2_AZURE_1:Demo holds no data; Microsoft-managed keys are sufficient
  #checkov:skip=CKV2_AZURE_33:Public network access disabled; no workload needs a private endpoint yet
  #checkov:skip=CKV_AZURE_43:False positive; name is an expression and the result is valid
  #checkov:skip=CKV_AZURE_206:LRS accepted for a short-lived demo; production would use ZRS
  #checkov:skip=CKV_AZURE_33:Queue service not used

  name                            = "stiacdemo${substr(md5(data.azurerm_resource_group.rg.id), 0, 8)}"
  resource_group_name             = data.azurerm_resource_group.rg.name
  location                        = var.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  https_traffic_only_enabled      = true
  allow_nested_items_to_be_public = false
  public_network_access_enabled   = false
  shared_access_key_enabled       = false

  # Shared access links expire after one hour (CKV2_AZURE_41)
  sas_policy {
    expiration_period = "00.01:00:00"
  }

  # Keep deleted blobs and containers for 7 days (CKV2_AZURE_38)
  blob_properties {
    delete_retention_policy {
      days = 7
    }
    container_delete_retention_policy {
      days = 7
    }
  }

  tags = var.tags
}
