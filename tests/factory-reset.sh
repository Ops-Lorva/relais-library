# Tests de cisco/scripts/ios/factory-reset.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/factory-reset

commun() {
	scenario <<'IOS'
>>> show running-config \| include \^hostname
hostname sw-test
>>> write erase
Erasing the nvram filesystem will remove all configuration files! Continue? [confirm]
@@
[OK]
Erase of nvram: complete
>>> reload
System configuration has been modified. Save? [yes/no]: 
@@
Proceed with reload? [confirm]
@invite
IOS
}

cas "remise à zéro complète"
commun
scenario <<'IOS'
>>> dir flash:vlan\.dat
Directory of flash:/vlan.dat

    8  -rwx         736   Mar 1 1993 00:20:11 +00:00  vlan.dat
IOS
lancer $S RELAIS_CONNEXION=console:1 RELAIS_PARAM_HOSTNAME=sw-test RELAIS_PARAM_VLAN_DAT=true
reussi
etapes_ok 5
envoye "write erase"
envoye "delete /force flash:vlan.dat"
envoye "reload"
envoye "no"
pas_envoye "yes"
avant "write erase" "reload"

cas "nom différent : rien n'est effacé"
commun
lancer $S RELAIS_CONNEXION=console:1 RELAIS_PARAM_HOSTNAME=sw-autre
echoue
etape_ko 2
pas_envoye "write erase"
pas_envoye "reload"

cas "sans vlan.dat"
commun
scenario <<'IOS'
>>> dir flash:vlan\.dat
%Error opening flash:/vlan.dat (No such file or directory)
IOS
lancer $S RELAIS_CONNEXION=console:1 RELAIS_PARAM_HOSTNAME=sw-test RELAIS_PARAM_VLAN_DAT=true
reussi
pas_envoye_motif "^delete"

cas "effacement non confirmé par l'équipement"
scenario <<'IOS'
>>> show running-config \| include \^hostname
hostname sw-test
>>> write erase
Erasing the nvram filesystem will remove all configuration files! Continue? [confirm]
@@
%Error erasing nvram: (I/O error)
IOS
lancer $S RELAIS_CONNEXION=console:1 RELAIS_PARAM_HOSTNAME=sw-test
echoue
etape_ko 3
pas_envoye "reload"

termine
