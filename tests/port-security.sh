# Tests de cisco/scripts/ios/port-security.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/port-security

acces() {
	scenario <<IOS
>>> show interfaces $1 switchport
Name: $1
Switchport: Enabled
Administrative Mode: ${2:-static access}
IOS
}

cas "configurer"
acces Gi1/0/5
lancer $S RELAIS_PARAM_ACTION=configurer RELAIS_PARAM_PORTS=Gi1/0/5 RELAIS_PARAM_MAXIMUM=3 RELAIS_PARAM_STICKY=true RELAIS_PARAM_VIOLATION=restrict
reussi
etapes_ok 3
envoye "interface Gi1/0/5"
envoye "switchport port-security maximum 3"
envoye "switchport port-security violation restrict"
envoye "switchport port-security mac-address sticky"
envoye "switchport port-security"
avant "switchport port-security maximum 3" "switchport port-security"

cas "port pas en access refusé"
acces Gi1/0/5 "dynamic auto"
lancer $S RELAIS_PARAM_ACTION=configurer RELAIS_PARAM_PORTS=Gi1/0/5
echoue
pas_envoye "switchport port-security"

cas "état en lecture seule"
lancer $S RELAIS_PARAM_ACTION=etat
reussi
envoye "show port-security"
envoye "show port-security address"
pas_envoye "configure terminal"

cas "réactiver et oublier les adresses apprises"
lancer $S RELAIS_PARAM_ACTION=reactiver RELAIS_PARAM_PORTS=Gi1/0/5 RELAIS_PARAM_OUBLIER_STICKY=true
reussi
envoye "clear port-security sticky interface Gi1/0/5"
envoye "shutdown"
envoye "no shutdown"
avant "shutdown" "no shutdown"

termine
