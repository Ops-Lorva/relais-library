#!/bin/sh
# Supervision (Cisco IOS / IOS-XE) : SNMPv3 en lecture, syslog, horodatage,
# NTP et fuseau horaire.
set -eu
LC_ALL=C
export LC_ALL
exec 3>&1
. "${RELAIS_AIDE:?RELAIS_AIDE absent : bibliothèque d'aide introuvable}"

courante=1
ok() { echo "@etape $1 ok ${2:-}" >&3; courante=$(($1 + 1)); }
echec() { echo "@etape $courante ko $*" >&3; echo "$*" >&2; exit 1; }
vrai() { case ${1:-} in true | 1 | oui | yes | on) return 0 ;; *) return 1 ;; esac; }

# texte_sur NOM VALEUR MAX [JEU] : rend VALEUR si elle ne dépasse pas MAX
# caractères et ne contient que la liste blanche du JEU (jamais de caractère
# de contrôle, de « ? », de « # » ni de « | ») ; sinon échec, sans afficher
# la valeur. Vide accepté (paramètre facultatif).
texte_sur() {
	_v=$2
	case ${4:-nom} in
	nom) _jeu='A-Za-z0-9._-' _quoi="lettres sans accent, chiffres, . _ -" ;;
	phrase) _jeu='A-Za-z0-9 ._:/,()+@=-' _quoi="lettres sans accent, chiffres, espace et . _ : / , ( ) + @ = -" ;;
	secret) _jeu='A-Za-z0-9!$%&*+,./:;<=>@^_{}~-' _quoi="lettres sans accent, chiffres et ! \$ % & * + , . / : ; < = > @ ^ _ { } ~ -" ;;
	liste) _jeu='0-9,-' _quoi="chiffres, virgules et tirets" ;;
	ip) _jeu='0-9.' _quoi="une adresse IPv4" ;;
	hex) _jeu='0-9a-fA-F' _quoi="des chiffres hexadécimaux" ;;
	mac) _jeu='0-9a-fA-F:.-' _quoi="une adresse MAC" ;;
	*) echec "$1 : jeu de caractères inconnu" ;;
	esac
	[ "${#_v}" -le "$3" ] || echec "$1 : plus de $3 caractères"
	case $_v in *[!$_jeu]*) echec "$1 : caractère refusé ($_quoi attendus)" ;; esac
	if [ "${4:-}" = ip ] && [ -n "$_v" ]; then
		printf '%s\n' "$_v" | awk -F. 'NF != 4 {exit 1} {for (i = 1; i <= 4; i++) if ($i == "" || $i > 255) exit 1}' ||
			echec "$1 : adresse IPv4 invalide"
	fi
	printf '%s\n' "$_v"
}

# nombre_sur NOM VALEUR MIN MAX : rend VALEUR si c'est un entier de MIN à
# MAX ; vide accepté (paramètre facultatif).
nombre_sur() {
	[ -n "$2" ] || return 0
	case $2 in *[!0-9]*) echec "$1 : nombre attendu" ;; esac
	[ "${#2}" -le 12 ] && [ "$2" -ge "$3" ] && [ "$2" -le "$4" ] || echec "$1 : hors de $3 à $4"
	printf '%s\n' "$2"
}

# cmd LIGNE [DÉLAI] [AFFICHAGE] : envoie une commande, rend la sortie jusqu'à
# l'invite. Avec AFFICHAGE (ligne qui contient un secret, masqué), la ligne
# part par relais_envoyer_secret et seul AFFICHAGE apparaît dans les messages.
cmd() {
	if [ -n "${3:-}" ]; then
		relais_envoyer_secret "$1"
	else
		relais_envoyer "$1"
	fi
	relais_attendre_invite '[>#] *$' "${2:-60}" || echec "pas de réponse de l'équipement à « ${3:-$1} »"
}

# conf LIGNE : ligne de configuration, refusée → échec.
conf() {
	_s=$(cmd "$1")
	case $_s in
	*"% Invalid input"* | *"% Incomplete command"* | *"% Ambiguous command"*) echec "commande refusée par l'équipement : $1" ;;
	esac
}

# conf_secret LIGNE AFFICHAGE : comme conf, pour une ligne qui contient un
# secret ; la sortie (écho compris) est jetée, seul AFFICHAGE est montré.
conf_secret() {
	_s=$(cmd "$1" 60 "$2")
	case $_s in
	*"% Invalid input"* | *"% Incomplete command"* | *"% Ambiguous command"*) echec "commande refusée par l'équipement : $2" ;;
	esac
}

# dialogue LIGNE [OUI_NON] [DÉLAI] : envoie une commande et répond aux
# questions d'IOS (Entrée pour « […]? » et « [confirm] », jamais pour un
# effacement ; OUI_NON pour « [yes/no] »), jusqu'à l'invite.
dialogue() {
	relais_envoyer "$1"
	_tout=
	while :; do
		_m=$(relais_attendre_invite '(\]\?|\[confirm\]|\[yes/no\]:?|[>#]) *$' "${3:-120}") ||
			echec "pas de réponse de l'équipement à « $1 »"
		_tout="$_tout$_m
"
		_der=$(printf '%s\n' "$_m" | awk 'NF {l = $0} END {print l}')
		case $_der in
		*[Ee]rase*) relais_envoyer n ;;
		*'[yes/no]'*)
			[ -n "${2:-}" ] || echec "question inattendue : $_der"
			relais_envoyer "$2"
			;;
		*'[confirm]'* | *']?'*) relais_envoyer "" ;;
		*) break ;;
		esac
	done
	printf '%s' "$_tout"
}

# enregistrer : write memory si la case est cochée ; rend le compte rendu.
# Appel : msg=$(enregistrer) puis ok N "$msg".
enregistrer() {
	if vrai "${RELAIS_PARAM_ENREGISTRER:-}"; then
		_s=$(cmd "write memory" 120)
		case $_s in *"[OK]"*) ;; *) echec "write memory non confirmé" ;; esac
		echo "enregistré"
	else
		echo "non enregistré (write memory à faire)"
	fi
}

# 1. Paramètres
utilisateur=$(texte_sur "utilisateur SNMPv3" "${RELAIS_PARAM_SNMP_UTILISATEUR:-}" 32 nom)
groupe=$(texte_sur "groupe SNMPv3" "${RELAIS_PARAM_SNMP_GROUPE:-RELAIS-RO}" 32 nom)
auth=$(texte_sur "clé d'authentification SNMPv3" "${RELAIS_PARAM_SNMP_AUTH:-}" 64 secret)
priv=$(texte_sur "clé de chiffrement SNMPv3" "${RELAIS_PARAM_SNMP_PRIV:-}" 64 secret)
station=$(texte_sur "station de supervision" "${RELAIS_PARAM_SNMP_STATION:-}" 15 ip)
syslog=$(texte_sur "serveur syslog" "${RELAIS_PARAM_SYSLOG:-}" 15 ip)
ntp=$(texte_sur "serveur NTP" "${RELAIS_PARAM_NTP:-}" 15 ip)
fuseau=${RELAIS_PARAM_FUSEAU:-CET-CEST}
[ -n "$utilisateur" ] || echec "utilisateur SNMPv3 absent"
longueurs="${#auth} ${#priv}"
for l in $longueurs; do
	[ "$l" -ge 8 ] || echec "les clés SNMPv3 doivent faire 8 caractères au moins"
done
case $fuseau in UTC | CET-CEST | WET-WEST) ;; *) echec "fuseau inconnu : $fuseau" ;; esac
ok 1 "utilisateur $utilisateur, groupe $groupe"

# 2. SNMPv3
relais_connect acces || echec "connexion à l'équipement impossible ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
conf "configure terminal"
acces=
if [ -n "$station" ]; then
	conf "ip access-list standard RELAIS-SNMP"
	conf "permit host $station"
	conf "exit"
	acces=" access RELAIS-SNMP"
fi
conf "snmp-server view RELAIS-VUE iso included"
conf "snmp-server group $groupe v3 priv read RELAIS-VUE$acces"
conf_secret "snmp-server user $utilisateur $groupe v3 auth sha $auth priv aes 128 $priv" \
	"snmp-server user $utilisateur $groupe v3 auth sha ●●●● priv aes 128 ●●●●"
ok 2 "lecture seule${station:+, depuis $station}"

# 3. Journaux
conf "service timestamps log datetime msec localtime show-timezone"
conf "service timestamps debug datetime msec localtime show-timezone"
if [ -n "$syslog" ]; then
	conf "logging host $syslog"
	conf "logging trap informational"
fi
ok 3 "${syslog:+syslog vers $syslog}"

# 4. Heure
case $fuseau in
UTC) conf "clock timezone UTC 0 0" ;;
CET-CEST)
	conf "clock timezone CET 1 0"
	conf "clock summer-time CEST recurring last Sun Mar 2:00 last Sun Oct 3:00"
	;;
WET-WEST)
	conf "clock timezone WET 0 0"
	conf "clock summer-time WEST recurring last Sun Mar 1:00 last Sun Oct 2:00"
	;;
esac
[ -z "$ntp" ] || conf "ntp server $ntp"
conf "end"
ok 4 "$fuseau${ntp:+, NTP $ntp}"

# 5
msg=$(enregistrer)
ok 5 "$msg"
