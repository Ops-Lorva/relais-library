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

cas "lister les ports en err-disabled"
errdis
lister $S ports
reussi
grep -qx '{"valeur":"Gi1/0/3","libelle":"Gi1/0/3 — bpduguard"}' "$FAUX_DIR/sortie" || faute "Gi1/0/3 absent de la liste"
grep -qx '{"valeur":"Gi1/0/7","libelle":"Gi1/0/7 — psecure-violation"}' "$FAUX_DIR/sortie" || faute "Gi1/0/7 absent de la liste"

cas "état"
errdis
lancer $S RELAIS_PARAM_ACTION=etat
reussi
envoye "show errdisable recovery"
sortie_contient "2 port(s) en err-disabled"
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
lancer $S RELAIS_PARAM_ACTION=recuperation_auto "RELAIS_PARAM_CAUSES=bpduguard,psecure-violation" RELAIS_PARAM_INTERVALLE=600
reussi
envoye "errdisable recovery cause bpduguard"
envoye "errdisable recovery cause psecure-violation"
envoye "errdisable recovery interval 600"

termine
