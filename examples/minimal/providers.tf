provider "azurerm" {
  features {}

  # azurerm 5 registers no resource providers by default, so name the ones this example needs: the
  # plan and function app, the storage account, the user-assigned identity and its role assignments.
  resource_providers_to_register = [
    "Microsoft.Authorization",
    "Microsoft.ManagedIdentity",
    "Microsoft.Storage",
    "Microsoft.Web",
  ]

  storage_use_azuread = true
  use_oidc            = true
}
