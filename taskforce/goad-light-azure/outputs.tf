output "resource_group" {
  value = azurerm_resource_group.resource_group.name
}

output "vnet_cidr" {
  value = azurerm_virtual_network.virtual_network.address_space
}

output "vm_private_ips" {
  value = { for k, nic in azurerm_network_interface.goad-vm-nic : k => nic.private_ip_address }
}

output "windows_vm_username" {
  value = var.username
}

output "artex_scope_cidr" {
  description = "Zet deze in ARTEX_SCOPE_CIDRS op de lab-VM na peering."
  value       = var.vnet_cidr
}
