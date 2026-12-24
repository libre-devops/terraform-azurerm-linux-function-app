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

Azure Linux function apps on App Service plans (Consumption Y1, Elastic Premium, dedicated B/S/P,
App Service Environments) with keyless storage, managed identities, and secure defaults.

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
documented role set BEFORE the app exists (the app also gets a system-assigned identity, and the
storage account one of its own), identity-based host storage
(`storage_uses_managed_identity` plus the `AzureWebJobsStorage__credential` and
`AzureWebJobsStorage__clientId` settings), and secure defaults the provider does not give you:
`https_only`, FTP and WebDeploy basic auth OFF, and the legacy builtin logging off. Every default
has an explicit override.

> **Linux Consumption is retiring.** Microsoft retires hosting on Linux in a Consumption plan on
> 30 September 2028, and the plan gets no new features or language versions (Python 3.12,
> Node.js 22, PowerShell 7.4 and Java 21 are the last; .NET 10 and later need another plan). Y1
> stays this module's default because it is the cheapest way to run an app today, but put new
> serverless apps on
> [`terraform-azurerm-flex-consumption-function-app`](https://github.com/libre-devops/terraform-azurerm-flex-consumption-function-app)
> and plan a move for existing ones (see Microsoft's
> [migration guide](https://learn.microsoft.com/azure/azure-functions/migration/migrate-plan-consumption-to-flex)).

- **Plans as a map.** Multiple apps share a plan via `service_plan_key`, `service_plan_id`
  brings your own, `app_service_environment_id` places a plan on an ASE, and an app that
  references no plan gets its own Y1 automatically.
- **Storage in three shapes.** Created (default), bring-your-own by id (grants intact, name
  parsed from the id; keys-on needs `storage_account_access_key`), or
  `storage_key_vault_secret_id` where Key Vault holds the connection string and the caller owns
  everything. Keys-on is a first-class opt-out (`storage_shared_access_key_enabled = true`). The
  created account is `st` plus the flattened app key; a key too long for the 24-character limit
  is trimmed in the middle so its trailing instance number survives (`-001` and `-002` apps get
  different accounts), and two apps landing on one name fail the plan.
- **The content share, explained.** Elastic Premium plans keep app content on an Azure Files
  share, and Azure Files has no identity-based access, so it needs storage keys. The provider
  never sends the content share settings for a keyless app, so a keyless EP app runs without
  the share: Microsoft documents an external package URL deploy for that shape
  (`WEBSITE_RUN_FROM_PACKAGE` set to a blob URL the app's identity can read), and scale-out can
  be more limited. `content_share_force_disabled` only changes anything for keys-on apps.
  Dedicated plans have no content share.
- **Identity.** `identity` is the app's own identity: unset means SystemAssigned,
  `{ type = "None" }` means none, and `UserAssigned` or `"SystemAssigned, UserAssigned"` take
  `identity_ids`. The module also creates a user-assigned identity per app
  (`create_user_assigned_identity`, default `true`), adds it to the app's identities, grants it
  the storage role set before the app exists and points the host storage settings at it (a
  system-assigned identity cannot hold a role before the app exists). With
  `create_user_assigned_identity = false` the owner of the app's identity grants the roles and
  sets the host storage settings, and a check says so. An app with no identity at all (keys-on
  storage or the Key Vault shape) sets `identity = { type = "None" }` and
  `create_user_assigned_identity = false`. The created storage account has a system-assigned
  identity of its own unless `storage_account_identity` says otherwise.
- **Deployment depends on the plan.**
  - **Dedicated (B/S/P) and Elastic Premium** apps have a Kudu (SCM) site, so
    `az functionapp deployment source config-zip` and `zip_deploy_file` both deploy a zipped
    app. The repo's CI runs the config-zip path on the complete example's B1 app: apply, push the
    vendored package, check the endpoint, destroy.
  - **Linux Consumption (Y1)** apps have no Kudu/SCM site. Microsoft's ZIP deploy on Linux
    Consumption stores the package as a blob and points `WEBSITE_RUN_FROM_PACKAGE` at it, and
    `az functionapp deployment source config-zip` does that upload with the key-based
    `AzureWebJobsStorage` connection string. A keyless app has no such setting, so the CLI
    refuses it ("The Azure CLI does not support this deployment path"). Deploy a keyless Y1 app
    from an external package URL (`WEBSITE_RUN_FROM_PACKAGE` set to a blob URL the app's
    identity can read, with `WEBSITE_RUN_FROM_PACKAGE_BLOB_MI_RESOURCE_ID` naming a user-assigned
    identity, or a SAS URL), and sync triggers after each change. The minimal example runs on
    Y1 to show the cheap one-liner default, and CI proves it provisions.
  - `zip_deploy_file` needs a deployment site (not Linux Consumption) and relies on the
    basic-auth publishing profile this module disables by default, so opting into it also
    requires `webdeploy_publish_basic_authentication_enabled = true` plus
    `WEBSITE_RUN_FROM_PACKAGE` or `SCM_DO_BUILD_DURING_DEPLOYMENT` (a validation enforces the
    pairing). The Entra ID push after apply needs none of that.
- **Application Insights, Entra ID ingestion ready.** Pass the connection string and the module
  puts it in `site_config` (as an app setting the provider read it back into `site_config` and
  it differed on every plan). Add `app_insights_id` and `grant_app_insights_metrics_publisher`
  and the module grants Monitoring Metrics Publisher to its identity and sets the Entra ID
  ingestion auth string; set `app_insights_metrics_publisher_granted` instead when that role is
  granted elsewhere. Without the role the auth string is left out, because Application Insights
  refuses Entra ID ingestion without it (403).
- **The full provider surface.** site_config including application_stack (all runtimes plus
  docker), auth_settings and auth_settings_v2 in full, backup, connection strings, sticky
  settings, storage mounts, IP restrictions with headers, and VNet integration
  (`virtual_network_subnet_id`, `vnet_route_all_enabled`, storage network rules).

## Upgrading from 5.1.x to 5.2.0

**System-assigned identities by default.** `identity` now follows the libre-devops standard: unset
means SystemAssigned. Two resources gain a system-assigned identity in place on the next apply:

- An app with `create_user_assigned_identity = false` and no `identity` had no identity. To keep it
  without one, add this line to the app:

  ```hcl
  identity = { type = "None" }
  ```

- The storage account the module creates (`create_storage_account`, the default) had no identity.
  To keep it without one, add this line to the app:

  ```hcl
  storage_account_identity = { type = "None" }
  ```

An app on the defaults (the module-created user-assigned identity, attached as
`"SystemAssigned, UserAssigned"`) plans as it did on 5.1.x, apart from its storage account's new
identity, and so does an app that sets `identity` with `create_user_assigned_identity = false`.

`identity` no longer needs `create_user_assigned_identity = false`: the module-created identity is
added to what `identity` gives, and still holds the storage roles and the host storage settings.
`identity = { type = "None" }` with the default `create_user_assigned_identity = true` leaves the
app with the module-created identity only. Keyless storage with
`create_user_assigned_identity = false` now passes the plan when `identity` is unset (the app
authenticates with its system-assigned identity, whose roles you grant); a check warns about it as
it does for any identity the module grants nothing to. The plan also checks `identity` and
`storage_account_identity`: `type` must be `None`, `SystemAssigned`, `UserAssigned` or
`"SystemAssigned, UserAssigned"`, `identity_ids` is required for a `UserAssigned` type and not
allowed for the others, and `storage_account_identity` needs `create_storage_account = true`.

The new `storage_account_identity_principal_ids` output gives the created accounts' principal ids.

## Upgrading from 5.0.0 to 5.1.0

5.1.0 changes some defaults and adds validations. Check these against your calls before you upgrade.

- **Storage account names for long app keys.** The derived name used to be the first 24
  characters of `st` plus the flattened key, which dropped the instance number, so
  `func-orders-api-ldo-uks-prd-001` and `-002` both became `stfuncordersapildouksprd`. Names
  that fit are unchanged. A key whose derived name ran past 24 characters now keeps its
  trailing digits (`stfuncordersapildouks001`), which renames and therefore REPLACES that
  storage account (and its role assignments). To keep the existing account, pin the old name
  with `storage_account_name`.
- **Entra ID ingestion needs the grant.** `APPLICATIONINSIGHTS_AUTHENTICATION_STRING` is now set
  only with `grant_app_insights_metrics_publisher = true` (which now also requires
  `app_insights_id`) or `app_insights_metrics_publisher_granted = true`. Apps that had the auth
  string without the role were having their telemetry refused; they now send with the
  connection string alone.
- **The connection string moves to `site_config`.** `APPLICATIONINSIGHTS_CONNECTION_STRING` is
  no longer an app setting, which ends the change shown on every plan. A setting of that name in
  `app_settings` is moved to `site_config` too.
- **`AzureWebJobsStorage__credential = managedidentity`** is added next to
  `AzureWebJobsStorage__clientId` for the module identity, as Microsoft documents. An app
  settings change restarts the app.
- **App settings of your own win in any case.** A setting whose name matches one the module
  sets, in any case, now replaces the module's (it used to need the exact case).
- **New plan-time errors** for calls that used to fail at apply or build a broken app: keyless
  storage with no identity, bring-your-own storage with keys on and no
  `storage_account_access_key`, `grant_app_insights_metrics_publisher` without
  `app_insights_id`, an unknown `service_plan_key`, a bad `client_certificate_mode` or
  `resource_group_id`, and two apps on one storage account name.
- **The Elastic Premium content share check is gone.** It asked keyless EP apps for
  `content_share_force_disabled = true`, which the provider ignores for keyless apps.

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
  (App Insights with Entra ID ingestion, always_on, health checks, CORS, TLS 1.3) next to a
  keys-on Node.js 24 worker with a system-assigned identity.

Slots are a deliberate non-goal for now (`azurerm_linux_function_app_slot` is its own resource
and can compose with this module's outputs).

## Terraform policy

[`policies`](./policies) holds [Terraform policies](https://developer.hashicorp.com/terraform/policy) for
the resources this module manages. In an HCP Terraform or Terraform Enterprise policy set they check
every plan, whichever module or resource block a resource comes from.

| Policy | Resource | What it asks for |
|--------|----------|------------------|
| `https_only` | `azurerm_linux_function_app` | Set `https_only` to true, so that plain HTTP requests are redirected to HTTPS. |
| `minimum_tls_1_2` | `azurerm_linux_function_app` | Set `minimum_tls_version` in `site_config` to 1.2 or 1.3, so that nobody can connect with TLS 1.0 or 1.1, which are no longer considered secure. |
| `ftp_basic_auth_off` | `azurerm_linux_function_app` | Set `ftp_publish_basic_authentication_enabled` to false, so that nobody can sign in over FTP with the publishing user name and password. |
| `webdeploy_basic_auth_off` | `azurerm_linux_function_app` | Set `webdeploy_publish_basic_authentication_enabled` to false, so that a deployment signs in with Microsoft Entra ID and not with the publishing password. Ignore this if the app uses `zip_deploy_file`, which needs that password. |
| `keyless_host_storage` | `azurerm_linux_function_app` | Set `storage_uses_managed_identity` to true (`storage_shared_access_key_enabled` = false in the Libre DevOps module), so that the app reaches its host storage with an identity and not with an account key. Ignore this if the app uses a key on purpose, such as a connection string kept in Key Vault (`storage_key_vault_secret_id`) or an Azure Files content share, which takes no identity. |

They warn and never stop a run, and the module works the same without them. To use them, copy the
folder at a release tag into the repository behind your policy set, and raise `enforcement_level` on
the ones that should stop a run. They need Terraform 1.17 or later. `just policy` checks them with
[`tfpolicy`](https://developer.hashicorp.com/terraform/policy/install), and the
[Terraform policy standards](https://libredevops.org/docs/documents/terraform-policy-standards) say how
they are written.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in the table
below so the reason is auditable.

| Trivy ID | Resource | Finding | Justification |
|----------|----------|---------|---------------|
| AVD-AZU-0012 | module-created storage accounts | Storage network rules do not deny by default | The module's created storage accounts carry no network rules by default, deliberately: the host and deployment service reach app storage from platform ranges, so IP allow-listing the app's published outbound IPs is not a reliable lockdown (verified live on the sibling flex module). The working lockdown is VNet integration plus service endpoints or private endpoints, which is caller topology and expressible through the per-app storage_network_rules input. |
| AVD-AZU-0060 | module-created storage accounts | Storage not encrypted with customer-managed keys | Customer-managed keys are a deliberate non-goal for function deployment package storage; platform-managed keys plus the module's default infrastructure encryption (double encryption) are the accepted posture. |
| AVD-AZU-0057 | module-created storage accounts | Legacy storage analytics logging not configured | Classic Storage Analytics logging is superseded by diagnostic settings, which belong to the caller's observability topology (the diagnostic-settings module) rather than inside this module. |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here. Where the finding is out of this module's
scope, point the justification at the Libre DevOps module that does address it (for example the
private-endpoint module). Both the file and this table are reviewed in the pull request.
