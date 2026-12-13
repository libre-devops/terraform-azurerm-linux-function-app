provider "azurerm" {
  features {
    resource_group {
      # Application Insights auto-creates an untracked "Smart Detection" action group in the
      # group; without this, the disposable stack's destroy is blocked by it.
      prevent_deletion_if_contains_resources = false
    }
  }

  # azurerm 5 registers no resource providers by default, so name the ones this example needs: the
  # plan and function apps, the storage accounts, the user-assigned identity and its role
  # assignments, and the Application Insights component with its Log Analytics workspace.
  resource_providers_to_register = [
    "Microsoft.Authorization",
    "Microsoft.Insights",
    "Microsoft.ManagedIdentity",
    "Microsoft.OperationalInsights",
    "Microsoft.Storage",
    "Microsoft.Web",
  ]

  storage_use_azuread = true
  use_oidc            = true
}
