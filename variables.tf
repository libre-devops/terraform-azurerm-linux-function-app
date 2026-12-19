variable "function_apps" {
  description = <<-DESC
    Linux function apps keyed by name. Fast to get going: an entry with just an
    application_stack runtime gets a dedicated Y1 consumption plan, a keyless storage account,
    a user-assigned identity granted the full documented role set, and identity-based host
    storage (storage_uses_managed_identity) wired automatically. Flexible when it matters:
    every default has an explicit override.

    PLAN: exactly one of service_plan_key (a plan from service_plans), service_plan_id (bring
    your own), or neither (dedicated Y1 consumption plan created). Y1 stays the default because
    it is the cheapest, but Microsoft retires Linux Consumption on 30 September 2028 and adds no
    new language versions to it (.NET 10, Node.js 24, Python 3.13 and PowerShell 7.6 need
    another plan): put new apps on the flex-consumption-function-app module.

    STORAGE, three shapes: created (default), bring-your-own account via storage_account_id
    (the module can still grant roles because it has the scope; keys-on also needs
    storage_account_access_key), or the storage_key_vault_secret_id escape hatch (the caller
    owns everything; Key Vault holds the connection string). storage_shared_access_key_enabled
    defaults FALSE (keyless): the host authenticates with the identity via
    storage_uses_managed_identity plus the AzureWebJobsStorage__credential and
    AzureWebJobsStorage__clientId settings, so a keyless app needs an identity (a validation
    enforces this). Set storage_shared_access_key_enabled = true for the keys-on opt-out. The
    created account is named st plus the flattened app key; a key too long for the
    24-character limit is trimmed in the middle so its trailing instance number survives, and
    two apps landing on one name fail the plan (set storage_account_name to pin a name).

    CONTENT SHARE: Elastic Premium plans keep app content on an Azure Files share, which has no
    identity-based access, and the provider never sends the content share settings for a
    keyless app. A keyless app on Elastic Premium therefore runs without the share: deploy it
    from an external package URL (WEBSITE_RUN_FROM_PACKAGE set to a blob URL its identity can
    read), and expect scale-out to be more limited. content_share_force_disabled only changes
    anything for keys-on apps. Dedicated plans (B/S/P) have no content share.

    IDENTITY: identity is the app's own identity: unset means SystemAssigned, { type = "None" }
    means none, and UserAssigned or "SystemAssigned, UserAssigned" take identity_ids. The module
    also creates a user-assigned identity per app by default (create_user_assigned_identity),
    adds it to the app's identities, grants it the storage role set and points the host storage
    settings at it, so an app on the defaults has "SystemAssigned, UserAssigned". With
    create_user_assigned_identity = false the module grants nothing on storage and wires no host
    storage identity settings: the owner of the app's identity does. An identity-less app sets
    identity = { type = "None" } and create_user_assigned_identity = false (needs keys-on storage
    or the Key Vault shape). The created storage account has a system-assigned identity of its
    own unless storage_account_identity says otherwise ({ type = "None" } for none).

    SECURE DEFAULTS overriding the provider's: https_only true,
    ftp_publish_basic_authentication_enabled false, webdeploy_publish_basic_authentication_enabled
    false, builtin_logging_enabled false (App Insights supersedes the legacy dashboard).

    DEPLOY: dedicated and Elastic Premium plans have a deployment (Kudu/SCM) site, so the Entra
    ID push after apply (az functionapp deployment source config-zip) works with basic auth off
    and is what this repo's CI demonstrates on a B1 plan. Linux Consumption (the Y1 default) has
    no deployment site, and config-zip there uploads the package with the key-based
    AzureWebJobsStorage connection string, which a keyless app does not have, so the CLI refuses
    it: deploy a keyless Y1 app from an external package URL (WEBSITE_RUN_FROM_PACKAGE set to a
    blob URL its identity can read). zip_deploy_file relies on the basic-auth publishing
    profile, so using it requires webdeploy_publish_basic_authentication_enabled = true plus
    WEBSITE_RUN_FROM_PACKAGE or SCM_DO_BUILD_DURING_DEPLOYMENT in app_settings (a validation
    enforces the pairing).

    APP INSIGHTS: pass app_insights_connection_string and the module puts it in
    site_config.application_insights_connection_string (the provider reads an
    APPLICATIONINSIGHTS_CONNECTION_STRING app setting back into site_config, so as an app
    setting it differed on every plan; one passed in app_settings, in any case, is moved there
    too). For Entra ID ingestion set grant_app_insights_metrics_publisher = true with
    app_insights_id: the module grants Monitoring Metrics Publisher to its identity and sets the
    APPLICATIONINSIGHTS_AUTHENTICATION_STRING setting. If that role is granted outside the
    module, set app_insights_metrics_publisher_granted = true instead. Without either, the auth
    string is not set, because ingestion without the role is refused with 403.

    APP SETTINGS: a setting of your own replaces the module's of the same name in any case.
  DESC
  type = map(object({
    service_plan_key = optional(string)
    service_plan_id  = optional(string)

    # Storage (three shapes; see description).
    create_storage_account                    = optional(bool, true)
    storage_account_name                      = optional(string)
    storage_account_id                        = optional(string)
    storage_key_vault_secret_id               = optional(string)
    storage_shared_access_key_enabled         = optional(bool, false)
    storage_infrastructure_encryption_enabled = optional(bool, true)
    storage_account_access_key                = optional(string)
    storage_role_names                        = optional(list(string), ["Storage Blob Data Owner", "Storage Blob Data Contributor", "Storage Queue Data Contributor", "Storage Table Data Contributor"])
    storage_account_replication_type          = optional(string, "LRS")
    storage_network_rules = optional(object({
      default_action             = string
      bypass                     = optional(list(string), ["AzureServices"])
      ip_rules                   = optional(list(string))
      virtual_network_subnet_ids = optional(list(string))
    }))
    wire_host_storage_settings   = optional(bool, true)
    content_share_force_disabled = optional(bool)

    # The created storage account's own identity. Unset means SystemAssigned; type "None" means no
    # identity.
    storage_account_identity = optional(object({
      type         = string
      identity_ids = optional(list(string))
    }))

    # Identity.
    create_user_assigned_identity = optional(bool, true)
    # The app's own identity. Unset means SystemAssigned; type "None" means none. The module-created
    # user-assigned identity (create_user_assigned_identity) is added on top.
    identity = optional(object({
      type         = string
      identity_ids = optional(list(string))
    }))
    key_vault_reference_identity_id = optional(string)

    # Observability. The grant flag exists because the AI id is usually a same-plan module
    # output (unknown until apply), and for_each keys must stay plan-known: set it alongside
    # app_insights_id to grant Monitoring Metrics Publisher to the module-created identity.
    # app_insights_metrics_publisher_granted says that grant was made outside the module.
    app_insights_connection_string         = optional(string)
    app_insights_id                        = optional(string)
    grant_app_insights_metrics_publisher   = optional(bool, false)
    app_insights_metrics_publisher_granted = optional(bool, false)

    # Functions runtime and behaviour.
    functions_extension_version = optional(string, "~4")
    builtin_logging_enabled     = optional(bool, false)
    daily_memory_time_quota     = optional(number)

    # Security and networking.
    https_only                                     = optional(bool, true)
    public_network_access_enabled                  = optional(bool, true)
    virtual_network_subnet_id                      = optional(string)
    virtual_network_backup_restore_enabled         = optional(bool)
    vnet_image_pull_enabled                        = optional(bool)
    client_certificate_enabled                     = optional(bool)
    client_certificate_mode                        = optional(string)
    client_certificate_exclusion_paths             = optional(string)
    ftp_publish_basic_authentication_enabled       = optional(bool, false)
    webdeploy_publish_basic_authentication_enabled = optional(bool, false)
    enabled                                        = optional(bool, true)

    # Deployment. zip_deploy_file needs a plan with a deployment site (dedicated or Elastic
    # Premium, not Linux Consumption) plus the basic-auth publishing profile and
    # WEBSITE_RUN_FROM_PACKAGE or SCM_DO_BUILD_DURING_DEPLOYMENT; the Entra ID push (az
    # functionapp deployment source config-zip) on those plans needs neither.
    zip_deploy_file = optional(string)

    # Settings.
    app_settings = optional(map(string), {})
    connection_strings = optional(list(object({
      name  = string
      type  = string
      value = string
    })), [])
    sticky_settings = optional(object({
      app_setting_names       = optional(list(string))
      connection_string_names = optional(list(string))
    }))

    # Azure Files / Blob mounts.
    storage_account_mounts = optional(list(object({
      name         = string
      account_name = string
      access_key   = string
      share_name   = string
      type         = string
      mount_path   = optional(string)
    })), [])

    backup = optional(object({
      name                = string
      storage_account_url = string
      enabled             = optional(bool, true)
      schedule = object({
        frequency_interval       = number
        frequency_unit           = string
        keep_at_least_one_backup = optional(bool)
        retention_period_days    = optional(number)
        start_time               = optional(string)
      })
    }))

    site_config = optional(object({
      always_on                                     = optional(bool)
      api_definition_url                            = optional(string)
      api_management_api_id                         = optional(string)
      app_command_line                              = optional(string)
      app_scale_limit                               = optional(number)
      application_insights_connection_string        = optional(string)
      application_insights_key                      = optional(string)
      container_registry_managed_identity_client_id = optional(string)
      container_registry_use_managed_identity       = optional(bool)
      default_documents                             = optional(list(string))
      elastic_instance_minimum                      = optional(number)
      ftps_state                                    = optional(string)
      health_check_eviction_time_in_min             = optional(number)
      health_check_path                             = optional(string)
      http2_enabled                                 = optional(bool)
      ip_restriction_default_action                 = optional(string)
      load_balancing_mode                           = optional(string)
      managed_pipeline_mode                         = optional(string)
      minimum_tls_cipher_suite                      = optional(string)
      minimum_tls_version                           = optional(string)
      pre_warmed_instance_count                     = optional(number)
      remote_debugging_enabled                      = optional(bool)
      remote_debugging_version                      = optional(string)
      runtime_scale_monitoring_enabled              = optional(bool)
      scm_ip_restriction_default_action             = optional(string)
      scm_minimum_tls_version                       = optional(string)
      scm_use_main_ip_restriction                   = optional(bool)
      use_32_bit_worker                             = optional(bool)
      vnet_route_all_enabled                        = optional(bool)
      websockets_enabled                            = optional(bool)
      worker_count                                  = optional(number)

      application_stack = optional(object({
        dotnet_version              = optional(string)
        use_dotnet_isolated_runtime = optional(bool)
        java_version                = optional(string)
        node_version                = optional(string)
        powershell_core_version     = optional(string)
        python_version              = optional(string)
        use_custom_runtime          = optional(bool)
        docker = optional(list(object({
          image_name        = string
          image_tag         = string
          registry_url      = string
          registry_username = optional(string)
          registry_password = optional(string)
        })), [])
      }))

      app_service_logs = optional(object({
        disk_quota_mb         = optional(number)
        retention_period_days = optional(number)
      }))

      cors = optional(object({
        allowed_origins     = optional(list(string))
        support_credentials = optional(bool)
      }))

      ip_restrictions = optional(list(object({
        action                    = optional(string)
        description               = optional(string)
        ip_address                = optional(string)
        name                      = optional(string)
        priority                  = optional(number)
        service_tag               = optional(string)
        virtual_network_subnet_id = optional(string)
        headers = optional(list(object({
          x_azure_fdid      = optional(list(string))
          x_fd_health_probe = optional(list(string))
          x_forwarded_for   = optional(list(string))
          x_forwarded_host  = optional(list(string))
        })))
      })), [])

      scm_ip_restrictions = optional(list(object({
        action                    = optional(string)
        description               = optional(string)
        ip_address                = optional(string)
        name                      = optional(string)
        priority                  = optional(number)
        service_tag               = optional(string)
        virtual_network_subnet_id = optional(string)
        headers = optional(list(object({
          x_azure_fdid      = optional(list(string))
          x_fd_health_probe = optional(list(string))
          x_forwarded_for   = optional(list(string))
          x_forwarded_host  = optional(list(string))
        })))
      })), [])
    }), {})

    auth_settings = optional(object({
      enabled                        = bool
      additional_login_parameters    = optional(map(string))
      allowed_external_redirect_urls = optional(list(string))
      default_provider               = optional(string)
      issuer                         = optional(string)
      runtime_version                = optional(string)
      token_refresh_extension_hours  = optional(number)
      token_store_enabled            = optional(bool)
      unauthenticated_client_action  = optional(string)

      active_directory = optional(object({
        client_id                  = string
        allowed_audiences          = optional(list(string))
        client_secret              = optional(string)
        client_secret_setting_name = optional(string)
      }))
      facebook = optional(object({
        app_id                  = string
        app_secret              = optional(string)
        app_secret_setting_name = optional(string)
        oauth_scopes            = optional(list(string))
      }))
      github = optional(object({
        client_id                  = string
        client_secret              = optional(string)
        client_secret_setting_name = optional(string)
        oauth_scopes               = optional(list(string))
      }))
      google = optional(object({
        client_id                  = string
        client_secret              = optional(string)
        client_secret_setting_name = optional(string)
        oauth_scopes               = optional(list(string))
      }))
      microsoft = optional(object({
        client_id                  = string
        client_secret              = optional(string)
        client_secret_setting_name = optional(string)
        oauth_scopes               = optional(list(string))
      }))
      twitter = optional(object({
        consumer_key                 = string
        consumer_secret              = optional(string)
        consumer_secret_setting_name = optional(string)
      }))
    }))

    auth_settings_v2 = optional(object({
      auth_enabled                            = optional(bool)
      config_file_path                        = optional(string)
      default_provider                        = optional(string)
      excluded_paths                          = optional(list(string))
      forward_proxy_convention                = optional(string)
      forward_proxy_custom_host_header_name   = optional(string)
      forward_proxy_custom_scheme_header_name = optional(string)
      http_route_api_prefix                   = optional(string)
      require_authentication                  = optional(bool)
      require_https                           = optional(bool)
      runtime_version                         = optional(string)
      unauthenticated_action                  = optional(string)

      active_directory_v2 = optional(object({
        client_id                            = string
        tenant_auth_endpoint                 = string
        allowed_applications                 = optional(list(string))
        allowed_audiences                    = optional(list(string))
        allowed_groups                       = optional(list(string))
        allowed_identities                   = optional(list(string))
        client_secret_certificate_thumbprint = optional(string)
        client_secret_setting_name           = optional(string)
        jwt_allowed_client_applications      = optional(list(string))
        jwt_allowed_groups                   = optional(list(string))
        login_parameters                     = optional(map(string))
        www_authentication_disabled          = optional(bool)
      }))
      apple_v2 = optional(object({
        client_id                  = string
        client_secret_setting_name = string
      }))
      azure_static_web_app_v2 = optional(object({
        client_id = string
      }))
      custom_oidc_v2 = optional(list(object({
        client_id                     = string
        name                          = string
        openid_configuration_endpoint = string
        name_claim_type               = optional(string)
        scopes                        = optional(list(string))
      })), [])
      facebook_v2 = optional(object({
        app_id                  = string
        app_secret_setting_name = string
        graph_api_version       = optional(string)
        login_scopes            = optional(list(string))
      }))
      github_v2 = optional(object({
        client_id                  = string
        client_secret_setting_name = string
        login_scopes               = optional(list(string))
      }))
      google_v2 = optional(object({
        client_id                  = string
        client_secret_setting_name = string
        allowed_audiences          = optional(list(string))
        login_scopes               = optional(list(string))
      }))
      microsoft_v2 = optional(object({
        client_id                  = string
        client_secret_setting_name = string
        allowed_audiences          = optional(list(string))
        login_scopes               = optional(list(string))
      }))
      twitter_v2 = optional(object({
        consumer_key                 = string
        consumer_secret_setting_name = string
      }))
      login = optional(object({
        allowed_external_redirect_urls    = optional(list(string))
        cookie_expiration_convention      = optional(string)
        cookie_expiration_time            = optional(string)
        logout_endpoint                   = optional(string)
        nonce_expiration_time             = optional(string)
        preserve_url_fragments_for_logins = optional(bool)
        token_refresh_extension_time      = optional(number)
        token_store_enabled               = optional(bool)
        token_store_path                  = optional(string)
        token_store_sas_setting_name      = optional(string)
        validate_nonce                    = optional(bool)
      }), {})
    }))

    tags = optional(map(string))
  }))
  default = {}

  validation {
    condition = alltrue([
      for a in values(var.function_apps) :
      length([for v in [a.service_plan_key, a.service_plan_id] : v if v != null]) <= 1
    ])
    error_message = "Set at most one of service_plan_key or service_plan_id per app (neither means a dedicated Y1 plan is created)."
  }

  validation {
    condition     = alltrue([for a in values(var.function_apps) : a.service_plan_key == null || contains(keys(var.service_plans), coalesce(a.service_plan_key, "-"))])
    error_message = "service_plan_key must reference a key in service_plans."
  }

  validation {
    condition = alltrue([
      for a in values(var.function_apps) :
      length([for v in [a.storage_account_id, a.storage_key_vault_secret_id] : v if v != null]) <= 1 && (a.storage_account_id == null && a.storage_key_vault_secret_id == null ? true : !a.create_storage_account)
    ])
    error_message = "Pick ONE storage shape per app: created (create_storage_account, the default), bring-your-own via storage_account_id, or storage_key_vault_secret_id (and set create_storage_account = false with either of the latter two)."
  }

  validation {
    condition = alltrue([
      for a in values(var.function_apps) :
      a.storage_key_vault_secret_id == null || (!a.wire_host_storage_settings && a.storage_account_access_key == null)
    ])
    error_message = "storage_key_vault_secret_id is caller-owned: set wire_host_storage_settings = false and pass no storage_account_access_key."
  }

  validation {
    condition = alltrue([
      for a in values(var.function_apps) :
      a.storage_account_access_key == null || a.storage_shared_access_key_enabled || !a.create_storage_account
    ])
    error_message = "A passed storage_account_access_key needs storage_shared_access_key_enabled = true on a created account."
  }

  validation {
    condition = alltrue([
      for a in values(var.function_apps) :
      a.storage_account_id == null || !a.storage_shared_access_key_enabled || a.storage_account_access_key != null
    ])
    error_message = "Bring-your-own storage (storage_account_id) with storage_shared_access_key_enabled = true needs storage_account_access_key: the module cannot read a key from an account it does not manage. Pass the key, or leave keys off for identity auth."
  }

  validation {
    condition = alltrue([
      for a in values(var.function_apps) :
      a.storage_shared_access_key_enabled || a.create_user_assigned_identity || try(a.identity.type, "SystemAssigned") != "None" || !(a.create_storage_account || a.storage_account_id != null)
    ])
    error_message = "Keyless host storage (storage_shared_access_key_enabled = false, the default) authenticates with an identity, and this app has none: keep create_user_assigned_identity = true, leave identity unset (SystemAssigned) or pass one, or set storage_shared_access_key_enabled = true."
  }

  validation {
    condition = alltrue([
      for a in values(var.function_apps) :
      a.storage_account_identity == null || contains(["None", "SystemAssigned", "UserAssigned", "SystemAssigned, UserAssigned"], try(a.storage_account_identity.type, ""))
    ])
    error_message = "storage_account_identity.type must be None, SystemAssigned, UserAssigned or \"SystemAssigned, UserAssigned\" (leave storage_account_identity unset for SystemAssigned)."
  }

  validation {
    condition = alltrue([
      for a in values(var.function_apps) : a.storage_account_identity == null ? true : (
        strcontains(try(a.storage_account_identity.type, ""), "UserAssigned") ? length(coalesce(try(a.storage_account_identity.identity_ids, null), [])) > 0 : length(coalesce(try(a.storage_account_identity.identity_ids, null), [])) == 0
      )
    ])
    error_message = "storage_account_identity.identity_ids is required for a UserAssigned identity type and not allowed for None or SystemAssigned."
  }

  # Only the module-created account takes an identity from here: storage you bring keeps whatever
  # identity you gave it, so a setting for it would otherwise do nothing without a word.
  validation {
    condition     = alltrue([for a in values(var.function_apps) : a.storage_account_identity == null || a.create_storage_account])
    error_message = "storage_account_identity sets the identity of the module-created storage account: it needs create_storage_account = true. Give storage you bring its identity where you create it."
  }

  validation {
    condition = alltrue([
      for a in values(var.function_apps) :
      a.zip_deploy_file == null || (
        a.webdeploy_publish_basic_authentication_enabled &&
        (contains(keys(a.app_settings), "WEBSITE_RUN_FROM_PACKAGE") || contains(keys(a.app_settings), "SCM_DO_BUILD_DURING_DEPLOYMENT"))
      )
    ])
    error_message = "zip_deploy_file relies on the basic-auth publishing profile: set webdeploy_publish_basic_authentication_enabled = true and WEBSITE_RUN_FROM_PACKAGE = \"1\" (or SCM_DO_BUILD_DURING_DEPLOYMENT = \"true\") in app_settings, or deploy with the AAD push after apply instead (see the README)."
  }

  validation {
    condition = alltrue([
      for a in values(var.function_apps) :
      a.identity == null || contains(["None", "SystemAssigned", "UserAssigned", "SystemAssigned, UserAssigned"], try(a.identity.type, ""))
    ])
    error_message = "identity.type must be None, SystemAssigned, UserAssigned or \"SystemAssigned, UserAssigned\" (leave identity unset for SystemAssigned)."
  }

  validation {
    condition = alltrue([
      for a in values(var.function_apps) : a.identity == null ? true : (
        strcontains(try(a.identity.type, ""), "UserAssigned") ? length(coalesce(try(a.identity.identity_ids, null), [])) > 0 : length(coalesce(try(a.identity.identity_ids, null), [])) == 0
      )
    ])
    error_message = "identity_ids is required for a UserAssigned identity type and not allowed for None or SystemAssigned."
  }

  validation {
    condition     = alltrue([for a in values(var.function_apps) : !(a.grant_app_insights_metrics_publisher || a.app_insights_metrics_publisher_granted) || a.create_user_assigned_identity])
    error_message = "grant_app_insights_metrics_publisher and app_insights_metrics_publisher_granted need the module-created identity (create_user_assigned_identity = true); with your own identity, grant Monitoring Metrics Publisher and set APPLICATIONINSIGHTS_AUTHENTICATION_STRING in app_settings yourself."
  }

  validation {
    condition     = alltrue([for a in values(var.function_apps) : !a.grant_app_insights_metrics_publisher || a.app_insights_id != null])
    error_message = "grant_app_insights_metrics_publisher = true needs app_insights_id: the Monitoring Metrics Publisher grant is scoped to that Application Insights resource."
  }

  validation {
    condition     = alltrue([for a in values(var.function_apps) : a.client_certificate_mode == null ? true : contains(["Required", "Optional", "OptionalInteractiveUser"], a.client_certificate_mode)])
    error_message = "client_certificate_mode must be Required, Optional, or OptionalInteractiveUser."
  }

  validation {
    condition = alltrue([
      for a in values(var.function_apps) :
      try(a.site_config.cors, null) == null ? true : !(coalesce(a.site_config.cors.support_credentials, false) && contains(coalesce(a.site_config.cors.allowed_origins, []), "*"))
    ])
    error_message = "CORS cannot combine the * wildcard origin with support_credentials = true."
  }

  validation {
    condition = alltrue([
      for a in values(var.function_apps) :
      !contains(["VS2017", "VS2019"], coalesce(try(a.site_config.remote_debugging_version, null), "-"))
    ])
    error_message = "site_config.remote_debugging_version no longer accepts VS2017 or VS2019 (azurerm 5): use VS2022."
  }
}

variable "location" {
  description = "Azure region for all resources in this module."
  type        = string
}

variable "resource_group_id" {
  description = "Id of the resource group the apps live in; the module parses the name from it."
  type        = string

  validation {
    condition     = can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+$", var.resource_group_id))
    error_message = "resource_group_id must be a resource group id (/subscriptions/<sub>/resourceGroups/<name>)."
  }
}

variable "service_plans" {
  description = <<-DESC
    App service plans keyed by name, shareable by multiple apps via service_plan_key. sku_name
    defaults to Y1 (Linux consumption, retiring on 30 September 2028 with no new language
    versions; use the flex-consumption-function-app module for new serverless apps); anything
    the platform supports is accepted (B1/S1/P1v3 dedicated, EP1-EP3 elastic premium, and so
    on). app_service_environment_id places the plan on an App Service Environment. Apps that
    reference no plan get their own dedicated Y1 plan automatically.
  DESC
  type = map(object({
    os_type                      = optional(string, "Linux")
    sku_name                     = optional(string, "Y1")
    app_service_environment_id   = optional(string)
    maximum_elastic_worker_count = optional(number)
    per_site_scaling_enabled     = optional(bool)
    worker_count                 = optional(number)
    zone_balancing_enabled       = optional(bool)
    tags                         = optional(map(string))
  }))
  default = {}
}

variable "tags" {
  description = "Tags applied to all resources; per-app and per-plan tags override these."
  type        = map(string)
  default     = {}
}
