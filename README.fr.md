<p align="center"><a href="README.md">English</a> · <b>Français</b> · <a href="README.es.md">Español</a></p>

# relais-library

**Le catalogue officiel de scripts et de configurations types pour [Relais](https://github.com/Ops-Lorva/relais).**

Un hub Relais lit ce dépôt comme une *source*. Chaque script et chaque configuration type apparaît, en lecture seule, dans le catalogue de scripts et dans la bibliothèque du hub. Un administrateur peut copier un élément dans sa propre bibliothèque pour l'adapter.

Les scripts sont écrits pour les techniciens réseau sur le terrain : pousser une configuration ou une image système, sauvegarder, diagnostiquer, régler des ports et des VLAN, retrouver un mot de passe perdu. Cisco IOS et IOS-XE d'abord.

> L'exécution des scripts depuis le hub arrive avec le jalon 3 de Relais. D'ici là, les scripts sont catalogués ici et testés contre une bibliothèque d'aide factice.

## Organisation

```
relais-library.yaml                 en-tête du catalogue (format, nom, description)
scripts/<constructeur>/<famille>/<slug>/   un script : relais.yaml + run.sh
configs/<constructeur>/<famille>/<nom>/    une configuration type : fichier.yaml + le fichier
tests/                              un test par script, bibliothèque d'aide factice
tools/verifier.py                   validateur du catalogue (en attendant relais-hub check-library)
```

Le chemin parent d'un élément (`cisco/ios`) devient son dossier dans le hub.

Le dépôt ne contient aucune image système (licences) : chacun fournit les siennes. Aucun fichier ne dépasse 16 Mio.

## Scripts

| Dossier | Script | Ce qu'il fait |
|---|---|---|
| `cisco/ios` | `pousser-config` | Pousse un fichier de configuration depuis le boîtier (TFTP ou HTTP) dans la startup-config (remplacée) ou la running-config (fusionnée) |
| `cisco/ios` | `pousser-ios` | Pousse une image IOS : place libre, copie, `verify /md5`, `boot system` (ancienne image gardée en secours), enregistrement, redémarrage sur demande |
| `cisco/ios` | `remplacer-config` | Remplace toute la running-config (`configure replace` avec retour arrière automatique) |
| `cisco/ios` | `sauvegarde-config` | Sauvegarde la running-config et la startup-config sur le boîtier |
| `cisco/ios` | `diagnostic` | Relevé d'état en lecture seule |
| `cisco/ios` | `config-base` | Nom, domaine, utilisateur local, enable secret, bannière, NTP, SSH v2, VTY |
| `cisco/ios` | `vlan-trunk` | Crée un VLAN et l'ajoute aux trunks 802.1Q |
| `cisco/ios` | `ports-acces` | Ports d'accès : VLAN données et voix, PortFast, BPDU Guard |
| `cisco/ios` | `port-security` | Sécurité de port : réglage, état, remise en service |
| `cisco/ios` | `errdisable` | Ports en err-disabled : cause, remise en service, récupération automatique |
| `cisco/ios` | `trouver-mac` | Trouve le port d'une adresse MAC en suivant CDP de switch en switch |
| `cisco/ios` | `test-cable` | Test de câble TDR, expliqué paire par paire |
| `cisco/ios` | `poe-relancer` | Coupe et rétablit le PoE de ports |
| `cisco/ios` | `descriptions-cdp` | Descriptions d'interfaces depuis les voisins CDP et LLDP |
| `cisco/ios` | `supervision` | SNMPv3, syslog, fuseau horaire, NTP |
| `cisco/ios` | `dhcp-snooping` | DHCP snooping avec ports de confiance |
| `cisco/ios` | `nettoyage-flash` | Supprime les images inactives de la flash |
| `cisco/ios` | `mot-de-passe-perdu` | Récupération de mot de passe par le ROMMON (console) |
| `cisco/ios` | `remise-a-zero` | Remise à zéro (console) |
| `cisco/iosxe` | `pousser-ios-install` | Mise à jour de toute une pile en mode INSTALL, version contrôlée sur chaque membre |
| `cisco/iosxe` | `bundle-vers-install` | Passe un Catalyst 9000 du mode BUNDLE au mode INSTALL |
| `cisco/iosxe` | `pile-etat` | Membres et câbles de pile, priorité, renumérotation |
| `cisco/iosxe` | `nettoyage-install` | `install remove inactive` |
| `cisco/routeur` | `routeur-base-internet` | WAN (DHCP ou fixe), NAT overload, DHCP LAN, administration depuis le LAN seulement |
| `cisco/routeur` | `routeur-diagnostic` | Relevé d'état d'un routeur |

Configurations types : `switch-acces-base`, `switch-coeur-base`, `routeur-isr-base`. À adapter avant envoi : les lignes à changer sont marquées `A ADAPTER`.

Chaque `relais.yaml` porte `compatibilite` et `notes`. Lisez-les : certaines commandes dépendent de la plateforme ou de la version du logiciel.

## Contrat d'exécution (résumé)

Le contrat complet est dans la documentation de Relais (`docs/scripts.md`). En bref :

- les paramètres arrivent en variables d'environnement `RELAIS_PARAM_<ID>` (ID en majuscules). Un paramètre `fichier` donne le nom servi par le boîtier, plus `RELAIS_PARAM_<ID>_MD5` et `RELAIS_PARAM_<ID>_TAILLE` (octets). Le boîtier sert le fichier en TFTP (port 69) et en HTTP (port 8069) ;
- un paramètre identifiant donne `RELAIS_<ID>_USER`, `_PASS` et `_ENABLE`, utilisés par la bibliothèque d'aide ;
- `RELAIS_CONNEXION` vaut `console:<n>` ou `ssh:<adresse>` ;
- la bibliothèque d'aide shell se charge depuis `RELAIS_AIDE` : `relais_connect`, `relais_envoyer`, `relais_envoyer_secret`, `relais_attendre_invite`, `relais_console_login`, `relais_break`, `relais_ip_vers` ;
- l'avancement s'écrit en lignes `@etape N ok|ko message`. Le code 0 signifie la réussite ; sinon, la dernière ligne dit pourquoi ;
- rien de destructif sans paramètre de confirmation explicite, et chaque paramètre de texte libre est contrôlé par liste blanche avant d'atteindre l'équipement.

## Tests

```sh
sh tests/lancer.sh               # validateur et tous les tests
sh tests/lancer.sh pousser-ios   # un seul script
```

Il faut `sh`, `awk` et Python 3 avec PyYAML (pour le validateur). Chaque cas de test écrit dans un dossier temporaire neuf, sous `$TMPDIR`.

## Licence

MIT. Voir [LICENSE](LICENSE).
