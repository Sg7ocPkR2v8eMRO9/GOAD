# GOAD-Light op Azure (taskforce-wrapper)

Cookiecutter-stijl wrapper rond [`ad/GOAD-Light/providers/azure/`](../../ad/GOAD-Light/providers/azure/)
en [`template/provider/azure/`](../../template/provider/azure/): alle
environment-knobs in `terraform.tfvars.json`, de `.tf`-bestanden raak je in
dagelijks gebruik niet aan.

## Wat deze stack doet

- **RG**: `rg-taskforce-goad` in `northeurope` (default).
- **VNet**: `10.61.0.0/16` -- non-overlap met alle andere VNets in de subscription.
- **Subnet**: `10.61.1.0/24`.
- **VMs** (3x `Standard_B2s`, Windows Server 2019 Datacenter):
  - `dc01` -- `.10` in subnet (default `10.61.1.10`)
  - `dc02` -- `.11`
  - `srv02` -- `.22`
  - IPs worden berekend via `cidrhost(subnet_cidr, ip_offset)` -- renumbering van het subnet raakt `vm_config` niet.
- **NSG**: inbound-deny `Internet`; alleen WinRM (5985/5986) + RDP (3389) vanaf
  `artex_vnet_cidr` (default `10.60.0.0/16`) en optionele `ip_whitelist`.
- **CustomScriptExtension**: haalt `ConfigureRemotingForAnsible.ps1` op en maakt
  een `ansible`-admin-user met het upstream GOAD-wachtwoord per VM
  (zie `ad/GOAD-Light/providers/azure/inventory`).

## Wat deze stack NIET doet (bewust)

- Geen jumpbox met public IP (upstream deed dat; wij gaan via Artex-VNet).
- Geen VNet-peering actief (resources staan in `network.tf` uitgecommentarieerd
  -- vereist Network Contributor op `rg-taskforce-lab`).
- Geen Ansible-run; dit is alleen infra. GOAD's eigen `goad.py` of handmatige
  Ansible-roll hierna.
- `goad.py`-compatible outputs: nee -- upstream `goad.py` verwacht hyphen-named
  outputs (`ubuntu-jumpbox-ip`), wij gebruiken underscores. Geen probleem zolang
  we niet via `goad.py` provisioneren.

## Configuratie: alles via `terraform.tfvars.json`

Alle knobs hebben defaults in `variables.tf`. Je hoeft **geen** tfvars-file te
maken om te plannen/applyen. Voor overrides:

```bash
cp terraform.tfvars.json.example terraform.tfvars.json
# pas aan -- is gitignored
```

Overridebaar (zie `terraform.tfvars.json.example` voor volledige lijst):
`subscription_id`, `resource_group_name`, `lab_name`, `location`, `vnet_cidr`,
`subnet_cidr`, `artex_vnet_cidr`, `ip_whitelist`, `username`, `vm_config`.

**Niet** overridebaar via tfvars (Terraform-beperking): `backend.tf`-config.
State-locatie en state-key staan hardcoded in `backend.tf`
(`sttaskforcetf7k3q/tfstate/goad-light.tfstate`).

### Tweede lab in dezelfde fork

Als je deze stack een tweede keer wilt opspinnen (ander `lab_name`/`resource_group_name`
via een andere tfvars-file), moet je ook een eigen state-key gebruiken --
anders overschrijven de twee labs elkaars state:

```bash
terraform init -backend-config="key=<unieke-naam>.tfstate" -reconfigure
terraform plan -var-file=../tfvars/lab2.tfvars.json -out tfplan
terraform apply tfplan
```

### `subnet_cidr` moet /24 zijn

`ip_offset` in `vm_config` gaat uit van een /24-subnet (range 4..254). Grotere
of kleinere subnets vereisen ook aanpassen van de ip_offset-validatie in
`variables.tf`. Validatie faalt als je subnet_cidr iets anders dan /24 geeft.

## Eerste gebruik

```bash
cd taskforce/goad-light-azure
az login                         # Team-Offsec subscription
terraform init                   # eerste keer (backend + provider)
terraform plan -out tfplan
terraform apply tfplan
```

## Kosten (indicatief)

- 3x `Standard_B2s` Windows = ~EUR 110/maand 24/7.
- Deallocated: alleen storage (~EUR 10/maand).
- **Deallocate na gebruik**:
  `az vm deallocate --ids $(az vm list -g rg-taskforce-goad --query "[].id" -o tsv)`

## Na succesvolle apply

1. Snapshot de OS-disks (eerste AD-provisioning duurt lang).
2. Peering aanzetten (uncomment in `network.tf`) als Artex de VMs moet bereiken.
3. Artex-env op `vm-artex-lab` bijwerken: `ARTEX_SCOPE_CIDRS` uitbreiden met `10.61.0.0/16`.

## Veiligheid

- **GOAD-admin-wachtwoorden zijn upstream-publiek** (staan in
  `ad/GOAD-Light/providers/azure/windows.tf` op GitHub). Voor productie-grade
  labs kun je ze in `terraform.tfvars.json` overriden; defaults zijn de
  upstream-waarden omdat Ansible-inventory ze verwacht.
- Validatie in `variables.tf` blokkeert `0.0.0.0/0` en `::/0` in
  `ip_whitelist`/`artex_vnet_cidr`, en prefixes < /8.
- Geen public IPs op VMs -- toegang alleen via peering of `ip_whitelist`.
- `terraform.tfvars` + `*.tfvars.json` staan in `.gitignore`
  (behalve `*.example`).
