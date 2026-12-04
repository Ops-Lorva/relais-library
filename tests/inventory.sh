# Tests de cisco/scripts/ios/inventory.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/inventory

# systeme : show version et show inventory d'une pile de deux.
systeme() {
	scenario <<'IOS'
>>> show version
Cisco IOS XE Software, Version 17.09.04a
Cisco IOS Software [Cupertino], Catalyst L3 Switch Software (CAT9K_IOSXE), Version 17.9.4a, RELEASE SOFTWARE (fc3)
sw-coeur uptime is 1 year, 3 weeks, 2 days, 4 hours, 11 minutes
System returned to ROM by Reload Command
System image file is "flash:packages.conf"
cisco C9300-48P (X86) processor with 1338934K/6147K bytes of memory.
Processor board ID FOC0000X0AA
Model Number                       : C9300-48P
System Serial Number               : FOC0000X0AA
>>> show inventory
NAME: "c93xx Stack", DESCR: "c93xx Stack"
PID: C9300-48P         , VID: V02  , SN: FOC0000X0AA

NAME: "Switch 1", DESCR: "C9300-48P"
PID: C9300-48P         , VID: V02  , SN: FOC0000X0AA

NAME: "Switch 2", DESCR: "C9300-48P"
PID: C9300-48P         , VID: V02  , SN: FOC0000X0BB

NAME: "GigabitEthernet1/1/1", DESCR: "1000BaseSX SFP"
PID: GLC-SX-MMD          , VID: V01  , SN: AGM0000000Z
IOS
}

# voisins : un téléphone et un commutateur en CDP, un point d'accès en LLDP.
voisins() {
	scenario <<'IOS'
>>> show cdp neighbors detail
-------------------------
Device ID: sw-etage1.example.net
Entry address(es):
  IP address: 198.51.100.11
Platform: cisco WS-C2960X-24PS-L,  Capabilities: Switch IGMP
Interface: GigabitEthernet1/1/1,  Port ID (outgoing port): GigabitEthernet1/0/52
Holdtime : 150 sec

-------------------------
Device ID: SEP00005E005302
Entry address(es):
  IP address: 198.51.100.40
Platform: Cisco IP Phone 8845,  Capabilities: Host Phone Two-port Mac Relay
Interface: GigabitEthernet1/0/7,  Port ID (outgoing port): Port 1
Holdtime : 170 sec
>>> show lldp neighbors detail
------------------------------------------------
Local Intf: Gi1/0/12
Chassis id: 0000.5e00.5303
Port id: eth0
Port Description: eth0
System Name: ap-hall

System Description:
Access point

Time remaining: 101 seconds
System Capabilities: B,W
Enabled Capabilities: W
Management Addresses:
    IP: 198.51.100.50
Auto Negotiation - supported, enabled

Total entries displayed: 1
IOS
}

# ports : quatre ports d'accès et un uplink.
ports() {
	scenario <<'IOS'
>>> show interfaces status
Port         Name               Status       Vlan       Duplex  Speed Type
Gi1/0/1      poste-01           connected    10         a-full a-1000 10/100/1000BaseTX
Gi1/0/2                         notconnect   10           auto   auto 10/100/1000BaseTX
Gi1/0/3                         err-disabled 10           auto   auto 10/100/1000BaseTX
Gi1/0/4                         disabled     1            auto   auto 10/100/1000BaseTX
Gi1/1/1      uplink-etage1      connected    trunk        full   1000 1000BaseSX SFP
IOS
}

# rapport : chemin du rapport déposé.
rapport() { ls "$FAUX_DIR/depots/"*-inventory.md 2>/dev/null | head -n1; }
rapport_contient() { grep -qF -- "$1" "$(rapport)" 2>/dev/null || faute "rapport sans : $1"; }

cas "inventaire complet : rapport Markdown déposé et résumé"
systeme
voisins
ports
lancer $S RELAIS_PARAM_RAPPORT=true
reussi
etapes_ok 6
grep -Eq '^DEPOSER sw-coeur-[0-9]{8}-[0-9]{4}-inventory\.md$' "$FAUX_DIR/evenements" || faute "rapport non déposé"
rapport_contient "# Inventory — sw-coeur"
rapport_contient "| Software | 17.9.4a |"
rapport_contient "| Model | C9300-48P |"
rapport_contient "| Serial number | FOC0000X0AA |"
rapport_contient "| Uptime | 1 year, 3 weeks, 2 days, 4 hours, 11 minutes |"
rapport_contient "| Switch 2 | C9300-48P | C9300-48P | V02 | FOC0000X0BB |"
rapport_contient "| GigabitEthernet1/1/1 | 1000BaseSX SFP | GLC-SX-MMD | V01 | AGM0000000Z |"
rapport_contient "| CDP | GigabitEthernet1/1/1 | sw-etage1.example.net | GigabitEthernet1/0/52 | cisco WS-C2960X-24PS-L | 198.51.100.11 |"
rapport_contient "| CDP | GigabitEthernet1/0/7 | SEP00005E005302 | Port 1 | Cisco IP Phone 8845 | 198.51.100.40 |"
rapport_contient "| LLDP | Gi1/0/12 | ap-hall | eth0 | Access point | 198.51.100.50 |"
rapport_contient "| Gi1/0/1 | poste-01 | connected | 10 | a-full | a-1000 | 10/100/1000BaseTX |"
rapport_contient "2 connected, 1 not connected, 1 err-disabled, 1 disabled"
# Ni écho de commande ni invite dans le rapport.
! grep -q -e '^show ' -e 'Switch#' "$(rapport)" || faute "écho ou invite dans le rapport"
sortie_contient "17.9.4a"
sortie_contient "3 neighbour(s)"
sortie_contient "2 connected, 1 not connected, 1 err-disabled, 1 disabled"
# Le rapport est aussi montré au technicien.
sortie_contient "| Switch 2 |"

cas "routeur : sans LLDP ni show interfaces status"
systeme
scenario <<'IOS'
>>> show cdp neighbors detail
>>> show lldp neighbors detail
% LLDP is not enabled
>>> show interfaces status
                        ^
% Invalid input detected at '^' marker.
>>> show ip interface brief
Interface              IP-Address      OK? Method Status                Protocol
GigabitEthernet0/0/0   198.51.100.1    YES NVRAM  up                    up
GigabitEthernet0/0/1   unassigned      YES NVRAM  administratively down down
IOS
lancer $S RELAIS_PARAM_RAPPORT=true
reussi
etapes_ok 6
envoye "show ip interface brief"
rapport_contient "LLDP is not enabled"
rapport_contient "No CDP neighbour."
rapport_contient "| GigabitEthernet0/0/0 | 198.51.100.1 | up | up |"
rapport_contient "1 up, 0 down, 1 administratively down"

# vlans_poe : show vlan brief et show power inline.
vlans_poe() {
	scenario <<'IOS'
>>> show vlan brief
VLAN Name                             Status    Ports
---- -------------------------------- --------- -------------------------------
1    default                          active    Gi1/0/4
10   Bureaux                          active    Gi1/0/1, Gi1/0/2, Gi1/0/3
20   Voix "IP"                        active
1002 fddi-default                     act/unsup
1003 token-ring-default               act/unsup
>>> show power inline
Module   Available     Used     Remaining
          (Watts)     (Watts)    (Watts)
------   ---------   --------   ---------
1           370.0       15.4       354.6
Interface Admin  Oper       Power   Device              Class Max
                            (Watts)
--------- ------ ---------- ------- ------------------- ----- ----
Gi1/0/1   auto   on         15.4    IP Phone 8845       4     30.0
Gi1/0/2   auto   off        0.0     n/a                 n/a   30.0
Gi1/0/3   off    off        0.0     n/a                 n/a   30.0
IOS
}

cas "lignes structurées pour le hub : équipement, interfaces, VLAN, voisins"
systeme
voisins
ports
vlans_poe
lancer $S RELAIS_PARAM_RAPPORT=true
reussi
lignes_valides
ligne equipement serie=FOC0000X0AA nom=sw-coeur modele=C9300-48P version=17.09.04a plateforme=cat9k_iosxe mode=install adresse=198.51.100.2
ligne interface nom=Gi1/0/1 etat=connected mode=acces vlan=10 poe=auto description=poste-01
ligne interface nom=Gi1/0/2 etat=notconnect mode=acces vlan=10 poe=auto
ligne interface nom=Gi1/0/3 etat=err-disabled poe=off
ligne interface nom=Gi1/1/1 etat=connected mode=trunk description=uplink-etage1
[ "$(lignes_de interface | wc -l)" -eq 5 ] || faute "5 interfaces attendues"
ligne vlan id=10 nom=Bureaux
ligne vlan id=20 'nom=Voix "IP"'
ligne vlan id=1 nom=default
[ "$(lignes_de vlan | wc -l)" -eq 3 ] || faute "3 VLAN attendus (sans 1002 à 1005)"
ligne voisin nom=sw-etage1.example.net 'modele=cisco WS-C2960X-24PS-L' adresse=198.51.100.11 port_local=GigabitEthernet1/1/1 port_distant=GigabitEthernet1/0/52 protocole=cdp
ligne voisin nom=ap-hall adresse=198.51.100.50 port_local=Gi1/0/12 port_distant=eth0 protocole=lldp
[ "$(lignes_de voisin | wc -l)" -eq 3 ] || faute "3 voisins attendus"
# Les lignes ne vont pas dans le rapport.
! grep -q '^@' "$(rapport)" || faute "ligne structurée dans le rapport"

cas "relecture du hub : sans identifiant ni paramètre, lignes seules, aucun rapport déposé"
systeme
voisins
ports
lancer $S RELAIS_CONNEXION=console:console1 RELAIS_ACCES_USER= RELAIS_ACCES_PASS= RELAIS_ACCES_ENABLE=
reussi
etapes_ok 6
lignes_valides
ligne equipement serie=FOC0000X0AA
pas_de_ligne alerte
! grep -q '^DEPOSER' "$FAUX_DIR/evenements" || faute "rapport déposé par une relecture"
! grep -q '^LOGIN' "$FAUX_DIR/evenements" || faute "authentification sans identifiant"

cas "relecture du hub : login demandé, échec net"
scenario <<'IOS'
>>>
@invite Password:
IOS
lancer $S RELAIS_CONNEXION=console:console1 RELAIS_ACCES_USER= RELAIS_ACCES_PASS= RELAIS_ACCES_ENABLE=
echoue
etape_ko 1
derniere_ligne "asks for a login"
pas_envoye "show version"

cas "connexion impossible"
lancer $S FAUX_CONNECT_KO=1
echoue
etape_ko 1
! grep -q '^DEPOSER' "$FAUX_DIR/evenements" || faute "déposé malgré l'échec"

termine
