# 19:00 auto-deallocate. "off" krijgt dit als vangnet voor handmatige aanzet;
# "24_7" slaat 'm over. Autostart-kant: zie PowerState-tag in windows.tf.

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
