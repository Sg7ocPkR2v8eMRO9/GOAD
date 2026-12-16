# Baseline-snapshot per VM, declaratief in state. Workflow in README.
#
# Geen prevent_destroy: de snapshot-naam bevat baseline_snapshot_date en Azure
# behandelt name als ForceNew. Door de date in tfvars te bumpen triggert
# terraform automatisch destroy+recreate (dus: nieuwe baseline). Met
# prevent_destroy zou die flow silently falen.
#
# Disk-id wordt direct geconstrueerd i.p.v. via een data-source. Reden: azurerm
# markeert vm_agent_platform_updates_enabled als drift bij elke refresh, wat
# een VM-update in het plan zet; een data-source op die disk zou dan re-read
# worden, source_resource_id wordt (known after apply), en dat is ForceNew op
# de snapshot -- die zou dan bij elke apply willen replacen. Deze directe
# string-expressie heeft geen lazy-read en blijft stabiel.

resource "azurerm_snapshot" "baseline" {
  for_each = var.baseline_snapshot_enabled ? var.vm_config : {}

  name                = "snap-${var.lab_name}-${each.key}-baseline-${var.baseline_snapshot_date}"
  location            = azurerm_resource_group.resource_group.location
  resource_group_name = azurerm_resource_group.resource_group.name
  create_option       = "Copy"
  source_resource_id  = "/subscriptions/${var.subscription_id}/resourceGroups/${azurerm_resource_group.resource_group.name}/providers/Microsoft.Compute/disks/${azurerm_windows_virtual_machine.goad-vm[each.key].os_disk[0].name}"
  incremental_enabled = true

  tags = merge(
    local.common_tags,
    {
      snapshot_baseline = "true"
      baseline_date     = var.baseline_snapshot_date
      vm                = each.key
    }
  )
}
