resource "azurerm_virtual_network" "virtual_network" {
  name                = "${var.lab_name}-virtual-network"
  address_space       = [var.vnet_cidr]
  location            = azurerm_resource_group.resource_group.location
  resource_group_name = azurerm_resource_group.resource_group.name
}

resource "azurerm_subnet" "subnet" {
  name                 = "${var.lab_name}-vm-subnet"
  resource_group_name  = azurerm_resource_group.resource_group.name
  virtual_network_name = azurerm_virtual_network.virtual_network.name
  address_prefixes     = [var.subnet_cidr]
}

# Wagenwijd-open upstream-NSG vervangen door strakke lockdown. GOAD-wachtwoorden
# staan upstream publiek, dus internet-inbound = direct DA-breach.
resource "azurerm_network_security_group" "nsg" {
  name                = "${var.lab_name}-subnet-nsg"
  location            = azurerm_resource_group.resource_group.location
  resource_group_name = azurerm_resource_group.resource_group.name

  security_rule {
    name                       = "AllowMgmt-FromArtex"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_ranges    = ["3389", "5985", "5986"]
    source_address_prefix      = var.artex_vnet_cidr
    destination_address_prefix = "*"
  }

  dynamic "security_rule" {
    for_each = length(var.ip_whitelist) > 0 ? [1] : []
    content {
      name                       = "AllowMgmt-FromWhitelist"
      priority                   = 110
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      destination_port_ranges    = ["3389", "5985", "5986"]
      source_address_prefixes    = var.ip_whitelist
      destination_address_prefix = "*"
    }
  }

  security_rule {
    name                       = "DenyInboundInternet"
    priority                   = 4000
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "Internet"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "nsg_association" {
  subnet_id                 = azurerm_subnet.subnet.id
  network_security_group_id = azurerm_network_security_group.nsg.id
}

resource "azurerm_network_interface" "goad-vm-nic" {
  for_each = var.vm_config

  name                = "${var.lab_name}-vm-${each.value.name}-nic"
  location            = azurerm_resource_group.resource_group.location
  resource_group_name = azurerm_resource_group.resource_group.name

  ip_configuration {
    name                          = "${var.lab_name}-vm-${each.value.name}-nic-ipconfig"
    subnet_id                     = azurerm_subnet.subnet.id
    private_ip_address_allocation = "Static"
    private_ip_address            = cidrhost(var.subnet_cidr, each.value.ip_offset)
  }
}

# Peering voorbereid, maar uitgezet: het inbound-object leeft in rg-taskforce-lab
# en vereist Network Contributor op die RG. Zet aan na rechtencheck. Beide halves
# moeten in dezelfde apply uncomment staan -- een losse from_artex zonder
# matchende to_artex blijft in "Disconnected".
#
# resource "azurerm_virtual_network_peering" "to_artex" {
#   name                         = "peer-goad-to-artex"
#   resource_group_name          = azurerm_resource_group.resource_group.name
#   virtual_network_name         = azurerm_virtual_network.virtual_network.name
#   remote_virtual_network_id    = "/subscriptions/${var.subscription_id}/resourceGroups/rg-taskforce-lab/providers/Microsoft.Network/virtualNetworks/vnet-rg-taskforce-lab"
#   allow_virtual_network_access = true
#   allow_forwarded_traffic      = false
#   allow_gateway_transit        = false
#   use_remote_gateways          = false
# }
#
# resource "azurerm_virtual_network_peering" "from_artex" {
#   name                         = "peer-artex-to-goad"
#   resource_group_name          = "rg-taskforce-lab"
#   virtual_network_name         = "vnet-rg-taskforce-lab"
#   remote_virtual_network_id    = azurerm_virtual_network.virtual_network.id
#   allow_virtual_network_access = true
#   allow_forwarded_traffic      = false
# }
