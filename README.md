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

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 5.0.0, < 6.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | 5.16.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [azurerm_linux_function_app.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/linux_function_app) | resource |
| [azurerm_role_assignment.app_insights](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_role_assignment.storage](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_service_plan.auto](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/service_plan) | resource |
| [azurerm_service_plan.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/service_plan) | resource |
| [azurerm_storage_account.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_account) | resource |
| [azurerm_user_assigned_identity.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/user_assigned_identity) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_function_apps"></a> [function\_apps](#input\_function\_apps) | Linux function apps keyed by name. Fast to get going: an entry with just an<br/>application\_stack runtime gets a dedicated Y1 consumption plan, a keyless storage account,<br/>a user-assigned identity granted the full documented role set, and identity-based host<br/>storage (storage\_uses\_managed\_identity) wired automatically. Flexible when it matters:<br/>every default has an explicit override.<br/><br/>PLAN: exactly one of service\_plan\_key (a plan from service\_plans), service\_plan\_id (bring<br/>your own), or neither (dedicated Y1 consumption plan created). Y1 stays the default because<br/>it is the cheapest, but Microsoft retires Linux Consumption on 30 September 2028 and adds no<br/>new language versions to it (.NET 10, Node.js 24, Python 3.13 and PowerShell 7.6 need<br/>another plan): put new apps on the flex-consumption-function-app module.<br/><br/>STORAGE, three shapes: created (default), bring-your-own account via storage\_account\_id<br/>(the module can still grant roles because it has the scope; keys-on also needs<br/>storage\_account\_access\_key), or the storage\_key\_vault\_secret\_id escape hatch (the caller<br/>owns everything; Key Vault holds the connection string). storage\_shared\_access\_key\_enabled<br/>defaults FALSE (keyless): the host authenticates with the identity via<br/>storage\_uses\_managed\_identity plus the AzureWebJobsStorage\_\_credential and<br/>AzureWebJobsStorage\_\_clientId settings, so a keyless app needs an identity (a validation<br/>enforces this). Set storage\_shared\_access\_key\_enabled = true for the keys-on opt-out. The<br/>created account is named st plus the flattened app key; a key too long for the<br/>24-character limit is trimmed in the middle so its trailing instance number survives, and<br/>two apps landing on one name fail the plan (set storage\_account\_name to pin a name).<br/><br/>CONTENT SHARE: Elastic Premium plans keep app content on an Azure Files share, which has no<br/>identity-based access, and the provider never sends the content share settings for a<br/>keyless app. A keyless app on Elastic Premium therefore runs without the share: deploy it<br/>from an external package URL (WEBSITE\_RUN\_FROM\_PACKAGE set to a blob URL its identity can<br/>read), and expect scale-out to be more limited. content\_share\_force\_disabled only changes<br/>anything for keys-on apps. Dedicated plans (B/S/P) have no content share.<br/><br/>IDENTITY: identity is the app's own identity: unset means SystemAssigned, { type = "None" }<br/>means none, and UserAssigned or "SystemAssigned, UserAssigned" take identity\_ids. The module<br/>also creates a user-assigned identity per app by default (create\_user\_assigned\_identity),<br/>adds it to the app's identities, grants it the storage role set and points the host storage<br/>settings at it, so an app on the defaults has "SystemAssigned, UserAssigned". With<br/>create\_user\_assigned\_identity = false the module grants nothing on storage and wires no host<br/>storage identity settings: the owner of the app's identity does. An identity-less app sets<br/>identity = { type = "None" } and create\_user\_assigned\_identity = false (needs keys-on storage<br/>or the Key Vault shape). The created storage account has a system-assigned identity of its<br/>own unless storage\_account\_identity says otherwise ({ type = "None" } for none).<br/><br/>SECURE DEFAULTS overriding the provider's: https\_only true,<br/>ftp\_publish\_basic\_authentication\_enabled false, webdeploy\_publish\_basic\_authentication\_enabled<br/>false, builtin\_logging\_enabled false (App Insights supersedes the legacy dashboard).<br/><br/>DEPLOY: dedicated and Elastic Premium plans have a deployment (Kudu/SCM) site, so the Entra<br/>ID push after apply (az functionapp deployment source config-zip) works with basic auth off<br/>and is what this repo's CI demonstrates on a B1 plan. Linux Consumption (the Y1 default) has<br/>no deployment site, and config-zip there uploads the package with the key-based<br/>AzureWebJobsStorage connection string, which a keyless app does not have, so the CLI refuses<br/>it: deploy a keyless Y1 app from an external package URL (WEBSITE\_RUN\_FROM\_PACKAGE set to a<br/>blob URL its identity can read). zip\_deploy\_file relies on the basic-auth publishing<br/>profile, so using it requires webdeploy\_publish\_basic\_authentication\_enabled = true plus<br/>WEBSITE\_RUN\_FROM\_PACKAGE or SCM\_DO\_BUILD\_DURING\_DEPLOYMENT in app\_settings (a validation<br/>enforces the pairing).<br/><br/>APP INSIGHTS: pass app\_insights\_connection\_string and the module puts it in<br/>site\_config.application\_insights\_connection\_string (the provider reads an<br/>APPLICATIONINSIGHTS\_CONNECTION\_STRING app setting back into site\_config, so as an app<br/>setting it differed on every plan; one passed in app\_settings, in any case, is moved there<br/>too). For Entra ID ingestion set grant\_app\_insights\_metrics\_publisher = true with<br/>app\_insights\_id: the module grants Monitoring Metrics Publisher to its identity and sets the<br/>APPLICATIONINSIGHTS\_AUTHENTICATION\_STRING setting. If that role is granted outside the<br/>module, set app\_insights\_metrics\_publisher\_granted = true instead. Without either, the auth<br/>string is not set, because ingestion without the role is refused with 403.<br/><br/>APP SETTINGS: a setting of your own replaces the module's of the same name in any case. | <pre>map(object({<br/>    service_plan_key = optional(string)<br/>    service_plan_id  = optional(string)<br/><br/>    # Storage (three shapes; see description).<br/>    create_storage_account                    = optional(bool, true)<br/>    storage_account_name                      = optional(string)<br/>    storage_account_id                        = optional(string)<br/>    storage_key_vault_secret_id               = optional(string)<br/>    storage_shared_access_key_enabled         = optional(bool, false)<br/>    storage_infrastructure_encryption_enabled = optional(bool, true)<br/>    storage_account_access_key                = optional(string)<br/>    storage_role_names                        = optional(list(string), ["Storage Blob Data Owner", "Storage Blob Data Contributor", "Storage Queue Data Contributor", "Storage Table Data Contributor"])<br/>    storage_account_replication_type          = optional(string, "LRS")<br/>    storage_network_rules = optional(object({<br/>      default_action             = string<br/>      bypass                     = optional(list(string), ["AzureServices"])<br/>      ip_rules                   = optional(list(string))<br/>      virtual_network_subnet_ids = optional(list(string))<br/>    }))<br/>    wire_host_storage_settings   = optional(bool, true)<br/>    content_share_force_disabled = optional(bool)<br/><br/>    # The created storage account's own identity. Unset means SystemAssigned; type "None" means no<br/>    # identity.<br/>    storage_account_identity = optional(object({<br/>      type         = string<br/>      identity_ids = optional(list(string))<br/>    }))<br/><br/>    # Identity.<br/>    create_user_assigned_identity = optional(bool, true)<br/>    # The app's own identity. Unset means SystemAssigned; type "None" means none. The module-created<br/>    # user-assigned identity (create_user_assigned_identity) is added on top.<br/>    identity = optional(object({<br/>      type         = string<br/>      identity_ids = optional(list(string))<br/>    }))<br/>    key_vault_reference_identity_id = optional(string)<br/><br/>    # Observability. The grant flag exists because the AI id is usually a same-plan module<br/>    # output (unknown until apply), and for_each keys must stay plan-known: set it alongside<br/>    # app_insights_id to grant Monitoring Metrics Publisher to the module-created identity.<br/>    # app_insights_metrics_publisher_granted says that grant was made outside the module.<br/>    app_insights_connection_string         = optional(string)<br/>    app_insights_id                        = optional(string)<br/>    grant_app_insights_metrics_publisher   = optional(bool, false)<br/>    app_insights_metrics_publisher_granted = optional(bool, false)<br/><br/>    # Functions runtime and behaviour.<br/>    functions_extension_version = optional(string, "~4")<br/>    builtin_logging_enabled     = optional(bool, false)<br/>    daily_memory_time_quota     = optional(number)<br/><br/>    # Security and networking.<br/>    https_only                                     = optional(bool, true)<br/>    public_network_access_enabled                  = optional(bool, true)<br/>    virtual_network_subnet_id                      = optional(string)<br/>    virtual_network_backup_restore_enabled         = optional(bool)<br/>    vnet_image_pull_enabled                        = optional(bool)<br/>    client_certificate_enabled                     = optional(bool)<br/>    client_certificate_mode                        = optional(string)<br/>    client_certificate_exclusion_paths             = optional(string)<br/>    ftp_publish_basic_authentication_enabled       = optional(bool, false)<br/>    webdeploy_publish_basic_authentication_enabled = optional(bool, false)<br/>    enabled                                        = optional(bool, true)<br/><br/>    # Deployment. zip_deploy_file needs a plan with a deployment site (dedicated or Elastic<br/>    # Premium, not Linux Consumption) plus the basic-auth publishing profile and<br/>    # WEBSITE_RUN_FROM_PACKAGE or SCM_DO_BUILD_DURING_DEPLOYMENT; the Entra ID push (az<br/>    # functionapp deployment source config-zip) on those plans needs neither.<br/>    zip_deploy_file = optional(string)<br/><br/>    # Settings.<br/>    app_settings = optional(map(string), {})<br/>    connection_strings = optional(list(object({<br/>      name  = string<br/>      type  = string<br/>      value = string<br/>    })), [])<br/>    sticky_settings = optional(object({<br/>      app_setting_names       = optional(list(string))<br/>      connection_string_names = optional(list(string))<br/>    }))<br/><br/>    # Azure Files / Blob mounts.<br/>    storage_account_mounts = optional(list(object({<br/>      name         = string<br/>      account_name = string<br/>      access_key   = string<br/>      share_name   = string<br/>      type         = string<br/>      mount_path   = optional(string)<br/>    })), [])<br/><br/>    backup = optional(object({<br/>      name                = string<br/>      storage_account_url = string<br/>      enabled             = optional(bool, true)<br/>      schedule = object({<br/>        frequency_interval       = number<br/>        frequency_unit           = string<br/>        keep_at_least_one_backup = optional(bool)<br/>        retention_period_days    = optional(number)<br/>        start_time               = optional(string)<br/>      })<br/>    }))<br/><br/>    site_config = optional(object({<br/>      always_on                                     = optional(bool)<br/>      api_definition_url                            = optional(string)<br/>      api_management_api_id                         = optional(string)<br/>      app_command_line                              = optional(string)<br/>      app_scale_limit                               = optional(number)<br/>      application_insights_connection_string        = optional(string)<br/>      application_insights_key                      = optional(string)<br/>      container_registry_managed_identity_client_id = optional(string)<br/>      container_registry_use_managed_identity       = optional(bool)<br/>      default_documents                             = optional(list(string))<br/>      elastic_instance_minimum                      = optional(number)<br/>      ftps_state                                    = optional(string)<br/>      health_check_eviction_time_in_min             = optional(number)<br/>      health_check_path                             = optional(string)<br/>      http2_enabled                                 = optional(bool)<br/>      ip_restriction_default_action                 = optional(string)<br/>      load_balancing_mode                           = optional(string)<br/>      managed_pipeline_mode                         = optional(string)<br/>      minimum_tls_cipher_suite                      = optional(string)<br/>      minimum_tls_version                           = optional(string)<br/>      pre_warmed_instance_count                     = optional(number)<br/>      remote_debugging_enabled                      = optional(bool)<br/>      remote_debugging_version                      = optional(string)<br/>      runtime_scale_monitoring_enabled              = optional(bool)<br/>      scm_ip_restriction_default_action             = optional(string)<br/>      scm_minimum_tls_version                       = optional(string)<br/>      scm_use_main_ip_restriction                   = optional(bool)<br/>      use_32_bit_worker                             = optional(bool)<br/>      vnet_route_all_enabled                        = optional(bool)<br/>      websockets_enabled                            = optional(bool)<br/>      worker_count                                  = optional(number)<br/><br/>      application_stack = optional(object({<br/>        dotnet_version              = optional(string)<br/>        use_dotnet_isolated_runtime = optional(bool)<br/>        java_version                = optional(string)<br/>        node_version                = optional(string)<br/>        powershell_core_version     = optional(string)<br/>        python_version              = optional(string)<br/>        use_custom_runtime          = optional(bool)<br/>        docker = optional(list(object({<br/>          image_name        = string<br/>          image_tag         = string<br/>          registry_url      = string<br/>          registry_username = optional(string)<br/>          registry_password = optional(string)<br/>        })), [])<br/>      }))<br/><br/>      app_service_logs = optional(object({<br/>        disk_quota_mb         = optional(number)<br/>        retention_period_days = optional(number)<br/>      }))<br/><br/>      cors = optional(object({<br/>        allowed_origins     = optional(list(string))<br/>        support_credentials = optional(bool)<br/>      }))<br/><br/>      ip_restrictions = optional(list(object({<br/>        action                    = optional(string)<br/>        description               = optional(string)<br/>        ip_address                = optional(string)<br/>        name                      = optional(string)<br/>        priority                  = optional(number)<br/>        service_tag               = optional(string)<br/>        virtual_network_subnet_id = optional(string)<br/>        headers = optional(list(object({<br/>          x_azure_fdid      = optional(list(string))<br/>          x_fd_health_probe = optional(list(string))<br/>          x_forwarded_for   = optional(list(string))<br/>          x_forwarded_host  = optional(list(string))<br/>        })))<br/>      })), [])<br/><br/>      scm_ip_restrictions = optional(list(object({<br/>        action                    = optional(string)<br/>        description               = optional(string)<br/>        ip_address                = optional(string)<br/>        name                      = optional(string)<br/>        priority                  = optional(number)<br/>        service_tag               = optional(string)<br/>        virtual_network_subnet_id = optional(string)<br/>        headers = optional(list(object({<br/>          x_azure_fdid      = optional(list(string))<br/>          x_fd_health_probe = optional(list(string))<br/>          x_forwarded_for   = optional(list(string))<br/>          x_forwarded_host  = optional(list(string))<br/>        })))<br/>      })), [])<br/>    }), {})<br/><br/>    auth_settings = optional(object({<br/>      enabled                        = bool<br/>      additional_login_parameters    = optional(map(string))<br/>      allowed_external_redirect_urls = optional(list(string))<br/>      default_provider               = optional(string)<br/>      issuer                         = optional(string)<br/>      runtime_version                = optional(string)<br/>      token_refresh_extension_hours  = optional(number)<br/>      token_store_enabled            = optional(bool)<br/>      unauthenticated_client_action  = optional(string)<br/><br/>      active_directory = optional(object({<br/>        client_id                  = string<br/>        allowed_audiences          = optional(list(string))<br/>        client_secret              = optional(string)<br/>        client_secret_setting_name = optional(string)<br/>      }))<br/>      facebook = optional(object({<br/>        app_id                  = string<br/>        app_secret              = optional(string)<br/>        app_secret_setting_name = optional(string)<br/>        oauth_scopes            = optional(list(string))<br/>      }))<br/>      github = optional(object({<br/>        client_id                  = string<br/>        client_secret              = optional(string)<br/>        client_secret_setting_name = optional(string)<br/>        oauth_scopes               = optional(list(string))<br/>      }))<br/>      google = optional(object({<br/>        client_id                  = string<br/>        client_secret              = optional(string)<br/>        client_secret_setting_name = optional(string)<br/>        oauth_scopes               = optional(list(string))<br/>      }))<br/>      microsoft = optional(object({<br/>        client_id                  = string<br/>        client_secret              = optional(string)<br/>        client_secret_setting_name = optional(string)<br/>        oauth_scopes               = optional(list(string))<br/>      }))<br/>      twitter = optional(object({<br/>        consumer_key                 = string<br/>        consumer_secret              = optional(string)<br/>        consumer_secret_setting_name = optional(string)<br/>      }))<br/>    }))<br/><br/>    auth_settings_v2 = optional(object({<br/>      auth_enabled                            = optional(bool)<br/>      config_file_path                        = optional(string)<br/>      default_provider                        = optional(string)<br/>      excluded_paths                          = optional(list(string))<br/>      forward_proxy_convention                = optional(string)<br/>      forward_proxy_custom_host_header_name   = optional(string)<br/>      forward_proxy_custom_scheme_header_name = optional(string)<br/>      http_route_api_prefix                   = optional(string)<br/>      require_authentication                  = optional(bool)<br/>      require_https                           = optional(bool)<br/>      runtime_version                         = optional(string)<br/>      unauthenticated_action                  = optional(string)<br/><br/>      active_directory_v2 = optional(object({<br/>        client_id                            = string<br/>        tenant_auth_endpoint                 = string<br/>        allowed_applications                 = optional(list(string))<br/>        allowed_audiences                    = optional(list(string))<br/>        allowed_groups                       = optional(list(string))<br/>        allowed_identities                   = optional(list(string))<br/>        client_secret_certificate_thumbprint = optional(string)<br/>        client_secret_setting_name           = optional(string)<br/>        jwt_allowed_client_applications      = optional(list(string))<br/>        jwt_allowed_groups                   = optional(list(string))<br/>        login_parameters                     = optional(map(string))<br/>        www_authentication_disabled          = optional(bool)<br/>      }))<br/>      apple_v2 = optional(object({<br/>        client_id                  = string<br/>        client_secret_setting_name = string<br/>      }))<br/>      azure_static_web_app_v2 = optional(object({<br/>        client_id = string<br/>      }))<br/>      custom_oidc_v2 = optional(list(object({<br/>        client_id                     = string<br/>        name                          = string<br/>        openid_configuration_endpoint = string<br/>        name_claim_type               = optional(string)<br/>        scopes                        = optional(list(string))<br/>      })), [])<br/>      facebook_v2 = optional(object({<br/>        app_id                  = string<br/>        app_secret_setting_name = string<br/>        graph_api_version       = optional(string)<br/>        login_scopes            = optional(list(string))<br/>      }))<br/>      github_v2 = optional(object({<br/>        client_id                  = string<br/>        client_secret_setting_name = string<br/>        login_scopes               = optional(list(string))<br/>      }))<br/>      google_v2 = optional(object({<br/>        client_id                  = string<br/>        client_secret_setting_name = string<br/>        allowed_audiences          = optional(list(string))<br/>        login_scopes               = optional(list(string))<br/>      }))<br/>      microsoft_v2 = optional(object({<br/>        client_id                  = string<br/>        client_secret_setting_name = string<br/>        allowed_audiences          = optional(list(string))<br/>        login_scopes               = optional(list(string))<br/>      }))<br/>      twitter_v2 = optional(object({<br/>        consumer_key                 = string<br/>        consumer_secret_setting_name = string<br/>      }))<br/>      login = optional(object({<br/>        allowed_external_redirect_urls    = optional(list(string))<br/>        cookie_expiration_convention      = optional(string)<br/>        cookie_expiration_time            = optional(string)<br/>        logout_endpoint                   = optional(string)<br/>        nonce_expiration_time             = optional(string)<br/>        preserve_url_fragments_for_logins = optional(bool)<br/>        token_refresh_extension_time      = optional(number)<br/>        token_store_enabled               = optional(bool)<br/>        token_store_path                  = optional(string)<br/>        token_store_sas_setting_name      = optional(string)<br/>        validate_nonce                    = optional(bool)<br/>      }), {})<br/>    }))<br/><br/>    tags = optional(map(string))<br/>  }))</pre> | `{}` | no |
| <a name="input_location"></a> [location](#input\_location) | Azure region for all resources in this module. | `string` | n/a | yes |
| <a name="input_resource_group_id"></a> [resource\_group\_id](#input\_resource\_group\_id) | Id of the resource group the apps live in; the module parses the name from it. | `string` | n/a | yes |
| <a name="input_service_plans"></a> [service\_plans](#input\_service\_plans) | App service plans keyed by name, shareable by multiple apps via service\_plan\_key. sku\_name<br/>defaults to Y1 (Linux consumption, retiring on 30 September 2028 with no new language<br/>versions; use the flex-consumption-function-app module for new serverless apps); anything<br/>the platform supports is accepted (B1/S1/P1v3 dedicated, EP1-EP3 elastic premium, and so<br/>on). app\_service\_environment\_id places the plan on an App Service Environment. Apps that<br/>reference no plan get their own dedicated Y1 plan automatically. | <pre>map(object({<br/>    os_type                      = optional(string, "Linux")<br/>    sku_name                     = optional(string, "Y1")<br/>    app_service_environment_id   = optional(string)<br/>    maximum_elastic_worker_count = optional(number)<br/>    per_site_scaling_enabled     = optional(bool)<br/>    worker_count                 = optional(number)<br/>    zone_balancing_enabled       = optional(bool)<br/>    tags                         = optional(map(string))<br/>  }))</pre> | `{}` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags applied to all resources; per-app and per-plan tags override these. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_default_hostnames"></a> [default\_hostnames](#output\_default\_hostnames) | Map of app name to default hostname. |
| <a name="output_function_app_ids"></a> [function\_app\_ids](#output\_function\_app\_ids) | Map of app name to app id. |
| <a name="output_function_app_ids_zipmap"></a> [function\_app\_ids\_zipmap](#output\_function\_app\_ids\_zipmap) | Map of app name to { name, id } for easy composition. |
| <a name="output_function_apps"></a> [function\_apps](#output\_function\_apps) | Map of app name to the full linux function app object. Sensitive as a whole because the object carries storage\_account\_access\_key and the site credentials; the ids, hostnames, and identity maps alongside stay plain for composition. |
| <a name="output_identity_principal_ids"></a> [identity\_principal\_ids](#output\_identity\_principal\_ids) | Map of app name to { system\_assigned, user\_assigned } principal ids (nulls where an identity kind is absent). |
| <a name="output_possible_outbound_ip_address_lists"></a> [possible\_outbound\_ip\_address\_lists](#output\_possible\_outbound\_ip\_address\_lists) | Map of app name to the possible outbound IP address list. |
| <a name="output_service_plan_ids"></a> [service\_plan\_ids](#output\_service\_plan\_ids) | Map of plan name (or app name for auto-created plans) to plan id. |
| <a name="output_storage_account_identity_principal_ids"></a> [storage\_account\_identity\_principal\_ids](#output\_storage\_account\_identity\_principal\_ids) | Map of app name to the principal id of the module-created storage account's system-assigned identity (only apps with create\_storage\_account; null where it has none: storage\_account\_identity None or UserAssigned only). |
| <a name="output_storage_account_ids"></a> [storage\_account\_ids](#output\_storage\_account\_ids) | Map of app name to the module-created storage account id (only apps with create\_storage\_account). |
| <a name="output_storage_account_names"></a> [storage\_account\_names](#output\_storage\_account\_names) | Map of app name to the module-created storage account name (only apps with create\_storage\_account). |
| <a name="output_user_assigned_identity_ids"></a> [user\_assigned\_identity\_ids](#output\_user\_assigned\_identity\_ids) | Map of app name to the module-created user assigned identity id (only apps with create\_user\_assigned\_identity). |
<!-- END_TF_DOCS -->
