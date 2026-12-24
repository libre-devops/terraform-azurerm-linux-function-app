# The secure defaults of this module's Linux function apps. In an HCP Terraform or Terraform
# Enterprise policy set they check every azurerm_linux_function_app in a plan, whichever module or
# resource block it comes from.
policy {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 5.0.0, < 6.0.0"
    }
  }
}

resource_policy "azurerm_linux_function_app" "https_only" {
  enforcement_level = "advisory"

  enforce {
    condition     = attrs.https_only == true
    error_message = "Set https_only to true, so that plain HTTP requests are redirected to HTTPS."
  }
}

resource_policy "azurerm_linux_function_app" "minimum_tls_1_2" {
  enforcement_level = "advisory"

  enforce {
    condition = core::anytrue([
      for site in attrs.site_config : site.minimum_tls_version == "1.2" || site.minimum_tls_version == "1.3"
    ])
    error_message = "Set minimum_tls_version in site_config to 1.2 or 1.3, so that nobody can connect with TLS 1.0 or 1.1, which are no longer considered secure."
  }
}

resource_policy "azurerm_linux_function_app" "ftp_basic_auth_off" {
  enforcement_level = "advisory"

  enforce {
    condition     = attrs.ftp_publish_basic_authentication_enabled == false
    error_message = "Set ftp_publish_basic_authentication_enabled to false, so that nobody can sign in over FTP with the publishing user name and password."
  }
}

resource_policy "azurerm_linux_function_app" "webdeploy_basic_auth_off" {
  enforcement_level = "advisory"

  enforce {
    condition     = attrs.webdeploy_publish_basic_authentication_enabled == false
    error_message = "Set webdeploy_publish_basic_authentication_enabled to false, so that a deployment signs in with Microsoft Entra ID and not with the publishing password. Ignore this if the app uses zip_deploy_file, which needs that password."
  }
}

resource_policy "azurerm_linux_function_app" "keyless_host_storage" {
  enforcement_level = "advisory"

  enforce {
    condition     = attrs.storage_uses_managed_identity == true
    error_message = "Set storage_uses_managed_identity to true (storage_shared_access_key_enabled = false in the Libre DevOps module), so that the app reaches its host storage with an identity and not with an account key. Ignore this if the app uses a key on purpose, such as a connection string kept in Key Vault (storage_key_vault_secret_id) or an Azure Files content share, which takes no identity."
  }
}
