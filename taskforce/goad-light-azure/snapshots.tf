# Baseline-snapshot per VM, declaratief in state. Workflow:
#
#   1. terraform apply   (baseline_snapshot_enabled=false -> geen snapshots)
#   2. Ansible-rol draaien (~1u20)
#   3. tfvars: "baseline_snapshot_enabled": true, "baseline_snapshot_date": "YYYY-MM-DD"
#   4. terraform apply   (+N snapshots in state)
#
# prevent_destroy staat aan. Nieuwe baseline nemen = baseline_snapshot_date
# bumpen + terraform apply -replace='azurerm_snapshot.baseline["<key>"]'.
# Zonder die replace is de snapshot immutable.
#
# Restore: az disk create --name <nieuwe-disk> --resource-group rg-taskforce-goad \
#          --source <snapshot-id> --sku Standard_LRS, daarna VM-disk swappen.

data "azurerm_managed_disk" "os" {
  for_each = var.baseline_snapshot_enabled ? var.vm_config : {}

  name                = azurerm_windows_virtual_machine.goad-vm[each.key].os_disk[0].name
  resource_group_name = azurerm_resource_group.resource_group.name
}

resource "azurerm_snapshot" "baseline" {
  for_each = data.azurerm_managed_disk.os

  name                = "snap-${var.lab_name}-${each.key}-baseline-${var.baseline_snapshot_date}"
  location            = azurerm_resource_group.resource_group.location
  resource_group_name = azurerm_resource_group.resource_group.name
  create_option       = "Copy"
  source_resource_id  = each.value.id
  incremental_enabled = true

  tags = {
    project           = "taskforce-goad"
    source            = "GOAD/taskforce"
    snapshot_baseline = "true"
    baseline_date     = var.baseline_snapshot_date
    vm                = each.key
  }

  lifecycle {
    prevent_destroy = true

    precondition {
      condition     = var.baseline_snapshot_date != ""
      error_message = "baseline_snapshot_date is verplicht als baseline_snapshot_enabled=true (bv \"2026-12-16\")."
    }
  }
}
