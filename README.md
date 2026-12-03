<p align="center"><b>English</b> · <a href="README.fr.md">Français</a> · <a href="README.es.md">Español</a></p>

# relais-library

**The official catalogue of scripts and configuration templates for [Relais](https://github.com/Ops-Lorva/relais).**

A Relais hub reads this repository as a *source*. Every script and every configuration template shows up, read-only, in the hub's script catalogue and file library. An administrator can copy any item into their own library to adapt it.

The scripts are written for network technicians in the field: push a configuration or a system image, back up, diagnose, set up ports and VLANs, recover a lost password. Cisco IOS and IOS-XE come first.

> Running scripts from the hub arrives with Relais milestone 3. Until then, the scripts are catalogued here and tested against a fake helper library.

## Layout

```
relais-library.yaml                 catalogue header (format, name, description)
scripts/<vendor>/<family>/<slug>/   one script: relais.yaml + run.sh
configs/<vendor>/<family>/<name>/   one template: fichier.yaml + the file
tests/                              one test per script, fake helper library
tools/verifier.py                   catalogue checker (until relais-hub check-library)
```

The parent path of an item (`cisco/ios`) becomes its folder in the hub. Manifests and script messages are in French, the language of the Relais script format.

The repository ships no system image (for licensing reasons): bring your own. No file exceeds 16 MiB.

## Scripts

| Folder | Script | What it does |
|---|---|---|
| `cisco/ios` | `pousser-config` | Push a configuration file from the box (TFTP or HTTP) to startup-config (replaced) or running-config (merged) |
| `cisco/ios` | `pousser-ios` | Push an IOS image: free space, copy, `verify /md5`, `boot system` (old image kept as fallback), save, reload on request |
| `cisco/ios` | `remplacer-config` | Replace the whole running-config (`configure replace` with an automatic rollback timer) |
| `cisco/ios` | `sauvegarde-config` | Back up running-config and startup-config to the box |
| `cisco/ios` | `diagnostic` | Read-only health report |
| `cisco/ios` | `config-base` | Hostname, domain, local user, enable secret, banner, NTP, SSH v2, VTY |
| `cisco/ios` | `vlan-trunk` | Create a VLAN and add it to 802.1Q trunks |
| `cisco/ios` | `ports-acces` | Access ports: data and voice VLAN, PortFast, BPDU Guard |
| `cisco/ios` | `port-security` | Port security: set up, status, recovery |
| `cisco/ios` | `errdisable` | Err-disabled ports: cause, recovery, automatic recovery |
| `cisco/ios` | `trouver-mac` | Find the port behind a MAC address, following CDP from switch to switch |
| `cisco/ios` | `test-cable` | TDR cable test, explained pair by pair |
| `cisco/ios` | `poe-relancer` | Power-cycle PoE ports |
| `cisco/ios` | `descriptions-cdp` | Interface descriptions from CDP and LLDP neighbours |
| `cisco/ios` | `supervision` | SNMPv3, syslog, time zone, NTP |
| `cisco/ios` | `dhcp-snooping` | DHCP snooping with trusted ports |
| `cisco/ios` | `nettoyage-flash` | Delete inactive images from flash |
| `cisco/ios` | `mot-de-passe-perdu` | Password recovery through ROMMON (console) |
| `cisco/ios` | `remise-a-zero` | Factory reset (console) |
| `cisco/iosxe` | `pousser-ios-install` | Upgrade a whole stack in INSTALL mode, version checked on each member |
| `cisco/iosxe` | `bundle-vers-install` | Convert a Catalyst 9000 from BUNDLE to INSTALL mode |
| `cisco/iosxe` | `pile-etat` | Stack members and cables, priority, renumbering |
| `cisco/iosxe` | `nettoyage-install` | `install remove inactive` |
| `cisco/routeur` | `routeur-base-internet` | WAN (DHCP or static), NAT overload, LAN DHCP, management from the LAN only |
| `cisco/routeur` | `routeur-diagnostic` | Router health report |

Configuration templates: `switch-acces-base`, `switch-coeur-base`, `routeur-isr-base`. Adapt them before sending: the lines to change are marked `A ADAPTER`.

Every `relais.yaml` carries `compatibilite` and `notes`. Read them: some commands depend on the platform or the software version.

## Execution contract (summary)

The full contract is in the Relais documentation (`docs/scripts.md`). In short:

- parameters arrive as environment variables `RELAIS_PARAM_<ID>` (ID in upper case). A `fichier` parameter gives the name served by the box, plus `RELAIS_PARAM_<ID>_MD5` and `RELAIS_PARAM_<ID>_TAILLE` (bytes). The box serves the file over TFTP (port 69) and HTTP (port 8069);
- a credential parameter gives `RELAIS_<ID>_USER`, `_PASS` and `_ENABLE`, used by the helper library;
- `RELAIS_CONNEXION` is `console:<n>` or `ssh:<address>`;
- the shell helper library is loaded from `RELAIS_AIDE`: `relais_connect`, `relais_envoyer`, `relais_envoyer_secret`, `relais_attendre_invite`, `relais_console_login`, `relais_break`, `relais_ip_vers`;
- progress lines are `@etape N ok|ko message`. Exit code 0 means success; otherwise the last line says why;
- nothing destructive happens without an explicit confirmation parameter, and every free-text parameter is checked against an allow-list before it reaches the device.

## Tests

```sh
sh tests/lancer.sh               # checker + every test
sh tests/lancer.sh pousser-ios   # one script
```

You need `sh`, `awk` and Python 3 with PyYAML (for the checker). Each test case writes to a fresh temporary folder under `$TMPDIR`.

## Licence

MIT. See [LICENSE](LICENSE).
