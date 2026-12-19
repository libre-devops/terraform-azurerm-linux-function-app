# Tests for the module. azurerm is mocked (no credentials, no cloud):
#   terraform init -backend=false && terraform test

mock_provider "azurerm" {
  # Downstream resources parse these ids and compose these endpoints, so they need real shapes.
  mock_resource "azurerm_storage_account" {
    defaults = {
      id                 = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Storage/storageAccounts/stmock"
      primary_access_key = "bW9ja2tleQ=="
    }
  }

  mock_resource "azurerm_user_assigned_identity" {
    defaults = {
      id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-mock"
      principal_id = "00000000-0000-0000-0000-00000000aaaa"
      client_id    = "00000000-0000-0000-0000-00000000bbbb"
    }
  }

  mock_resource "azurerm_service_plan" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Web/serverFarms/asp-mock"
    }
  }
}

variables {
  resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001"
  location          = "uksouth"
  tags              = { Environment = "tst" }
}

# One app, nothing but the runtime: dedicated Y1 plan, keyless storage, a UAI granted the full
# documented role set before the app, identity-based host storage, and the secure defaults that
# override the provider's (https_only, basic auth off, builtin logging off).
run "fast_to_get_going" {
  command = apply

  variables {
    function_apps = {
      "func-app-ldo-uks-tst-01" = {
        site_config = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  assert {
    condition     = azurerm_service_plan.auto["func-app-ldo-uks-tst-01"].sku_name == "Y1"
    error_message = "An app with no plan reference should get a dedicated Y1 plan."
  }

  assert {
    condition     = azurerm_storage_account.this["func-app-ldo-uks-tst-01"].shared_access_key_enabled == false
    error_message = "The created storage account should be keyless by default."
  }

  assert {
    condition     = azurerm_storage_account.this["func-app-ldo-uks-tst-01"].infrastructure_encryption_enabled == true
    error_message = "Infrastructure encryption should default on."
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-app-ldo-uks-tst-01"].storage_uses_managed_identity == true
    error_message = "Keyless apps should authenticate host storage with the managed identity."
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-app-ldo-uks-tst-01"].storage_account_access_key == null
    error_message = "No access key should be passed keyless."
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-app-ldo-uks-tst-01"].app_settings["AzureWebJobsStorage__clientId"] == "00000000-0000-0000-0000-00000000bbbb"
    error_message = "The UAI client id hint should be wired so the host picks the module identity."
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-app-ldo-uks-tst-01"].app_settings["AzureWebJobsStorage__credential"] == "managedidentity"
    error_message = "AzureWebJobsStorage__credential = managedidentity should be wired alongside the client id, as Microsoft documents for a user-assigned identity."
  }

  assert {
    condition     = azurerm_storage_account.this["func-app-ldo-uks-tst-01"].name == "stfuncappldoukstst01"
    error_message = "A derived storage account name that fits 24 characters should be used as it is."
  }

  assert {
    condition     = length([for k, v in azurerm_role_assignment.storage : k if startswith(k, "func-app-ldo-uks-tst-01|")]) == 4
    error_message = "The full documented role set (Owner, Blob, Queue, Table) should be granted."
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-app-ldo-uks-tst-01"].identity[0].type == "SystemAssigned, UserAssigned"
    error_message = "The module identity default should attach both kinds."
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-app-ldo-uks-tst-01"].https_only == true
    error_message = "https_only should default true (the provider default is false)."
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-app-ldo-uks-tst-01"].ftp_publish_basic_authentication_enabled == false && azurerm_linux_function_app.this["func-app-ldo-uks-tst-01"].webdeploy_publish_basic_authentication_enabled == false
    error_message = "Basic-auth publishing should default off (the provider default is on)."
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-app-ldo-uks-tst-01"].builtin_logging_enabled == false
    error_message = "Builtin logging should default off (App Insights supersedes the dashboard)."
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-app-ldo-uks-tst-01"].functions_extension_version == "~4"
    error_message = "The functions extension version should default to ~4."
  }
}

# Plans as a map: two apps share one plan; a third brings its own plan id.
run "plan_shapes" {
  command = apply

  variables {
    service_plans = {
      "asp-shared-ldo-uks-tst-01" = { sku_name = "EP1" }
    }
    function_apps = {
      "func-a-ldo-uks-tst-01" = {
        service_plan_key             = "asp-shared-ldo-uks-tst-01"
        content_share_force_disabled = true
        site_config                  = { application_stack = { python_version = "3.12" } }
      }
      "func-b-ldo-uks-tst-01" = {
        service_plan_key             = "asp-shared-ldo-uks-tst-01"
        content_share_force_disabled = true
        site_config                  = { application_stack = { node_version = "24" } }
      }
      "func-c-ldo-uks-tst-01" = {
        service_plan_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-x/providers/Microsoft.Web/serverFarms/asp-byo"
        site_config     = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  assert {
    condition     = azurerm_service_plan.this["asp-shared-ldo-uks-tst-01"].sku_name == "EP1"
    error_message = "The shared plan should carry its configured sku."
  }

  assert {
    condition     = length(azurerm_service_plan.auto) == 0
    error_message = "No auto plans should be created when every app references a plan."
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-c-ldo-uks-tst-01"].service_plan_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-x/providers/Microsoft.Web/serverFarms/asp-byo"
    error_message = "A brought plan id should be used verbatim."
  }
}

# BYO storage account by id: no account created, grants still land on the brought scope, and
# the provider gets the parsed account name.
run "byo_storage_by_id" {
  command = apply

  variables {
    function_apps = {
      "func-byo-ldo-uks-tst-01" = {
        create_storage_account = false
        storage_account_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-shared/providers/Microsoft.Storage/storageAccounts/stshared"
        site_config            = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  assert {
    condition     = length(azurerm_storage_account.this) == 0
    error_message = "No storage account should be created."
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-byo-ldo-uks-tst-01"].storage_account_name == "stshared"
    error_message = "The account name should be parsed from the brought id."
  }

  assert {
    condition     = alltrue([for k, v in azurerm_role_assignment.storage : v.scope == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-shared/providers/Microsoft.Storage/storageAccounts/stshared" if startswith(k, "func-byo-ldo-uks-tst-01|")])
    error_message = "Role grants should land on the brought account."
  }
}

# The Key Vault escape hatch: the caller owns everything.
run "key_vault_secret_shape" {
  command = apply

  variables {
    function_apps = {
      "func-kv-ldo-uks-tst-01" = {
        create_storage_account        = false
        storage_key_vault_secret_id   = "https://kv-mock.vault.azure.net/secrets/func-storage/0000"
        wire_host_storage_settings    = false
        create_user_assigned_identity = false
        identity                      = { type = "SystemAssigned" }
        site_config                   = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-kv-ldo-uks-tst-01"].storage_key_vault_secret_id == "https://kv-mock.vault.azure.net/secrets/func-storage/0000"
    error_message = "The Key Vault secret id should pass through."
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-kv-ldo-uks-tst-01"].storage_account_name == null && azurerm_linux_function_app.this["func-kv-ldo-uks-tst-01"].storage_uses_managed_identity == null
    error_message = "The Key Vault shape should carry no account name or managed identity flag."
  }

  assert {
    condition     = length(azurerm_role_assignment.storage) == 0
    error_message = "The Key Vault shape grants nothing."
  }
}

# The keys-on opt-out: connection-key auth from the created account.
run "keys_on_opt_out" {
  command = apply

  variables {
    function_apps = {
      "func-keys-ldo-uks-tst-01" = {
        storage_shared_access_key_enabled = true
        create_user_assigned_identity     = false
        identity                          = { type = "SystemAssigned" }
        site_config                       = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  assert {
    condition     = azurerm_storage_account.this["func-keys-ldo-uks-tst-01"].shared_access_key_enabled == true
    error_message = "Keys should be enabled on request."
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-keys-ldo-uks-tst-01"].storage_account_access_key != null && azurerm_linux_function_app.this["func-keys-ldo-uks-tst-01"].storage_uses_managed_identity == null
    error_message = "The created account's key should feed the app, with no managed identity flag."
  }
}

# An identity-less app: keys-on, identity None and no module-created identity.
run "no_identity_at_all" {
  command = apply

  variables {
    function_apps = {
      "func-noid-ldo-uks-tst-01" = {
        identity                          = { type = "None" }
        storage_shared_access_key_enabled = true
        create_user_assigned_identity     = false
        site_config                       = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  assert {
    condition     = length(azurerm_linux_function_app.this["func-noid-ldo-uks-tst-01"].identity) == 0
    error_message = "No identity block should be present when none is created or brought."
  }

  assert {
    condition     = length(azurerm_user_assigned_identity.this) == 0 && length(azurerm_role_assignment.storage) == 0
    error_message = "No identity or grants should be created."
  }
}

# App Insights wiring: the connection string in site_config (never an app setting, which the
# provider reads back into site_config and so differs on every plan), the Entra ID ingestion auth
# string and the grant.
run "app_insights_wiring" {
  command = apply

  variables {
    function_apps = {
      "func-ai-ldo-uks-tst-01" = {
        app_insights_connection_string       = "InstrumentationKey=00000000-0000-0000-0000-000000000000;IngestionEndpoint=https://uksouth-1.in.applicationinsights.azure.com/"
        app_insights_id                      = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Insights/components/appi-mock"
        grant_app_insights_metrics_publisher = true
        site_config                          = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  assert {
    condition = (
      azurerm_linux_function_app.this["func-ai-ldo-uks-tst-01"].site_config[0].application_insights_connection_string == "InstrumentationKey=00000000-0000-0000-0000-000000000000;IngestionEndpoint=https://uksouth-1.in.applicationinsights.azure.com/" &&
      !contains(keys(azurerm_linux_function_app.this["func-ai-ldo-uks-tst-01"].app_settings), "APPLICATIONINSIGHTS_CONNECTION_STRING")
    )
    error_message = "The connection string should be in site_config, not an app setting."
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-ai-ldo-uks-tst-01"].app_settings["APPLICATIONINSIGHTS_AUTHENTICATION_STRING"] == "ClientId=00000000-0000-0000-0000-00000000bbbb;Authorization=AAD"
    error_message = "The Entra ID ingestion auth string should be wired when the module grants Monitoring Metrics Publisher."
  }

  assert {
    condition     = azurerm_role_assignment.app_insights["func-ai-ldo-uks-tst-01"].role_definition_name == "Monitoring Metrics Publisher"
    error_message = "The Monitoring Metrics Publisher grant should be created."
  }
}

# Without the Monitoring Metrics Publisher grant, Entra ID ingestion is refused with 403, so the
# auth string must not be set: the connection string alone keeps telemetry flowing.
run "app_insights_auth_string_needs_the_grant" {
  command = apply

  variables {
    function_apps = {
      "func-ai-ldo-uks-tst-01" = {
        app_insights_connection_string = "InstrumentationKey=00000000-0000-0000-0000-000000000000"
        site_config                    = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  assert {
    condition     = !contains(keys(azurerm_linux_function_app.this["func-ai-ldo-uks-tst-01"].app_settings), "APPLICATIONINSIGHTS_AUTHENTICATION_STRING")
    error_message = "The auth string should not be set when the role is not granted."
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-ai-ldo-uks-tst-01"].site_config[0].application_insights_connection_string == "InstrumentationKey=00000000-0000-0000-0000-000000000000"
    error_message = "The connection string should still be wired."
  }

  assert {
    condition     = length(azurerm_role_assignment.app_insights) == 0
    error_message = "No grant should be made without the flag."
  }
}

# A grant made outside the module: the caller says so, the module sets the auth string and grants
# nothing itself.
run "app_insights_auth_string_with_an_outside_grant" {
  command = apply

  variables {
    function_apps = {
      "func-ai-ldo-uks-tst-01" = {
        app_insights_connection_string         = "InstrumentationKey=00000000-0000-0000-0000-000000000000"
        app_insights_metrics_publisher_granted = true
        site_config                            = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-ai-ldo-uks-tst-01"].app_settings["APPLICATIONINSIGHTS_AUTHENTICATION_STRING"] == "ClientId=00000000-0000-0000-0000-00000000bbbb;Authorization=AAD"
    error_message = "The auth string should be set when the caller says the role is granted."
  }

  assert {
    condition     = length(azurerm_role_assignment.app_insights) == 0
    error_message = "The module should not grant the role itself."
  }
}

# A connection string passed as an app setting, in any case, moves to site_config: left in
# app_settings the provider would read it back into site_config and differ on every plan.
run "app_insights_app_setting_moves_to_site_config" {
  command = apply

  variables {
    function_apps = {
      "func-ai-ldo-uks-tst-01" = {
        app_insights_connection_string = "InstrumentationKey=00000000-0000-0000-0000-000000000000"
        app_settings                   = { applicationinsights_connection_string = "InstrumentationKey=11111111-1111-1111-1111-111111111111" }
        site_config                    = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  assert {
    condition = (
      azurerm_linux_function_app.this["func-ai-ldo-uks-tst-01"].site_config[0].application_insights_connection_string == "InstrumentationKey=11111111-1111-1111-1111-111111111111" &&
      length([for s in keys(azurerm_linux_function_app.this["func-ai-ldo-uks-tst-01"].app_settings) : s if lower(s) == "applicationinsights_connection_string"]) == 0
    )
    error_message = "A caller's connection string app setting should win and land in site_config, not app_settings."
  }
}

run "rejects_metrics_publisher_grant_without_app_insights_id" {
  command = plan

  variables {
    function_apps = {
      "func-bad-ldo-uks-tst-01" = {
        app_insights_connection_string       = "InstrumentationKey=00000000-0000-0000-0000-000000000000"
        grant_app_insights_metrics_publisher = true
        site_config                          = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  expect_failures = [var.function_apps]
}

# A caller's setting replaces the module's of the same name in any case, leaving the others.
run "caller_setting_wins_in_any_case" {
  command = apply

  variables {
    function_apps = {
      "func-own-ldo-uks-tst-01" = {
        app_settings = { azurewebjobsstorage__clientid = "00000000-0000-0000-0000-00000000cccc" }
        site_config  = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  assert {
    condition = (
      jsonencode(sort([for s in keys(azurerm_linux_function_app.this["func-own-ldo-uks-tst-01"].app_settings) : s if startswith(lower(s), "azurewebjobsstorage")])) ==
      jsonencode(sort(["AzureWebJobsStorage__credential", "azurewebjobsstorage__clientid"])) &&
      azurerm_linux_function_app.this["func-own-ldo-uks-tst-01"].app_settings["azurewebjobsstorage__clientid"] == "00000000-0000-0000-0000-00000000cccc"
    )
    error_message = "A caller's setting should replace the module's of the same name in any case."
  }
}

# Over-long keys are trimmed in the middle so the trailing instance number survives: -001 and
# -002 apps must not derive one storage account name.
run "storage_names_keep_the_instance_number" {
  command = plan

  variables {
    function_apps = {
      "func-orders-api-ldo-uks-prd-001" = { site_config = { application_stack = { python_version = "3.12" } } }
      "func-orders-api-ldo-uks-prd-002" = { site_config = { application_stack = { python_version = "3.12" } } }
    }
  }

  assert {
    condition = (
      azurerm_storage_account.this["func-orders-api-ldo-uks-prd-001"].name == "stfuncordersapildouks001" &&
      azurerm_storage_account.this["func-orders-api-ldo-uks-prd-002"].name == "stfuncordersapildouks002"
    )
    error_message = "Trimmed names should keep the trailing instance number and stay within 24 characters."
  }
}

run "rejects_duplicate_storage_names" {
  command = plan

  variables {
    function_apps = {
      "func-orders-api-ldo-uks-prd-001" = { site_config = { application_stack = { python_version = "3.12" } } }
      "func-other-ldo-uks-tst-01" = {
        storage_account_name = "stfuncordersapildouks001"
        site_config          = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  expect_failures = [azurerm_storage_account.this]
}

# The zip_deploy_file pairing validation: basic auth plus a run-from-package marker.
run "zip_deploy_pairing_accepted" {
  command = plan

  variables {
    function_apps = {
      "func-zip-ldo-uks-tst-01" = {
        zip_deploy_file                                = "app.zip"
        webdeploy_publish_basic_authentication_enabled = true
        app_settings                                   = { WEBSITE_RUN_FROM_PACKAGE = "1" }
        site_config                                    = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-zip-ldo-uks-tst-01"].zip_deploy_file == "app.zip"
    error_message = "zip_deploy_file should pass through when correctly paired."
  }
}

run "rejects_zip_deploy_without_pairing" {
  command = plan

  variables {
    function_apps = {
      "func-badzip-ldo-uks-tst-01" = {
        zip_deploy_file = "app.zip"
        site_config     = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  expect_failures = [var.function_apps]
}

run "rejects_two_plan_references" {
  command = plan

  variables {
    service_plans = { "asp-x-ldo-uks-tst-01" = {} }
    function_apps = {
      "func-bad-ldo-uks-tst-01" = {
        service_plan_key = "asp-x-ldo-uks-tst-01"
        service_plan_id  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-x/providers/Microsoft.Web/serverFarms/asp-y"
        site_config      = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  expect_failures = [var.function_apps]
}

run "rejects_two_storage_shapes" {
  command = plan

  variables {
    function_apps = {
      "func-bad-ldo-uks-tst-01" = {
        storage_account_id          = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-x/providers/Microsoft.Storage/storageAccounts/stx"
        storage_key_vault_secret_id = "https://kv-mock.vault.azure.net/secrets/x/0000"
        create_storage_account      = false
        site_config                 = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  expect_failures = [var.function_apps]
}

# The provider never sends content share settings for a keyless app, so a keyless app on an
# Elastic Premium plan needs no content_share_force_disabled flag.
run "keyless_elastic_premium_needs_no_flag" {
  command = plan

  variables {
    service_plans = { "asp-ep-ldo-uks-tst-01" = { sku_name = "EP1" } }
    function_apps = {
      "func-ep-ldo-uks-tst-01" = {
        service_plan_key = "asp-ep-ldo-uks-tst-01"
        site_config      = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-ep-ldo-uks-tst-01"].storage_uses_managed_identity == true && azurerm_linux_function_app.this["func-ep-ldo-uks-tst-01"].content_share_force_disabled == null
    error_message = "A keyless Elastic Premium app should plan without content_share_force_disabled."
  }
}

run "rejects_byo_storage_keys_on_without_key" {
  command = plan

  variables {
    function_apps = {
      "func-bad-ldo-uks-tst-01" = {
        create_storage_account            = false
        storage_account_id                = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-shared/providers/Microsoft.Storage/storageAccounts/stshared"
        storage_shared_access_key_enabled = true
        site_config                       = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  expect_failures = [var.function_apps]
}

run "rejects_keyless_without_identity" {
  command = plan

  variables {
    function_apps = {
      "func-bad-ldo-uks-tst-01" = {
        create_user_assigned_identity = false
        identity                      = { type = "None" }
        site_config                   = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  expect_failures = [var.function_apps]
}

# A brought identity authenticating keyless storage: the module grants nothing, so it warns.
run "flags_byo_identity" {
  command = plan

  variables {
    function_apps = {
      "func-own-ldo-uks-tst-01" = {
        create_user_assigned_identity = false
        identity = {
          type         = "UserAssigned"
          identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-own"]
        }
        site_config = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  expect_failures = [check.byo_identity_needs_caller_grants]
}

run "rejects_unknown_service_plan_key" {
  command = plan

  variables {
    function_apps = {
      "func-bad-ldo-uks-tst-01" = {
        service_plan_key = "asp-missing-ldo-uks-tst-01"
        site_config      = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  expect_failures = [var.function_apps]
}

run "rejects_bad_client_certificate_mode" {
  command = plan

  variables {
    function_apps = {
      "func-bad-ldo-uks-tst-01" = {
        client_certificate_enabled = true
        client_certificate_mode    = "Mandatory"
        site_config                = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  expect_failures = [var.function_apps]
}

run "rejects_bad_resource_group_id" {
  command = plan

  variables {
    resource_group_id = "rg-ldo-uks-tst-001"
    function_apps     = {}
  }

  expect_failures = [var.resource_group_id]
}

run "rejects_cors_wildcard_with_credentials" {
  command = plan

  variables {
    function_apps = {
      "func-bad-ldo-uks-tst-01" = {
        site_config = {
          application_stack = { python_version = "3.12" }
          cors = {
            allowed_origins     = ["*"]
            support_credentials = true
          }
        }
      }
    }
  }

  expect_failures = [var.function_apps]
}

# azurerm 5 accepts only VS2022 for remote_debugging_version; the module names the replacement
# before the provider's own error, and VS2022 still reaches the app.
run "rejects_retired_remote_debugging_version" {
  command = plan

  variables {
    function_apps = {
      "func-bad-ldo-uks-tst-01" = {
        site_config = {
          application_stack        = { python_version = "3.12" }
          remote_debugging_enabled = true
          remote_debugging_version = "VS2019"
        }
      }
    }
  }

  expect_failures = [var.function_apps]
}

run "remote_debugging_vs2022_reaches_app" {
  command = plan

  variables {
    function_apps = {
      "func-dbg-ldo-uks-tst-01" = {
        site_config = {
          application_stack        = { python_version = "3.12" }
          remote_debugging_enabled = true
          remote_debugging_version = "VS2022"
        }
      }
    }
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-dbg-ldo-uks-tst-01"].site_config[0].remote_debugging_version == "VS2022"
    error_message = "remote_debugging_version VS2022 should reach the function app."
  }
}

# Keyless storage with the app's default system-assigned identity and no module-created identity:
# the module grants nothing for it, so it warns.
run "flags_system_assigned_without_module_identity" {
  command = plan

  variables {
    function_apps = {
      "func-sys-ldo-uks-tst-01" = {
        create_user_assigned_identity = false
        site_config                   = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  expect_failures = [check.byo_identity_needs_caller_grants]
}

# The created storage account gets a system-assigned identity when storage_account_identity is unset.
run "storage_account_identity_default" {
  command = plan

  variables {
    function_apps = {
      "func-st-ldo-uks-tst-01" = {
        site_config = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  assert {
    condition     = azurerm_storage_account.this["func-st-ldo-uks-tst-01"].identity[0].type == "SystemAssigned"
    error_message = "The created storage account should get a system-assigned identity by default."
  }
}

# storage_account_identity = { type = "None" } leaves the created account without an identity block.
run "storage_account_identity_none" {
  command = plan

  variables {
    function_apps = {
      "func-st-ldo-uks-tst-01" = {
        storage_account_identity = { type = "None" }
        site_config              = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  assert {
    condition     = length(azurerm_storage_account.this["func-st-ldo-uks-tst-01"].identity) == 0
    error_message = "storage_account_identity None should omit the account's identity block."
  }
}

run "rejects_storage_account_user_assigned_identity_without_ids" {
  command = plan

  variables {
    function_apps = {
      "func-st-ldo-uks-tst-01" = {
        storage_account_identity = { type = "UserAssigned" }
        site_config              = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  expect_failures = [var.function_apps]
}

# storage_account_identity only applies to the account the module creates.
run "rejects_storage_account_identity_without_created_account" {
  command = plan

  variables {
    function_apps = {
      "func-st-ldo-uks-tst-01" = {
        create_storage_account   = false
        storage_account_id       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-shared/providers/Microsoft.Storage/storageAccounts/stshared"
        storage_account_identity = { type = "None" }
        site_config              = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  expect_failures = [var.function_apps]
}

# Without the module-created identity, an unset identity still means SystemAssigned.
run "system_assigned_without_module_identity" {
  command = plan

  variables {
    function_apps = {
      "func-sys-ldo-uks-tst-01" = {
        create_user_assigned_identity     = false
        storage_shared_access_key_enabled = true
        site_config                       = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-sys-ldo-uks-tst-01"].identity[0].type == "SystemAssigned"
    error_message = "An unset identity should mean SystemAssigned."
  }
}

# identity = { type = "None" } drops the system-assigned identity; the module-created one stays.
run "identity_none_keeps_module_identity" {
  command = apply

  variables {
    function_apps = {
      "func-none-ldo-uks-tst-01" = {
        identity    = { type = "None" }
        site_config = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-none-ldo-uks-tst-01"].identity[0].type == "UserAssigned" && length(azurerm_linux_function_app.this["func-none-ldo-uks-tst-01"].identity[0].identity_ids) == 1
    error_message = "identity None with the module-created identity should leave UserAssigned with that one id."
  }
}

# A caller identity and the module-created identity combine.
run "identity_combines_with_module_identity" {
  command = apply

  variables {
    function_apps = {
      "func-both-ldo-uks-tst-01" = {
        identity    = { type = "UserAssigned", identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-caller"] }
        site_config = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  assert {
    condition     = azurerm_linux_function_app.this["func-both-ldo-uks-tst-01"].identity[0].type == "UserAssigned" && length(azurerm_linux_function_app.this["func-both-ldo-uks-tst-01"].identity[0].identity_ids) == 2
    error_message = "The caller's user-assigned identity and the module-created one should both be attached."
  }
}

# A UserAssigned identity without identity_ids is refused at plan time.
run "rejects_user_assigned_identity_without_ids" {
  command = plan

  variables {
    function_apps = {
      "func-bad-ldo-uks-tst-01" = {
        identity    = { type = "UserAssigned" }
        site_config = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  expect_failures = [var.function_apps]
}

# identity_ids with a SystemAssigned identity is refused too.
run "rejects_identity_ids_with_system_assigned" {
  command = plan

  variables {
    function_apps = {
      "func-bad-ldo-uks-tst-01" = {
        identity    = { type = "SystemAssigned", identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-caller"] }
        site_config = { application_stack = { python_version = "3.12" } }
      }
    }
  }

  expect_failures = [var.function_apps]
}
