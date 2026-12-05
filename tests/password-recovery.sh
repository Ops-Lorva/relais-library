# Tests de cisco/scripts/ios/password-recovery.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/password-recovery
P="RELAIS_CONNEXION=console:1 RELAIS_PARAM_NOUVEAU_SECRET=Nouveau-1 RELAIS_PARAM_CONFIRMER=true RECUP_ESSAIS=3 RECUP_PAUSE=0"

# demarrage : démarrage sans config jusqu'à l'invite, puis retour de la config.
demarrage() {
	scenario <<'IOS'
>>> no
Press RETURN to get started!
@invite
>>> 
@invite Router>
>>> enable
@invite Router#
>>> copy startup-config running-config
Destination filename [running-config]? 
@@
3150 bytes copied in 0.312 secs (10096 bytes/sec)
@invite rt-test#
>>> show startup-config
Using 3150 out of 262136 bytes
!
hostname rt-test
!
interface GigabitEthernet0/0/0
 ip address 198.51.100.1 255.255.255.0
!
interface GigabitEthernet0/0/1
 no ip address
 shutdown
!
interface Vlan1
 no ip address
!
end
>>> write memory
Building configuration...
[OK]
IOS
}

cas "routeur : Break, confreg 0x2142, retour à 0x2102"
scenario <<'IOS'
>>> <BREAK>
monitor: command "boot" aborted due to user interrupt
@invite rommon 1 >
>>> confreg 0x2142
@invite rommon 2 >
>>> reset
System Bootstrap, Version 16.9(4r), RELEASE SOFTWARE

         --- System Configuration Dialog ---

Would you like to enter the initial configuration dialog? [yes/no]: 
@invite
>>> show version \| include register
Configuration register is 0x2142 (will be 0x2102 at next reload)
IOS
demarrage
lancer $S $P RELAIS_PARAM_PLATEFORME=routeur RELAIS_PARAM_UTILISATEUR=admin RELAIS_PARAM_MOT_DE_PASSE_UTILISATEUR=Nouveau-2
reussi
etapes_ok 6
envoye "<BREAK>"
envoye "confreg 0x2142"
envoye "reset"
envoye "no"
envoye "copy startup-config running-config"
envoye "enable secret Nouveau-1"
envoye "username admin privilege 15 secret Nouveau-2"
envoye "config-register 0x2102"
envoye "interface GigabitEthernet0/0/0"
envoye "no shutdown"
pas_envoye "interface GigabitEthernet0/0/1"
envoye "write memory"
avant "copy startup-config running-config" "enable secret Nouveau-1"
avant "config-register 0x2102" "write memory"
sortie_sans "Nouveau-1"
sortie_sans "Nouveau-2"

cas "Catalyst 9000 : SWITCH_IGNORE_STARTUP_CFG"
scenario <<'IOS'
>>> 
@invite switch:
>>> SWITCH_IGNORE_STARTUP_CFG=1
@invite switch:
>>> boot
Would you like to enter the initial configuration dialog? [yes/no]: 
@invite
IOS
demarrage
lancer $S $P RELAIS_PARAM_PLATEFORME=catalyst-9000
reussi
envoye "SWITCH_IGNORE_STARTUP_CFG=1"
envoye "boot"
envoye "no system ignore startupconfig switch all"
pas_envoye "config-register 0x2102"
pas_envoye "<BREAK>"

cas "Catalyst classique : flash_init et config.text renommée"
scenario <<'IOS'
>>> 
@invite switch:
>>> flash_init
Initializing Flash...
@invite switch:
>>> rename flash:config\.text flash:config\.text\.old
@invite switch:
>>> boot
Would you like to enter the initial configuration dialog? [yes/no]: 
@invite
>>> rename flash:config\.text\.old flash:config\.text
Destination filename [config.text]? 
@@
>>> copy flash:config\.text system:running-config
Destination filename [running-config]? 
@@
3150 bytes copied in 0.312 secs (10096 bytes/sec)
IOS
demarrage
lancer $S $P RELAIS_PARAM_PLATEFORME=catalyst-classique
reussi
envoye "flash_init"
envoye "rename flash:config.text flash:config.text.old"
envoye "rename flash:config.text.old flash:config.text"
envoye "copy flash:config.text system:running-config"
avant "rename flash:config.text.old flash:config.text" "copy flash:config.text system:running-config"
pas_envoye "copy startup-config running-config"

cas "commande ROMMON sans réponse : l'équipement redémarre, jamais laissé en ROMMON"
scenario <<'IOS'
>>> <BREAK>
@invite rommon 1 >
>>> confreg 0x2142
@invite
IOS
lancer $S $P RELAIS_PARAM_PLATEFORME=routeur
echoue
etape_ko 3
avant "confreg 0x2142" "reset"

cas "Catalyst classique : renommage refusé, boot relancé"
scenario <<'IOS'
>>> 
@invite switch:
>>> flash_init
@invite switch:
>>> rename flash:config\.text flash:config\.text\.old
@invite
IOS
lancer $S $P RELAIS_PARAM_PLATEFORME=catalyst-classique
echoue
etape_ko 3
avant "rename flash:config.text flash:config.text.old" "boot"

cas "ROMMON jamais atteint"
lancer $S $P RELAIS_PARAM_PLATEFORME=routeur
echoue
etape_ko 2
pas_envoye "confreg 0x2142"

cas "récupération désactivée sur l'équipement"
scenario <<'IOS'
>>> <BREAK>
The password-recovery mechanism is disabled.
@invite
IOS
lancer $S $P RELAIS_PARAM_PLATEFORME=routeur
echoue
etape_ko 2
derniere_ligne "disabled"

cas "sans confirmation"
lancer $S $P RELAIS_PARAM_PLATEFORME=routeur RELAIS_PARAM_CONFIRMER=false
echoue
etape_ko 1
[ ! -s "$FAUX_DIR/journal" ] || faute "envoi malgré le refus"

termine
