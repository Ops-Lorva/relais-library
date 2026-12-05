# Tests de cisco/scripts/ios/errdisable.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/errdisable

errdis() {
	scenario <<'IOS'
>>> show interfaces status err-disabled
Port      Name               Status       Reason               Err-disabled Vlans
Gi1/0/3   bureau 12          err-disabled bpduguard
Gi1/0/7                      err-disabled psecure-violation
IOS
}

cas "ports proposés depuis les interfaces lues, jamais par --lister"
# Relais lance --lister sans connexion ni identifiant : la liste ne peut
# pas venir de l'équipement.
grep -A3 'id: ports' "$RACINE/$S/relais.yaml" | grep -q 'source: interfaces' || faute "ports sans source: interfaces"
! grep -q -e 'source: script' "$RACINE/$S/relais.yaml" || faute "source: script encore là"
lister $S ports
echoue
[ ! -s "$FAUX_DIR/journal" ] || faute "équipement joint par --lister"

cas "état"
errdis
lancer $S RELAIS_PARAM_ACTION=etat
reussi
envoye "show errdisable recovery"
sortie_contient "2 err-disabled port(s)"
pas_envoye "configure terminal"

cas "réactiver un port"
errdis
lancer $S RELAIS_PARAM_ACTION=reactiver RELAIS_PARAM_PORTS=Gi1/0/3
reussi
envoye "interface Gi1/0/3"
envoye "shutdown"
envoye "no shutdown"
sortie_contient "bpduguard"

cas "réactiver un port qui n'est pas en err-disabled"
errdis
lancer $S RELAIS_PARAM_ACTION=reactiver RELAIS_PARAM_PORTS=Gi1/0/9
echoue
pas_envoye "shutdown"

cas "récupération automatique"
lancer $S RELAIS_PARAM_ACTION=recuperation_auto "RELAIS_PARAM_CAUSES=bpduguard psecure-violation" RELAIS_PARAM_INTERVALLE=600
reussi
envoye "errdisable recovery cause bpduguard"
envoye "errdisable recovery cause psecure-violation"
envoye "errdisable recovery interval 600"

termine
