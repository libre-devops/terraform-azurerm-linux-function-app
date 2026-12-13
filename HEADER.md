<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform Azure Linux Function App

Terraform module for Azure Linux function apps on normal App Service plans (Consumption Y1,
Elastic Premium, dedicated B/S/P, and App Service Environments), in the Libre DevOps style:
fast to get going, secure by default, flexible when it matters.

[![CI](https://github.com/libre-devops/terraform-azurerm-linux-function-app/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-azurerm-linux-function-app/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-azurerm-linux-function-app?sort=semver&label=release)](https://github.com/libre-devops/terraform-azurerm-linux-function-app/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-azurerm-linux-function-app)](./LICENSE)

---

## Overview

```hcl
module "linux_function_app" {
  source  = "libre-devops/linux-function-app/azurerm"
  version = "~> 5.0"

  resource_group_id = module.rg.ids["rg-ldo-uks-dev-001"]
  location          = "uksouth"
  tags              = module.tags.tags

  function_apps = {
    "func-app-ldo-uks-dev-001" = {
      site_config = { application_stack = { python_version = "3.12" } }
    }
  }
}
```

That single entry gets a dedicated Y1 consumption plan, a keyless storage account (shared keys
disabled, TLS 1.2 floor, infrastructure encryption), a user-assigned identity granted the
documented role set BEFORE the app exists, identity-based host storage
(`storage_uses_managed_identity` plus the `AzureWebJobsStorage__clientId` hint), and secure
defaults the provider does not give you: `https_only`, FTP and WebDeploy basic auth OFF, and
the legacy builtin logging off. Every default has an explicit override.

- **Plans as a map.** Multiple apps share a plan via `service_plan_key`, `service_plan_id`
  brings your own, `app_service_environment_id` places a plan on an ASE, and an app that
  references no plan gets its own Y1 automatically.
- **Storage in three shapes.** Created (default), bring-your-own by id (grants intact, name
  parsed from the id), or `storage_key_vault_secret_id` where Key Vault holds the connection
  string and the caller owns everything. Keys-on is a first-class opt-out
  (`storage_shared_access_key_enabled = true`).
- **The content share trap, guarded.** Elastic Premium plans want an Azure Files content share
  and Files has no AAD data plane for it, so keyless apps on EP plans must set
  `content_share_force_disabled = true` (and deploy run-from-package) or flip keys on; a check
  enforces this for module-managed plans. Dedicated plans have no content share need.
- **Identity in every shape.** The default attaches both kinds with a module-created UAI
  (system-assigned plus deploy-during-create is a bootstrap deadlock); bring your own of any
  type; or none at all (keys-on apps).
- **A deploy story that is honest about the plan.** Deployment differs by plan type, and this
  bit us live so it is documented plainly:
  - **Dedicated (B/S/P) and Elastic Premium** apps have a Kudu/SCM site, so
    `az functionapp deployment source config-zip` AND the Terraform-native `zip_deploy_file`
    both work (both verified live; `zip_deploy_file` on a B1 function app deployed and answered,
    unlike the flex module where it is broken). The staged CI proves the config-zip path end to
    end on the complete example's B1 app: apply, push the vendored package with a fresh login,
    curl the endpoint as the real gate, destroy.
  - **Consumption (Y1)** apps have NO Kudu/SCM site, so config-zip is refused ("The Azure CLI
    does not support this deployment path"); the only supported method is run-from-package with
    an external package URL (`WEBSITE_RUN_FROM_PACKAGE` set to a package SAS URL, keyless via a
    user-delegation SAS or keys-on via an account SAS). The minimal example runs on Y1 to show
    the cheap one-liner default, and CI proves it provisions; deploy it with the run-from-package
    method.
  - `zip_deploy_file` relies on the basic-auth publishing profile this module disables by
    default, so opting into it also requires `webdeploy_publish_basic_authentication_enabled = true`
    plus `WEBSITE_RUN_FROM_PACKAGE` or `SCM_DO_BUILD_DURING_DEPLOYMENT` (a validation enforces
    the pairing). The AAD push after apply needs none of that.
- **Application Insights, AAD-ingestion ready.** Pass the connection string and the AI id and
  the module wires the app setting, the AAD ingestion auth string, and the Monitoring Metrics
  Publisher grant (gated on a plan-known flag).
- **The full provider surface.** site_config including application_stack (all runtimes plus
  docker), auth_settings and auth_settings_v2 in full, backup, connection strings, sticky
  settings, storage mounts, IP restrictions with headers, and VNet integration
  (`virtual_network_subnet_id`, `vnet_route_all_enabled`, storage network rules).

## Upgrading from 4.x

Version 5 of this module requires azurerm `>= 5.0.0, < 6.0.0`. No input is renamed or removed, so a
4.x call works unchanged unless it set one of the values azurerm 5 no longer accepts.

azurerm 5 dropped `VS2017` and `VS2019` from the function app's `remote_debugging_version`, leaving
`VS2022`. The module now rejects the two old values with a message naming `VS2022`, ahead of the
provider's own error. On the storage account, azurerm 5 changed the default of
`allow_nested_items_to_be_public` to `false` and dropped TLS 1.0 and 1.1; the module already set
`false` and `TLS1_2`, so nothing changes.

azurerm 5 also registers no resource providers by default. The module's resources need
`Microsoft.Web`, `Microsoft.Storage`, `Microsoft.ManagedIdentity` and `Microsoft.Authorization` (for
the role assignments); list them in the provider's `resource_providers_to_register`, as the examples
do.

## Examples

- [`examples/minimal`](./examples/minimal) - the one-entry call above, applied and verified in CI.
- [`examples/complete`](./examples/complete) - a shared B1 plan hosting a keyless FastAPI API
  (App Insights with AAD ingestion, always_on, health checks, CORS, TLS 1.3) next to a keys-on
  node worker with a system-assigned identity.

Slots are a deliberate non-goal for now (`azurerm_linux_function_app_slot` is its own resource
and can compose with this module's outputs).
