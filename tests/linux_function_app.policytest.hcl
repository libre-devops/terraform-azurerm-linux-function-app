policytest {
  targets = ["linux_function_app.policy.hcl"]
}

# What the module builds when only the required inputs are given. It leaves minimum_tls_version out,
# and the provider plans 1.2.
resource "azurerm_linux_function_app" "module_defaults" {
  attrs = {
    https_only                                     = true
    ftp_publish_basic_authentication_enabled       = false
    webdeploy_publish_basic_authentication_enabled = false
    storage_uses_managed_identity                  = true
    site_config                                    = [{ minimum_tls_version = "1.2" }]
  }
}

resource "azurerm_linux_function_app" "tls_1_3" {
  attrs = {
    https_only                                     = true
    ftp_publish_basic_authentication_enabled       = false
    webdeploy_publish_basic_authentication_enabled = false
    storage_uses_managed_identity                  = true
    site_config                                    = [{ minimum_tls_version = "1.3" }]
  }
}

resource "azurerm_linux_function_app" "http_allowed" {
  expect_failure = true
  attrs = {
    https_only                                     = false
    ftp_publish_basic_authentication_enabled       = false
    webdeploy_publish_basic_authentication_enabled = false
    storage_uses_managed_identity                  = true
    site_config                                    = [{ minimum_tls_version = "1.2" }]
  }
}

resource "azurerm_linux_function_app" "tls_1_1" {
  expect_failure = true
  attrs = {
    https_only                                     = true
    ftp_publish_basic_authentication_enabled       = false
    webdeploy_publish_basic_authentication_enabled = false
    storage_uses_managed_identity                  = true
    site_config                                    = [{ minimum_tls_version = "1.1" }]
  }
}

resource "azurerm_linux_function_app" "tls_version_null" {
  expect_failure = true
  attrs = {
    https_only                                     = true
    ftp_publish_basic_authentication_enabled       = false
    webdeploy_publish_basic_authentication_enabled = false
    storage_uses_managed_identity                  = true
    site_config                                    = [{ minimum_tls_version = null }]
  }
}

resource "azurerm_linux_function_app" "no_site_config" {
  expect_failure = true
  attrs = {
    https_only                                     = true
    ftp_publish_basic_authentication_enabled       = false
    webdeploy_publish_basic_authentication_enabled = false
    storage_uses_managed_identity                  = true
    site_config                                    = []
  }
}

resource "azurerm_linux_function_app" "ftp_password_allowed" {
  expect_failure = true
  attrs = {
    https_only                                     = true
    ftp_publish_basic_authentication_enabled       = true
    webdeploy_publish_basic_authentication_enabled = false
    storage_uses_managed_identity                  = true
    site_config                                    = [{ minimum_tls_version = "1.2" }]
  }
}

resource "azurerm_linux_function_app" "webdeploy_password_allowed" {
  expect_failure = true
  attrs = {
    https_only                                     = true
    ftp_publish_basic_authentication_enabled       = false
    webdeploy_publish_basic_authentication_enabled = true
    storage_uses_managed_identity                  = true
    site_config                                    = [{ minimum_tls_version = "1.2" }]
  }
}

resource "azurerm_linux_function_app" "storage_with_an_account_key" {
  expect_failure = true
  attrs = {
    https_only                                     = true
    ftp_publish_basic_authentication_enabled       = false
    webdeploy_publish_basic_authentication_enabled = false
    storage_uses_managed_identity                  = false
    site_config                                    = [{ minimum_tls_version = "1.2" }]
  }
}

# What the module sends for storage_key_vault_secret_id and for keys left on: the setting is left out.
resource "azurerm_linux_function_app" "storage_identity_null" {
  expect_failure = true
  attrs = {
    https_only                                     = true
    ftp_publish_basic_authentication_enabled       = false
    webdeploy_publish_basic_authentication_enabled = false
    storage_uses_managed_identity                  = null
    site_config                                    = [{ minimum_tls_version = "1.2" }]
  }
}
