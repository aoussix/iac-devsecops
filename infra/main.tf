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

# Storage account locked down to secure settings
resource "azurerm_storage_account" "data" {
  # Globally unique lowercase name built from the resource group ID
  name                            = "stiacdemo${substr(md5(data.azurerm_resource_group.rg.id), 0, 8)}"
  resource_group_name             = data.azurerm_resource_group.rg.name
  location                        = var.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"    # cheapest redundancy
  min_tls_version                 = "TLS1_2" # refuse old protocols
  https_traffic_only_enabled      = true     # no unencrypted HTTP
  allow_nested_items_to_be_public = false    # no public blobs
  public_network_access_enabled   = false    # not reachable from the internet
  tags                            = var.tags
}
