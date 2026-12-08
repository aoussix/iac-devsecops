# Settings for Terraform itself
terraform {
  # Minimum Terraform version this code is written for
  required_version = ">= 1.6"

  # Plugins Terraform needs; azurerm talks to Azure
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0" # any 4.x version, not 5.0
    }
  }

  # Where the state file is kept: the storage account from Stage 2
  backend "azurerm" {
    resource_group_name = "rg-tfstate"
    container_name      = "tfstate"
    key                 = "iac-demo.tfstate" # name of the state file
    use_oidc            = true               # GitHub sign-in without a secret
    use_azuread_auth    = true               # Entra ID access, no storage keys
    # storage_account_name is passed in at init time, not hard-coded
  }
}

# Settings for the Azure provider
provider "azurerm" {
  features {}     # required, even when empty
  use_oidc = true # sign in with the GitHub OIDC token

  # Don't try to register Azure services across the subscription.
  # The pipeline identity only has rights on one resource group, and the
  # services were registered manually in Stage 2.
  resource_provider_registrations = "none"

  # Use Entra ID for storage data calls, because account keys are now disabled
  storage_use_azuread = true
}
