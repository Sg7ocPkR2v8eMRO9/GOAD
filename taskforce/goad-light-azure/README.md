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
- Geen Ansible-run binnen Terraform; dit is alleen infra. Voor de handmatige
  rol-uitvoer is er wel `ansible/inventory-vm` (zie onder).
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

## Quickstart: omgeving optuigen

```bash
cd taskforce/goad-light-azure
az login                                  # Team-Offsec subscription
terraform init                            # eerste keer (backend + provider)
terraform plan -out tfplan                # 14 resources
terraform apply tfplan                    # VMs + NICs + NSG + VNet + custom-script-ext
```

**VNet-peering** vanuit `taskforce-artex` -- zodat de Artex-VM de GOAD-hosts kan bereiken:

```jsonc
// taskforce-artex/lab/terraform/terraform.tfvars.json
"peered_vnets": [
  { "name": "goad-light-virtual-network", "resource_group_name": "rg-taskforce-goad" }
]
```

Dan in de artex-folder `terraform apply`.

**Ansible-rol** draaien vanaf `vm-artex-lab` (zie [Ansible-versie pinnen](#ansible-versie-pinnen-belangrijk) + [`ansible/inventory-vm`](#ansibleinventory-vm-override-van-upstream)) -- duurt ~1u20.

**Baseline-snapshot** aanzetten NA succesvolle Ansible-rol:

```bash
terraform apply \
  -var='baseline_snapshot_enabled=true' \
  -var='baseline_snapshot_date=YYYY-MM-DD'
# +3 snapshots, +3 shutdown-schedules, ~3 tag-updates (metadata-only)
```

**Artex-scope**: GOAD-CIDR `10.61.0.0/16` zet je **per task** in Artex (geen container-env-wijziging -- Artex rendert per task een egress-proxy met eigen `ARTEX_SCOPE_CIDRS`).

## Kosten (indicatief)

- 3x `Standard_B2s` Windows = ~EUR 110/maand 24/7.
- Met `schedule_mode = "business_hours"` (default): 19:00 auto-deallocate, 07:00 autostart -> ~EUR 40/maand.
- Deallocated vanuit `off`/handmatig: alleen storage (~EUR 10/maand).
- Handmatig deallocaten buiten schedule:
  `az vm deallocate --ids $(az vm list -g rg-taskforce-goad --query "[].id" -o tsv)`

## Deallocate-schedule (kosten)

Elke VM in `vm_config` heeft `schedule_mode`; zelfde conventie als
`taskforce-artex/lab/terraform/compute.tf`:

- `business_hours` -- 19:00 auto-deallocate + 07:00 auto-start (de autostart
  leest subscription-brede automation af van de `PowerState=AutoStart`-tag
  die `windows.tf` zet; die automation staat buiten dit project).
- `24_7` -- geen shutdown, geen autostart. Bewust 24/7 aan (~EUR 110/mnd per VM).
- `off` -- alleen 19:00 shutdown als vangnet voor handmatige aanzet.

Tijdens actieve test-sessies kun je een VM tijdelijk met `az vm start -g rg-taskforce-goad -n <naam>`
weer aanzetten; de 19:00-schedule pakt 'm de volgende dag opnieuw.

## Baseline-snapshot -- nieuwe nemen & restore

Declaratief in `snapshots.tf`, in state zichtbaar, `prevent_destroy=true` (dus
geen per-ongeluk `terraform destroy`). Eerste snapshot zit in de quickstart.

**Nieuwe baseline nemen** (overschrijft de bestaande):

```bash
terraform apply \
  -var='baseline_snapshot_enabled=true' \
  -var='baseline_snapshot_date=YYYY-MM-DD' \
  -replace='azurerm_snapshot.baseline["dc01"]' \
  -replace='azurerm_snapshot.baseline["dc02"]' \
  -replace='azurerm_snapshot.baseline["srv02"]'
```

**Restore een VM naar een snapshot** (voorbeeld voor `dc01`):

```bash
RG=rg-taskforce-goad
VM=goad-light-vm-dc01
SNAP=$(az snapshot show -g $RG -n snap-goad-light-dc01-baseline-YYYY-MM-DD --query id -o tsv)

az disk create -g $RG -n dc01-restored --source "$SNAP" --sku Standard_LRS
NEW_DISK=$(az disk show -g $RG -n dc01-restored --query id -o tsv)

az vm stop -g $RG -n $VM
az vm update -g $RG -n $VM --set storageProfile.osDisk.managedDisk.id="$NEW_DISK"
az vm start -g $RG -n $VM
# Oude disk niet automatisch opgeruimd; `az disk delete` handmatig als je zeker bent.
```

## Ansible-versie pinnen (BELANGRIJK)

GOAD's `pyproject.toml` pint `ansible-core==2.18.0` (voor Python >=3.11).
Nieuwere `ansible-core` (2.19/2.20/2.21) is strenger op `when:`-conditionals
en variable-resolution en faalt op upstream-patronen die 2.18 nog accepteert.
`ANSIBLE_ALLOW_BROKEN_CONDITIONALS=1` dekt maar een deel af.

Installeer dus:

```bash
python3 -m venv ~/goad-ansible
~/goad-ansible/bin/pip install 'ansible-core==2.18.0' 'ansible==11.*' pywinrm
```

## `ansible/inventory-vm` (override van upstream)

Twee inventories tegelijk mee-laden om `main.yml` te draaien:

```bash
ansible-playbook \
  -i taskforce/goad-light-azure/ansible/inventory-vm \
  -i ad/GOAD-Light/data/inventory \
  ansible/main.yml
```

`inventory-vm` bevat:

- Directe IPs + per-host `ansible_password` (upstream `providers/azure/inventory`
  is template-only en wordt door `goad.py` gerendered -- wij gebruiken `goad.py` niet).
- WinRM over HTTPS (5986) -- `ConfigureRemotingForAnsible.ps1` opent alleen
  5986 in de firewall, 5985 krijgt geen rule.
- **Missing globals** die upstream `ad/GOAD-Light/data/inventory` niet heeft
  maar `main.yml` wel nodig heeft (`keyboard_layouts`, `add_route`,
  `route_gateway`, `route_network`). Upstream tree raken we niet aan.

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
