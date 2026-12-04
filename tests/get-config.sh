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
end
>>> show version
Cisco IOS Software, C2960X Software (C2960X-UNIVERSALK9-M), Version 15.2(7)E8, RELEASE SOFTWARE (fc3)
sw-test uptime is 3 weeks, 2 days, 4 hours, 11 minutes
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

cas "connexion impossible"
lancer $S FAUX_CONNECT_KO=1
echoue
etape_ko 1

termine
