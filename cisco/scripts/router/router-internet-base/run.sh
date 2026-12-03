#!/bin/sh
# Routeur — accès Internet de base (Cisco IOS / IOS-XE) : WAN, LAN, NAT
# overload, DHCP, DNS, administration limitée au LAN.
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

# ports LISTE : valeurs séparées par des virgules, une par ligne, vérifiées.
ports() {
	case $1 in *[!A-Za-z0-9/.:,-]*) echec "liste de ports invalide" ;; esac
	printf '%s\n' "$1" | tr ',' '\n' | while read -r _p; do
		[ -n "$_p" ] || continue
		case $_p in *[!A-Za-z0-9/.:-]*) echec "nom de port invalide" ;; esac
		[ "${#_p}" -le 48 ] || echec "nom de port trop long"
		echo "$_p"
	done
}

# reseau IP MASQUE : « réseau masque_inverse », ou rien si le masque n'est
# pas contigu.
reseau() {
	printf '%s %s\n' "$1" "$2" | awk '{
		split($1, a, "."); split($2, m, ".")
		v = 0; for (i = 1; i <= 4; i++) v = v * 256 + m[i]
		inv = 4294967295 - v
		x = inv + 1; while (x > 1 && x % 2 == 0) x /= 2
		if (x != 1) exit 1
		r = ""; w = ""
		for (i = 1; i <= 4; i++) {
			n = 0; b = a[i]; c = m[i]
			for (k = 128; k >= 1; k /= 2) { if (b >= k && c >= k) n += k; if (b >= k) b -= k; if (c >= k) c -= k }
			r = r (i > 1 ? "." : "") n; w = w (i > 1 ? "." : "") (255 - m[i])
		}
		print r, w
	}'
}

# 1. Paramètres
wan=$(ports "${RELAIS_PARAM_WAN:-}")
lan=$(ports "${RELAIS_PARAM_LAN:-}")
mode=${RELAIS_PARAM_WAN_MODE:-dhcp}
wan_ip=$(texte_sur "adresse WAN" "${RELAIS_PARAM_WAN_IP:-}" 15 ip)
wan_masque=$(texte_sur "masque WAN" "${RELAIS_PARAM_WAN_MASQUE:-}" 15 ip)
passerelle=$(texte_sur passerelle "${RELAIS_PARAM_PASSERELLE:-}" 15 ip)
lan_ip=$(texte_sur "adresse LAN" "${RELAIS_PARAM_LAN_IP:-}" 15 ip)
lan_masque=$(texte_sur "masque LAN" "${RELAIS_PARAM_LAN_MASQUE:-255.255.255.0}" 15 ip)
dns1=$(texte_sur "serveur DNS" "${RELAIS_PARAM_DNS1:-}" 15 ip)
dns2=$(texte_sur "serveur DNS secondaire" "${RELAIS_PARAM_DNS2:-}" 15 ip)
domaine=$(texte_sur domaine "${RELAIS_PARAM_DOMAINE:-}" 64 nom)
[ -n "$wan" ] && [ -n "$lan" ] || echec "interfaces WAN et LAN à choisir"
[ "$wan" != "$lan" ] || echec "WAN et LAN sur la même interface"
[ -n "$lan_ip" ] || echec "adresse LAN absente"
[ -n "$dns1" ] || echec "serveur DNS absent"
case $mode in
dhcp) ;;
fixe) [ -n "$wan_ip" ] && [ -n "$wan_masque" ] && [ -n "$passerelle" ] || echec "WAN fixe : adresse, masque et passerelle obligatoires" ;;
*) echec "mode WAN inconnu : $mode" ;;
esac
if [ "$mode" = fixe ]; then
	reseau "$wan_ip" "$wan_masque" >/dev/null || echec "masque WAN invalide : $wan_masque"
fi
lan_reseau=$(reseau "$lan_ip" "$lan_masque") || echec "masque LAN invalide : $lan_masque"
net=${lan_reseau% *}
inverse=${lan_reseau#* }
vrai "${RELAIS_PARAM_CONFIRMER:-}" || echec "confirmation absente : les adresses des interfaces vont changer"
dns="$dns1${dns2:+ $dns2}"
ok 1 "LAN $net/$lan_masque, WAN en $mode"

# 2. Interfaces
relais_connect acces || echec "connexion à l'équipement impossible ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
conf "configure terminal"
conf "interface $wan"
conf "description WAN"
if [ "$mode" = dhcp ]; then
	conf "ip address dhcp"
else
	conf "ip address $wan_ip $wan_masque"
fi
conf "ip nat outside"
conf "no shutdown"
conf "exit"
conf "interface $lan"
conf "description LAN"
conf "ip address $lan_ip $lan_masque"
conf "ip nat inside"
conf "no shutdown"
conf "exit"
[ "$mode" = dhcp ] || conf "ip route 0.0.0.0 0.0.0.0 $passerelle"
ok 2 "WAN $wan, LAN $lan"

# 3. NAT
conf "ip access-list standard RELAIS-NAT"
conf "permit $net $inverse"
conf "exit"
conf "ip nat inside source list RELAIS-NAT interface $wan overload"
ok 3

# 4. DHCP et DNS
if vrai "${RELAIS_PARAM_DHCP:-true}"; then
	conf "ip dhcp excluded-address $lan_ip"
	conf "ip dhcp pool RELAIS-LAN"
	conf "network $net $lan_masque"
	conf "default-router $lan_ip"
	conf "dns-server $dns"
	[ -z "$domaine" ] || conf "domain-name $domaine"
	conf "exit"
fi
conf "ip name-server $dns"
ok 4 "DNS $dns"

# 5. Administration depuis le LAN seulement
conf "ip access-list standard RELAIS-GESTION"
conf "permit $net $inverse"
conf "exit"
conf "line vty 0 15"
conf "access-class RELAIS-GESTION in"
conf "exit"
conf "no ip http server"
conf "no ip http secure-server"
conf "end"
ok 5 "SSH et telnet depuis $net seulement"

# 6
msg=$(enregistrer)
ok 6 "$msg"
