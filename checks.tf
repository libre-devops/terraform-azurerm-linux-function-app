# Without the module-created identity (create_user_assigned_identity = false) the module grants
# nothing on storage and wires no host storage identity settings: when the app's own identity
# (system-assigned unless identity says otherwise) is what authenticates the host (keyless storage
# the module knows about), its owner must hold the documented role set on the account, and a
# user-assigned identity also needs AzureWebJobsStorage__credential = managedidentity and
# AzureWebJobsStorage__clientId in app_settings, or the host fails at start.
check "byo_identity_needs_caller_grants" {
  assert {
    condition = alltrue([
      for k, a in var.function_apps :
      a.create_user_assigned_identity || a.storage_shared_access_key_enabled || !(a.create_storage_account || a.storage_account_id != null)
    ])
    error_message = "One or more apps authenticate keyless module-managed storage with their own identity (create_user_assigned_identity = false): the module grants nothing for it, so give that identity Storage Blob Data Owner, Storage Blob Data Contributor, Storage Queue Data Contributor and Storage Table Data Contributor on the storage account, and for a user-assigned identity set AzureWebJobsStorage__credential = managedidentity and AzureWebJobsStorage__clientId in app_settings, or the host fails at start."
  }
}
