# 19:00 auto-deallocate per VM met schedule_mode "business_hours" of "off".
# "off" krijgt deze als vangnet voor als iemand de VM handmatig aanzet; "24_7"
# krijgt geen schedule (bewust continu aan). De 07:00-autostart leest een
# subscription-brede automation af van de PowerState=AutoStart-tag op de VM
# (gezet in windows.tf) -- die automation staat BUITEN dit project.
#
# Dezelfde conventie als taskforce-artex/lab/terraform/compute.tf:263.

resource "azurerm_dev_test_global_vm_shutdown_schedule" "goad-vm" {
  for_each = { for k, v in var.vm_config : k => v if contains(["business_hours", "off"], v.schedule_mode) }

  virtual_machine_id    = azurerm_windows_virtual_machine.goad-vm[each.key].id
  location              = azurerm_resource_group.resource_group.location
  enabled               = true
  daily_recurrence_time = "1900"
  timezone              = "W. Europe Standard Time"

  notification_settings {
    enabled = false
  }
}
