# Tests de cisco/scripts/ios/ios-upgrade : mise à jour IOS assistée (mode
# client), un cas par garde-fou de la décision 7 du jalon 6.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/ios-upgrade
NEUVE=c2960x-universalk9-mz.152-7.E9.bin
ANCIENNE=c2960x-universalk9-mz.152-7.E8.bin
INACTIVE=c2960x-universalk9-mz.152-4.E10.bin
MD5=5b3c9e2a7d41f08e6c1b2a3d4e5f6071
P="RELAIS_PARAM_IMAGE=$NEUVE RELAIS_PARAM_IMAGE_MD5=$MD5 RELAIS_PARAM_IMAGE_TAILLE=26843648 RELAIS_PARAM_DELAI_RETOUR=20 RETOUR_PAUSE=0 RETOUR_ESSAIS=2"
SANS_ID="RELAIS_ACCES_USER= RELAIS_ACCES_PASS= RELAIS_ACCES_ENABLE="
BOOT="boot system flash:$NEUVE;flash:/$ANCIENNE"

# version_e8 [MEMBRES] [TABLE] : show version d'un 2960-X sur E8 (pile de
# MEMBRES ; TABLE=non : sans la table « Switch Ports Model », pas un
# Catalyst).
version_e8() {
	scenario <<'IOS'
>>> show version
Cisco IOS Software, C2960X Software (C2960X-UNIVERSALK9-M), Version 15.2(7)E8, RELEASE SOFTWARE (fc3)
ROM: Bootstrap program is C2960X boot loader
BOOTLDR: C2960X Boot Loader (C2960X-HBOOT-M) Version 15.2(7r)E1, RELEASE SOFTWARE (fc1)

sw-accueil uptime is 3 weeks, 2 days, 4 hours, 11 minutes
System image file is "flash:/c2960x-universalk9-mz.152-7.E8.bin"

cisco WS-C2960X-24PS-L (APM86XXX) processor (revision B0) with 524288K bytes of memory.
Processor board ID FOC1234X567
Model number                    : WS-C2960X-24PS-L
System serial number            : FOC1234X567
IOS
	if [ "${2:-oui}" = oui ]; then
		scenario <<'IOS'

Switch Ports Model                     SW Version            SW Image
------ ----- -----                     ----------            ----------
*    1 28    WS-C2960X-24PS-L          15.2(7)E8             C2960X-UNIVERSALK9-M
IOS
		[ "${1:-1}" -le 1 ] ||
			echo "     2 28    WS-C2960X-24PS-L          15.2(7)E8             C2960X-UNIVERSALK9-M" | scenario
	fi
	scenario <<'IOS'

Configuration register is 0xF
IOS
}

# apres [IMAGE] : show version au retour, sur IMAGE (E9 par défaut).
apres() {
	scenario <<IOS
>>> show version
Cisco IOS Software, C2960X Software (C2960X-UNIVERSALK9-M), Version 15.2(7)E9, RELEASE SOFTWARE (fc3)
BOOTLDR: C2960X Boot Loader (C2960X-HBOOT-M) Version 15.2(7r)E1, RELEASE SOFTWARE (fc1)
sw-accueil uptime is 2 minutes
System image file is "flash:${1:-$NEUVE}"
Model number                    : WS-C2960X-24PS-L
System serial number            : FOC1234X567
IOS
}

# config [APRES] : redondance absente, running-config, boot system, write
# memory, boot system relu.
config() {
	scenario <<'IOS'
>>> show redundancy states
                ^
% Invalid input detected at '^' marker.
>>> show running-config
Building configuration...

Current configuration : 1520 bytes
!
version 15.2
hostname sw-accueil
!
boot system flash:/c2960x-universalk9-mz.152-7.E8.bin
!
end
>>> show running-config \| include \^boot system
boot system flash:/c2960x-universalk9-mz.152-7.E8.bin
>>> show boot
BOOT path-list      : flash:/c2960x-universalk9-mz.152-7.E8.bin
>>> write memory
Building configuration...
[OK]
IOS
	# Relue après write memory : la nouvelle image en tête (APRES=non : la
	# ligne n'a pas changé).
	if [ "${1:-oui}" = oui ]; then
		echo '>>> show running-config \| include \^boot system' | scenario
		echo "$BOOT" | scenario
	else
		echo '>>> show running-config \| include \^boot system' | scenario
		echo "boot system flash:/$ANCIENNE" | scenario
	fi
}

# flash LIBRE [NEUVE] : dir flash: avec LIBRE octets libres (et la nouvelle
# image déjà là si NEUVE=oui).
flash() {
	scenario <<IOS
>>> dir flash:
Directory of flash:/

    2  -rwx        1048   Mar 1 1993 00:01:23 +00:00  multiple-fs
    3  -rwx    26672128   Mar 1 1993 00:12:40 +00:00  $ANCIENNE
    5  -rwx    25210368   Mar 1 1993 00:02:11 +00:00  $INACTIVE
    7  -rwx        3150   Mar 1 1993 00:20:11 +00:00  config.text
IOS
	[ "${2:-non}" = non ] || echo "    9  -rwx    26843648   Mar 1 1993 02:00:00 +00:00  $NEUVE" | scenario
	scenario <<IOS

122185728 bytes total ($1 bytes free)
IOS
}

copie_ok() {
	scenario <<'IOS'
>>> copy http://192\.0\.2\.10:8069/c2960x-universalk9-mz\.152-7\.E9\.bin flash:c2960x-universalk9-mz\.152-7\.E9\.bin
Destination filename [c2960x-universalk9-mz.152-7.E9.bin]?
@@
Accessing http://192.0.2.10:8069/c2960x-universalk9-mz.152-7.E9.bin...
26843648 bytes copied in 98.312 secs (273042 bytes/sec)
IOS
}

verify_ok() {
	scenario <<'IOS'
>>> verify /md5 flash:c2960x-universalk9-mz\.152-7\.E9\.bin 5b3c9e2a7d41f08e6c1b2a3d4e5f6071
....................................................Done!
Verified (flash:c2960x-universalk9-mz.152-7.E9.bin) = 5b3c9e2a7d41f08e6c1b2a3d4e5f6071
IOS
}

reload_ok() {
	scenario <<'IOS'
>>> reload
Proceed with reload? [confirm]
@invite
IOS
}

# complet : un 2960-X sur E8, assez de place, copie et MD5 bons.
complet() {
	version_e8
	config
	flash 60145664
	copie_ok
	verify_ok
	reload_ok
}

# rien_change : aucune action sur l'équipement (ni suppression, ni copie,
# ni boot system, ni reload).
rien_change() {
	pas_envoye_motif "^(delete|copy|boot system|no boot system|write memory|reload)"
}

cas "retour-ok : mise à jour en SSH, version vérifiée au retour"
complet
apres
lancer $S $P
reussi
etapes_ok 8
lignes_valides
envoye "copy http://192.0.2.10:8069/$NEUVE flash:$NEUVE"
envoye "verify /md5 flash:$NEUVE $MD5"
avant "verify /md5 flash:$NEUVE $MD5" "$BOOT"
avant "$BOOT" "write memory"
avant "write memory" "reload"
grep -Eq '^TYPE running sw-accueil-[0-9]{8}-[0-9]{4}-before-upgrade-running\.cfg$' "$FAUX_DIR/evenements" ||
	faute "configuration non déposée comme running"
[ "$(grep -c '^CONNECT' "$FAUX_DIR/evenements")" -eq 2 ] || faute "reconnexion après le reload attendue"
pas_de_ligne equipement
pas_de_ligne alerte
derniere_ligne "15.2(7)E9"

cas "ancienne-image-en-second : Catalyst, une seule ligne boot system"
complet
apres
lancer $S $P
reussi
envoye "no boot system"
envoye "$BOOT"
avant "no boot system" "$BOOT"

cas "ancienne-image-en-second : hors Catalyst, deux lignes dans l'ordre"
version_e8 1 non
config
flash 60145664
copie_ok
verify_ok
reload_ok
apres
lancer $S $P
reussi
avant "boot system flash:$NEUVE" "boot system flash:/$ANCIENNE"

cas "boot-non-pris : boot system relu sans la nouvelle image, pas de reload"
version_e8
config non
flash 60145664
copie_ok
verify_ok
reload_ok
lancer $S $P
echoue
etape_ko 6
pas_envoye "reload"
derniere_ligne "boot system"

cas "modele-hors-liste : refus, rien fait"
complet
lancer $S $P RELAIS_PARAM_MODELES=WS-C2960X-48FPD-L,WS-C2960X-24PD-L
echoue
etape_ko 2
derniere_ligne "WS-C2960X-24PS-L"
rien_change
! grep -q '^DEPOSER' "$FAUX_DIR/evenements" || faute "déposé malgré le refus"

cas "modèle dans la liste : accepté"
complet
apres
lancer $S $P RELAIS_PARAM_MODELES=WS-C2960X-48FPD-L,WS-C2960X-24PS-L
reussi

cas "plateforme-inconnue-client : image d'une autre plateforme, refus"
complet
lancer $S RELAIS_PARAM_IMAGE=isr4300-universalk9.16.09.05.SPA.bin RELAIS_PARAM_IMAGE_MD5=$MD5 RELAIS_PARAM_IMAGE_TAILLE=26843648
echoue
etape_ko 2
derniere_ligne "platform"
rien_change

cas "plateforme-inconnue-client : image en service illisible, refus (doute)"
scenario <<'IOS'
>>> show version
Cisco IOS Software, C2960X Software (C2960X-UNIVERSALK9-M), Version 15.2(7)E8, RELEASE SOFTWARE (fc3)
IOS
config
lancer $S $P
echoue
etape_ko 2
rien_change

cas "place-insuffisante-sans-accord : refus, rien supprimé ni copié"
version_e8
config
flash 12000000
copie_ok
lancer $S $P
echoue
etape_ko 4
derniere_ligne "liberer_flash"
rien_change

cas "place insuffisante avec accord : seules les images inactives supprimées"
version_e8
config
flash 12000000
scenario <<'IOS'
>>> delete /force flash:c2960x-universalk9-mz\.152-4\.E10\.bin
IOS
flash 37210368
copie_ok
verify_ok
reload_ok
apres
lancer $S $P RELAIS_PARAM_LIBERER_FLASH=true
reussi
envoye "delete /force flash:$INACTIVE"
pas_envoye_motif "^delete .*($ANCIENNE|config\.text|multiple-fs)"
avant "delete /force flash:$INACTIVE" "copy http://192.0.2.10:8069/$NEUVE flash:$NEUVE"

cas "place insuffisante même avec accord : refus, rien supprimé"
version_e8
config
flash 1000000
lancer $S $P RELAIS_PARAM_LIBERER_FLASH=true
echoue
etape_ko 4
rien_change

cas "md5-faux : refus avant boot system"
version_e8
config
flash 60145664
copie_ok
scenario <<'IOS'
>>> verify /md5 flash:c2960x.*
....................................................Done!
%Error verifying flash:c2960x-universalk9-mz.152-7.E9.bin
Computed signature  = 0f0e0d0c0b0a09080706050403020100
Submitted signature = 5b3c9e2a7d41f08e6c1b2a3d4e5f6071
IOS
reload_ok
lancer $S $P
echoue
etape_ko 5
derniere_ligne "hash"
pas_envoye_motif "^(no )?boot system"
pas_envoye "write memory"
pas_envoye "reload"

cas "config-non-sauvegardee : dépôt refusé, refus avant toute action"
complet
lancer $S $P FAUX_DEPOSER_KO=1
echoue
etape_ko 3
derniere_ligne "not saved"
rien_change
pas_envoye "dir flash:"

cas "config-non-sauvegardee : running-config illisible, refus"
version_e8
scenario <<'IOS'
>>> show redundancy states
>>> show running-config
                  ^
% Invalid input detected at '^' marker.
IOS
flash 60145664
lancer $S $P
echoue
etape_ko 3
rien_change
! grep -q '^DEPOSER' "$FAUX_DIR/evenements" || faute "déposé malgré l'échec"

cas "rommon-trop-ancien : refus"
complet
lancer $S $P 'RELAIS_PARAM_ROMMON_MIN=15.2(8r)E2'
echoue
etape_ko 2
derniere_ligne "ROMMON"
rien_change

cas "ROMMON au minimum : accepté"
complet
apres
lancer $S $P 'RELAIS_PARAM_ROMMON_MIN=15.2(7r)E1'
reussi

cas "rommon-trop-ancien : minimum lu dans rommon-min.txt du script"
complet
cp -R "$RACINE/$S" "$FAUX_DIR/script"
printf '%s\n' '^c2960x-.*\.152-7\.E9\.bin$ 15.2(7r)E2' >>"$FAUX_DIR/script/rommon-min.txt"
CODE=0
(cd "$FAUX_DIR" && env $P sh "$FAUX_DIR/script/run.sh") >"$FAUX_DIR/sortie" 2>&1 || CODE=$?
echoue
etape_ko 2
derniere_ligne "15.2(7r)E2"
rien_change

cas "pile-detectee : refus"
version_e8 2
config
flash 60145664
lancer $S $P
echoue
etape_ko 2
derniere_ligne "stack"
rien_change

cas "double-superviseur : refus"
version_e8
scenario <<'IOS'
>>> show redundancy states
       my state = 13 -ACTIVE
     peer state = 8  -STANDBY HOT
IOS
config
flash 60145664
lancer $S $P
echoue
etape_ko 2
derniere_ligne "supervisor"
rien_change

cas "mode INSTALL : refus (ios-upgrade-install)"
scenario <<'IOS'
>>> show version
Cisco IOS XE Software, Version 17.09.04a
System image file is "flash:packages.conf"
IOS
config
lancer $S RELAIS_PARAM_IMAGE=cat9k_iosxe.17.09.05.SPA.bin RELAIS_PARAM_IMAGE_MD5=$MD5 RELAIS_PARAM_IMAGE_TAILLE=1200000000
echoue
etape_ko 2
derniere_ligne "ios-upgrade-install"
rien_change

cas "non-revenu : SSH, @alerte puis échec"
complet
lancer $S $P FAUX_CONNECT_KO_APRES=1
echoue
etape_ko 8
lignes_valides
ligne alerte niveau=critique
pas_de_ligne equipement
derniere_ligne "not back"

cas "non-revenu : console, aucune invite dans le délai"
complet
scenario <<'IOS'
>>>
Reloading...
@invite
IOS
lancer $S $P RELAIS_CONNEXION=console:console1 RELAIS_PARAM_IP_BOITIER=192.0.2.10
echoue
etape_ko 8
ligne alerte niveau=critique

cas "retour-ok : console sans login, sans identifiant (image déjà en flash)"
version_e8
config
flash 60145664 oui
verify_ok
reload_ok
scenario <<'IOS'
>>>
@invite Switch#
>>>
Loading "flash:c2960x-universalk9-mz.152-7.E9.bin"...@@@@@@@@@@@@@@
######################################################################
Press RETURN to get started!
@invite
>>>
IOS
apres
lancer $S $P RELAIS_CONNEXION=console:console1 $SANS_ID
reussi
etapes_ok 8
pas_envoye_motif "^copy http"
pas_de_ligne alerte
! grep -q '^LOGIN' "$FAUX_DIR/evenements" || faute "authentification sans identifiant"

cas "retour sur une autre image : échec, sans alerte"
complet
apres "$ANCIENNE"
lancer $S $P
echoue
etape_ko 8
derniere_ligne "$ANCIENNE"
pas_de_ligne alerte

cas "sans identifiant en SSH : échec net, rien fait"
complet
lancer $S $P $SANS_ID
echoue
etape_ko 2
derniere_ligne "SSH needs one"
rien_change

cas "sans identifiant : login demandé, échec net"
scenario <<'IOS'
>>>
@invite Username:
IOS
lancer $S $P RELAIS_CONNEXION=console:console1 $SANS_ID
echoue
derniere_ligne "asks for a login"
[ "$(wc -l <"$FAUX_DIR/journal")" -eq 1 ] || faute "plus d'une ligne envoyée"

cas "paramètres : image, empreinte ou taille absentes"
lancer $S RELAIS_PARAM_IMAGE=$NEUVE RELAIS_PARAM_IMAGE_TAILLE=26843648
echoue
etape_ko 1
lancer $S RELAIS_PARAM_IMAGE=$NEUVE RELAIS_PARAM_IMAGE_MD5=$MD5
echoue
etape_ko 1
lancer $S "RELAIS_PARAM_IMAGE=a;reload" RELAIS_PARAM_IMAGE_MD5=$MD5 RELAIS_PARAM_IMAGE_TAILLE=1
echoue
! grep -q '^CONNECT' "$FAUX_DIR/evenements" || faute "connexion malgré des paramètres faux"

cas "image déjà en service : rien à faire"
complet
lancer $S RELAIS_PARAM_IMAGE=$ANCIENNE RELAIS_PARAM_IMAGE_MD5=$MD5 RELAIS_PARAM_IMAGE_TAILLE=26672128
echoue
derniere_ligne "already"
rien_change

termine
