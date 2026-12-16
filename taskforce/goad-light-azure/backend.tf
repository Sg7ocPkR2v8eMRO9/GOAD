terraform {
  backend "azurerm" {
    resource_group_name  = "rg-taskforce-tfstate"
    storage_account_name = "sttaskforcetf7k3q"
    container_name       = "tfstate"

    # NB: hardcoded (backend-config kan geen Terraform-variables lezen).
    # Als je lab_name overschrijft voor een alternatief lab (bv. een 2e stack
    # in dezelfde subscription), pas deze key ook aan -- anders overschrijven
    # beide labs elkaars state. Alternatief: init met
    #   terraform init -backend-config="key=<unieke>.tfstate" -reconfigure
    key = "goad-light.tfstate"
  }
}
