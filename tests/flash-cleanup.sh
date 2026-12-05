# Tests de cisco/scripts/ios/flash-cleanup.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/flash-cleanup

flash() {
	scenario <<'IOS'
>>> show version
Cisco IOS Software, C2960X Software (C2960X-UNIVERSALK9-M), Version 15.2(7)E9, RELEASE SOFTWARE (fc3)
System image file is "flash:/c2960x-universalk9-mz.152-7.E9.bin"
>>> show running-config \| include \^boot system
boot system flash:c2960x-universalk9-mz.152-7.E9.bin;flash:/c2960x-universalk9-mz.152-7.E8.bin
>>> dir flash:
Directory of flash:/

    2  -rwx        1048   Mar 1 1993 00:01:23 +00:00  multiple-fs
    3  -rwx    26672128   Mar 1 1993 00:12:40 +00:00  c2960x-universalk9-mz.152-7.E8.bin
    4  -rwx    26843648   Mar 1 1993 01:12:40 +00:00  c2960x-universalk9-mz.152-7.E9.bin
    5  -rwx    25210368   Mar 1 1993 00:02:11 +00:00  c2960x-universalk9-mz.152-4.E10.bin
    6  drwx         512   Mar 1 1993 00:05:00 +00:00  c2960x-universalk9-mz.152-2.E6
    7  -rwx        3150   Mar 1 1993 00:20:11 +00:00  config.text
    8  -rwx         736   Mar 1 1993 00:20:11 +00:00  vlan.dat

122185728 bytes total (18145664 bytes free)
IOS
}

cas "sans nom : seules les images inactives sont listées, rien n'est supprimé"
flash
lancer $S RELAIS_PARAM_CONFIRMER=true
reussi
pas_envoye_motif "^delete"
grep -q '^candidate: c2960x-universalk9-mz.152-4.E10.bin ' "$FAUX_DIR/sortie" || faute "E10 absent"
grep -q '^candidate: c2960x-universalk9-mz.152-2.E6 ' "$FAUX_DIR/sortie" || faute "dossier E6 absent"
! grep '^candidate:' "$FAUX_DIR/sortie" | grep -q -e 'E9.bin' -e 'E8.bin' -e config.text -e vlan.dat || faute "fichier protégé proposé"
[ "$(grep -c '^candidate:' "$FAUX_DIR/sortie")" -eq 2 ] || faute "2 candidates attendues"

cas "--lister n'existe plus (Relais le lance sans connexion)"
! grep -q 'source: script' "$RACINE/$S/relais.yaml" || faute "source: script encore là"
lister $S fichiers
echoue
[ ! -s "$FAUX_DIR/journal" ] || faute "équipement joint par --lister"

cas "suppression confirmée"
flash
lancer $S "RELAIS_PARAM_FICHIERS=c2960x-universalk9-mz.152-4.E10.bin c2960x-universalk9-mz.152-2.E6" RELAIS_PARAM_CONFIRMER=true
reussi
etapes_ok 3
envoye "delete /force flash:c2960x-universalk9-mz.152-4.E10.bin"
envoye "delete /force /recursive flash:c2960x-universalk9-mz.152-2.E6"

cas "fichier protégé refusé"
flash
lancer $S RELAIS_PARAM_FICHIERS=c2960x-universalk9-mz.152-7.E8.bin RELAIS_PARAM_CONFIRMER=true
echoue
pas_envoye_motif "^delete"
derniere_ligne "E8.bin"

cas "sans confirmation : aperçu seul"
flash
lancer $S RELAIS_PARAM_FICHIERS=c2960x-universalk9-mz.152-4.E10.bin
reussi
pas_envoye_motif "^delete"
sortie_contient "preview"

cas "mode INSTALL refusé"
scenario <<'IOS'
>>> show version
System image file is "flash:packages.conf"
IOS
lancer $S RELAIS_PARAM_FICHIERS=x.pkg RELAIS_PARAM_CONFIRMER=true
echoue
derniere_ligne "install-cleanup"

termine
