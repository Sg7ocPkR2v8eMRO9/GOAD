resource "azurerm_windows_virtual_machine" "goad-vm" {
  for_each = var.vm_config

  name                = "${var.lab_name}-vm-${each.value.name}"
  computer_name       = each.value.name
  location            = azurerm_resource_group.resource_group.location
  resource_group_name = azurerm_resource_group.resource_group.name
  size                = each.value.size
  admin_username      = var.username
  admin_password      = each.value.password
  network_interface_ids = [
    azurerm_network_interface.goad-vm-nic[each.key].id,
  ]

  # Schedule-tag + conditionele PowerState-tag -- zelfde conventie als
  # artex-lab (lab/terraform/compute.tf). De 19:00-shutdown regelen we in
  # schedule.tf; de 07:00-autostart leest een subscription-brede automation
  # af van de PowerState=AutoStart-tag (die automation staat buiten dit project).
  tags = merge(
    {
      project  = "taskforce-goad"
      source   = "GOAD/taskforce"
      Schedule = each.value.schedule_mode
    },
    each.value.schedule_mode == "business_hours" ? { PowerState = "AutoStart" } : {}
  )

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = each.value.publisher
    offer     = each.value.offer
    sku       = each.value.windows_sku
    version   = each.value.windows_version
  }
}

resource "azurerm_virtual_machine_extension" "goad-vm-ext" {
  for_each = var.vm_config

  name                 = "${var.lab_name}-vm-${each.value.name}-ansible-prep"
  virtual_machine_id   = azurerm_windows_virtual_machine.goad-vm[each.key].id
  publisher            = "Microsoft.Compute"
  type                 = "CustomScriptExtension"
  type_handler_version = "1.9"

  settings = <<SETTINGS
  {
    "fileUris": ["https://raw.githubusercontent.com/ansible/ansible/38e50c9f819a045ea4d40068f83e78adbfaf2e68/examples/scripts/ConfigureRemotingForAnsible.ps1"],
    "commandToExecute": "net user ansible ${each.value.password} /add /expires:never /y && net localgroup administrators ansible /add && powershell -ExecutionPolicy Unrestricted -File ConfigureRemotingForAnsible.ps1"
  }
  SETTINGS
}
