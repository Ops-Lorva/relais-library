# Tests de cisco/scripts/ios/get-config.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/get-config

# equipement : running-config, startup-config et version d'un commutateur.
equipement() {
	scenario <<'IOS'
>>> show running-config
Building configuration...

Current configuration : 1520 bytes
!
version 15.2
hostname sw-test
!
enable secret 9 $9$exempleexempleexemple
!
interface GigabitEthernet1/0/1
 description poste-01
 switchport access vlan 10
!
banner motd ^C
@ acces reserve au personnel autorise
^C
end
>>> show version
Cisco IOS Software, C2960X Software (C2960X-UNIVERSALK9-M), Version 15.2(7)E8, RELEASE SOFTWARE (fc3)
BOOTLDR: C2960X Boot Loader (C2960X-HBOOT-M) Version 15.2(7r)E1, RELEASE SOFTWARE (fc1)
sw-test uptime is 3 weeks, 2 days, 4 hours, 11 minutes
System image file is "flash:/c2960x-universalk9-mz.152-7.E8.bin"
Model number                    : WS-C2960X-24PS-L
System serial number            : FOC0000X0AA
IOS
}

# fichier SUFFIXE : chemin du fichier déposé dont le nom finit par SUFFIXE.
fichier() {
	ls "$FAUX_DIR/depots/"*"$1" 2>/dev/null | head -n1
}

cas "running, startup et version déposées au hub"
equipement
scenario <<'IOS'
>>> show startup-config
Using 1520 out of 524288 bytes
!
version 15.2
hostname sw-test
!
end
IOS
lancer $S
reussi
etapes_ok 5
envoye "terminal length 0"
grep -Eq '^DEPOSER sw-test-[0-9]{8}-[0-9]{4}-running\.cfg$' "$FAUX_DIR/evenements" || faute "running non déposée"
grep -Eq '^DEPOSER sw-test-[0-9]{8}-[0-9]{4}-startup\.cfg$' "$FAUX_DIR/evenements" || faute "startup non déposée"
grep -Eq '^DEPOSER sw-test-[0-9]{8}-[0-9]{4}-version\.txt$' "$FAUX_DIR/evenements" || faute "version non déposée"
r=$(fichier -running.cfg)
[ -n "$r" ] && grep -qx " switchport access vlan 10" "$r" || faute "running-config incomplète"
[ -n "$r" ] && grep -qx "end" "$r" || faute "running-config sans end"
# Gardée telle quelle : une ligne qui commence par « @ » n'est pas décalée.
[ -n "$r" ] && grep -qx "@ acces reserve au personnel autorise" "$r" || faute "bannière modifiée dans la running-config"
# Ni l'écho de la commande, ni l'invite, ni « Building configuration ».
[ -n "$r" ] && ! grep -q -e "^show running" -e "Switch#" -e "Building configuration" "$r" || faute "running-config avec écho, invite ou bandeau"
v=$(fichier -version.txt)
[ -n "$v" ] && grep -q "Version 15.2(7)E8" "$v" || faute "version incomplète"
grep -q "Using 1520" "$(fichier -startup.cfg)" || faute "startup-config incomplète"
# La configuration n'est pas recopiée dans la sortie (gardée sur le hub).
sortie_sans "switchport access vlan 10"
sortie_sans "enable secret"
sortie_contient "15.2(7)E8"

cas "startup absente : signalée sans échec"
equipement
scenario <<'IOS'
>>> show startup-config
startup-config is not present
IOS
lancer $S
reussi
etapes_ok 5
sortie_contient "no startup-config"
grep -q 'startup' "$FAUX_DIR/evenements" && faute "startup absente déposée"
grep -q 'running\.cfg$' "$FAUX_DIR/evenements" || faute "running non déposée"

cas "running-config refusée : échec"
scenario <<'IOS'
>>> show running-config
                  ^
% Invalid input detected at '^' marker.
IOS
lancer $S
echoue
etape_ko 2
pas_envoye "show version"
! grep -q '^DEPOSER' "$FAUX_DIR/evenements" || faute "déposé malgré l'échec"

cas "pas de réponse : échec, rien déposé"
scenario <<'IOS'
>>> show running-config
Building configuration...
@invite
IOS
lancer $S
echoue
etape_ko 2
derniere_ligne "no answer"
pas_envoye "show startup-config"

cas "mode utilisateur (>) : running-config refusée"
scenario <<'IOS'
>>> show running-config
                  ^
% Invalid input detected at '^' marker.
@invite Switch>
IOS
lancer $S
echoue
derniere_ligne "privileged"

cas "fichiers écrits dans le dossier de l'exécution, pas ailleurs"
equipement
lancer $S
reussi
ls "$FAUX_DIR"/sw-test-*-running.cfg >/dev/null 2>&1 || faute "running-config absente du dossier de l'exécution"
! ls "$RACINE"/sw-test-* >/dev/null 2>&1 || faute "fichier écrit hors du dossier de l'exécution"

cas "dépôts typés : running et startup sont des configurations"
equipement
scenario <<'IOS'
>>> show startup-config
Using 1520 out of 524288 bytes
hostname sw-test
end
IOS
lancer $S
reussi
r=$(basename "$(fichier -running.cfg)")
s=$(basename "$(fichier -startup.cfg)")
depose_type running "$r"
depose_type startup "$s"
! grep -q '^TYPE .*-version\.txt$' "$FAUX_DIR/evenements" || faute "show version déposée comme configuration"

cas "ligne @equipement pour le hub"
equipement
lancer $S
reussi
lignes_valides
ligne equipement serie=FOC0000X0AA nom=sw-test modele=WS-C2960X-24PS-L 'version=15.2(7)E8' plateforme=c2960x \
	'rommon=15.2(7r)E1' adresse=198.51.100.2 mode=bundle

cas "sans identifiant : console sans login"
equipement
lancer $S RELAIS_CONNEXION=console:console1 RELAIS_ACCES_USER= RELAIS_ACCES_PASS= RELAIS_ACCES_ENABLE=
reussi
etapes_ok 5
grep -qx 'CONNECT console:console1 ' "$FAUX_DIR/evenements" || faute "connexion sans identifiant attendue"
! grep -q '^LOGIN' "$FAUX_DIR/evenements" || faute "authentification sans identifiant"
grep -q 'running\.cfg$' "$FAUX_DIR/evenements" || faute "running non déposée"

cas "sans identifiant : mode utilisateur, enable sans mot de passe"
equipement
scenario <<'IOS'
>>>
@invite Switch>
>>> enable
IOS
lancer $S RELAIS_CONNEXION=console:console1 RELAIS_ACCES_USER= RELAIS_ACCES_PASS= RELAIS_ACCES_ENABLE=
reussi
envoye "enable"

cas "sans identifiant : login demandé, échec net sans insister"
scenario <<'IOS'
>>>
@invite Username:
IOS
lancer $S RELAIS_CONNEXION=console:console1 RELAIS_ACCES_USER= RELAIS_ACCES_PASS= RELAIS_ACCES_ENABLE=
echoue
etape_ko 1
derniere_ligne "asks for a login"
[ "$(wc -l <"$FAUX_DIR/journal")" -eq 1 ] || faute "plus d'une ligne envoyée : $(tr '\n' '|' <"$FAUX_DIR/journal")"
! grep -q '^DEPOSER' "$FAUX_DIR/evenements" || faute "déposé malgré l'échec"

cas "sans identifiant : enable demande un mot de passe, échec net"
scenario <<'IOS'
>>>
@invite Switch>
>>> enable
@invite Password:
IOS
lancer $S RELAIS_CONNEXION=console:console1 RELAIS_ACCES_USER= RELAIS_ACCES_PASS= RELAIS_ACCES_ENABLE=
echoue
derniere_ligne "enable asks for a password"
pas_envoye "show running-config"

cas "sans identifiant en SSH : échec net"
lancer $S RELAIS_ACCES_USER= RELAIS_ACCES_PASS= RELAIS_ACCES_ENABLE=
echoue
etape_ko 1
derniere_ligne "SSH needs one"
! grep -q '^CONNECT' "$FAUX_DIR/evenements" || faute "connexion tentée"

cas "connexion impossible"
lancer $S FAUX_CONNECT_KO=1
echoue
etape_ko 1

termine
