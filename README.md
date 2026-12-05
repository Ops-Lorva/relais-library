<p align="center"><b>English</b> · <a href="README.fr.md">Français</a> · <a href="README.es.md">Español</a></p>

# relais-library

**The official catalogue of scripts and configuration templates for [Relais](https://github.com/Ops-Lorva/relais).**

A Relais hub reads this repository as a *source*. Every script and every configuration template shows up, read-only, in the hub's script catalogue and file library. An administrator can copy any item into their own library to adapt it.

The scripts are written for network technicians in the field: push a configuration or a system image, back up, diagnose, set up ports and VLANs, recover a lost password, inventory a network. Cisco IOS and IOS-XE come first.

> Written for Relais 1.0 and later. A hub runs the checks of `relais-hub check-library` when it reads the source.

## Layout

The catalogue is organised by vendor, or by domain for what does not depend on a vendor:

```
relais-library.yaml                        catalogue header (format, name, description)
<vendor>/scripts/<family>/<slug>/          one script: relais.yaml + run.sh
<vendor>/configs/<family>/<name>/          one template: fichier.yaml + the file
network/scripts/<slug>/                    vendor-independent scripts (run on the box)
tests/                                     one test per script, fake helper library
tools/verifier.py                          house rules checker (complements relais-hub check-library)
docs/scripts.md                            how to write a script for this catalogue
```

The hub finds an item wherever it sits: a folder holding `relais.yaml` is a script, a folder holding `fichier.yaml` is a configuration template. The parent path of an item (`cisco/scripts/ios`) becomes its folder in the hub. Slugs (the item folder names) are unique across the catalogue.

Scripts, manifests and messages are in English. The manifest keys (`nom`, `parametres`, `libelle`…), the parameter identifiers and the choice values are part of the Relais format and stay as they are.

The repository ships no system image (for licensing reasons): bring your own. No file exceeds 16 MiB.

## Scripts

| Folder | Script | What it does |
|---|---|---|
| `cisco/scripts/ios` | `push-config` | Push a configuration file from the box (TFTP or HTTP) to startup-config (replaced) or running-config (merged) |
| `cisco/scripts/ios` | `push-ios` | Push an IOS image: free space, copy, `verify /md5`, `boot system` (old image kept as fallback), save, reload on request |
| `cisco/scripts/ios` | `ios-upgrade` | Assisted IOS upgrade started by the client from a prepared operation: every guard checked again, config saved to the hub first, version checked on return, alert if the device does not come back |
| `cisco/scripts/ios` | `replace-config` | Replace the whole running-config (`configure replace` with an automatic rollback timer) |
| `cisco/scripts/ios` | `backup-config` | Has the device copy its running-config and startup-config to the box over TFTP; the hub files them in the site's configurations |
| `cisco/scripts/ios` | `get-config` | Read running-config, startup-config and `show version` through the session, sent to the hub as files; the configurations go to the site's configurations (role `sauvegarde-config`, « Save the configuration » panel) |
| `cisco/scripts/ios` | `diagnostic` | Read-only health report |
| `cisco/scripts/ios` | `inventory` | Readable inventory: software, serial numbers and modules, CDP/LLDP neighbours, interfaces, as a Markdown report sent to the hub; gives the interfaces and VLANs to the forms (role `inventaire`, « Read » button) |
| `cisco/scripts/ios` | `base-config` | Hostname, domain, local user, enable secret, banner, NTP, SSH v2, VTY |
| `cisco/scripts/ios` | `vlan-trunk` | Create a VLAN and add it to 802.1Q trunks |
| `cisco/scripts/ios` | `access-ports` | Access ports: data and voice VLAN, PortFast, BPDU Guard |
| `cisco/scripts/ios` | `port-security` | Port security: set up, status, recovery |
| `cisco/scripts/ios` | `errdisable` | Err-disabled ports: cause, recovery, automatic recovery |
| `cisco/scripts/ios` | `find-mac` | Find the port behind a MAC address; on request, follows CDP from switch to switch (private addresses only) |
| `cisco/scripts/ios` | `cable-test` | TDR cable test, explained pair by pair |
| `cisco/scripts/ios` | `poe-restart` | Power-cycle PoE ports |
| `cisco/scripts/ios` | `cdp-descriptions` | Interface descriptions from CDP and LLDP neighbours |
| `cisco/scripts/ios` | `monitoring` | SNMPv3, syslog, time zone, NTP |
| `cisco/scripts/ios` | `dhcp-snooping` | DHCP snooping with trusted ports |
| `cisco/scripts/ios` | `flash-cleanup` | List the inactive images in flash, delete the named ones after confirmation |
| `cisco/scripts/ios` | `password-recovery` | Password recovery through ROMMON (console) |
| `cisco/scripts/ios` | `factory-reset` | Factory reset (console) |
| `cisco/scripts/iosxe` | `push-ios-install` | Upgrade a whole stack in INSTALL mode, version checked on each member |
| `cisco/scripts/iosxe` | `ios-upgrade-install` | Assisted upgrade of a single switch in INSTALL mode, started by the client from a prepared operation |
| `cisco/scripts/iosxe` | `bundle-to-install` | Convert a Catalyst 9000 from BUNDLE to INSTALL mode |
| `cisco/scripts/iosxe` | `stack-status` | Stack members and cables, priority, renumbering |
| `cisco/scripts/iosxe` | `install-cleanup` | `install remove inactive` |
| `cisco/scripts/router` | `router-internet-base` | WAN (DHCP or static), NAT overload, LAN DHCP, management from the LAN only |
| `cisco/scripts/router` | `router-diagnostic` | Router health report |
| `network/scripts` | `discovery` | Non-intrusive inventory of the devices reachable from the box (ARP, ping, short port list, LLDP/CDP, DHCP, mDNS, NetBIOS), as a Markdown report; runs on the box itself |

Configuration templates (`cisco/configs/`): `access-switch-base`, `core-switch-base`, `isr-router-base`. Adapt them before sending: the lines to change are marked `ADAPT`.

Every `relais.yaml` carries `compatibilite` and `notes`. Read them: some commands depend on the platform or the software version.

## Execution contract (summary)

The full contract is in [docs/scripts.md](docs/scripts.md). In short:

- parameters arrive as environment variables `RELAIS_PARAM_<ID>` (ID in upper case). A `fichier` parameter gives the name served by the box, plus `RELAIS_PARAM_<ID>_MD5` and `RELAIS_PARAM_<ID>_TAILLE` (bytes). The box serves the file over TFTP (port 69) and HTTP (port 8069);
- a credential parameter gives `RELAIS_<ID>_USER`, `_PASS` and `_ENABLE`, used by the helper library; credentials belong to the site, and never appear on a command line or in the output;
- `RELAIS_CONNEXION` is `console:<n>`, `ssh:<address>` or `telnet:<address>`; the values of a multiple choice are separated by one space;
- the shell helper library is loaded from `RELAIS_AIDE`: `relais_connect`, `relais_envoyer`, `relais_envoyer_secret`, `relais_attendre_invite`, `relais_console_login`, `relais_break`, `relais_ip_vers`, `relais_deposer`, `relais_fin`;
- the box accepts a TFTP upload only during a run, from the device address announced with `relais_ip_vers`;
- progress lines are `@etape N ok|ko message`. Exit code 0 means success; otherwise the last line says why;
- nothing destructive happens without an explicit confirmation parameter, no device is left in ROMMON, and every free-text parameter is checked against an allow-list before it reaches the device.

## Tests

```sh
sh tests/lancer.sh               # checker + every test
sh tests/lancer.sh push-ios      # one script, by slug
RELAIS_AIDE=reelle sh tests/lancer.sh   # same tests through the real relais.sh (RELAIS_DEPOT=<Relais repository>)
```

You need `sh`, `awk` and Python 3 with PyYAML (for the checker). Each test case writes to a fresh temporary folder under `$TMPDIR`.

## Licence

MIT. See [LICENSE](LICENSE).
