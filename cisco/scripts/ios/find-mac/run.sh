#!/bin/sh
# Trouver une adresse MAC (Catalyst IOS / IOS-XE) : table MAC puis voisins
# CDP, de switch en switch, en lecture seule.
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

# 1. Adresse
mac=$(texte_sur "adresse MAC" "${RELAIS_PARAM_MAC:-}" 17 mac)
sauts=$(nombre_sur "nombre de sauts" "${RELAIS_PARAM_SAUTS_MAX:-6}" 1 20)
hexa=$(printf '%s' "$mac" | tr -d ':.-' | tr 'A-F' 'a-f')
[ "${#hexa}" -eq 12 ] || echec "adresse MAC invalide : 12 chiffres hexadécimaux attendus"
mac=$(printf '%s\n' "$hexa" | sed 's/^\(....\)\(....\)\(....\)$/\1.\2.\3/')
ok 1 "$mac"

# 2
relais_connect acces || echec "connexion à l'équipement impossible ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
ok 2 "$RELAIS_CONNEXION"

# 3. De proche en proche
n=1
while :; do
	ici=${RELAIS_CONNEXION#*:}
	table=$(cmd "show mac address-table address $mac")
	case $table in *"% Invalid input"*) table=$(cmd "show mac-address-table address $mac") ;; esac
	ligne=$(printf '%s\n' "$table" | awk -v m="$mac" 'tolower($0) ~ m {print; exit}')
	[ -n "$ligne" ] || echec "adresse $mac introuvable dans la table MAC de $ici"
	port=$(printf '%s\n' "$ligne" | awk '{print $NF}')
	vlan=$(printf '%s\n' "$ligne" | awk '{for (i = 1; i <= NF; i++) if ($i ~ /^[0-9]+$/) {print $i; exit}}')
	[ "$port" != CPU ] || {
		ok 3 "$mac est l'adresse de $ici lui-même"
		exit 0
	}
	port=$(ports "$port")
	echo "$ici : $mac, VLAN $vlan, port $port"
	lien=$port
	case $port in
	Po* | Port-channel*)
		membre=$(cmd "show interfaces $port | include Members in this channel" |
			sed -n 's/.*Members in this channel: *//p' | awk '{print $1}')
		[ -z "$membre" ] || lien=$(ports "$membre")
		;;
	esac
	voisin=$(cmd "show cdp neighbors $lien detail")
	nom=$(printf '%s\n' "$voisin" | sed -n 's/^Device ID: *//p' | head -n1 | tr -cd 'A-Za-z0-9._()-')
	ipv=$(printf '%s\n' "$voisin" | sed -n 's/^ *IP address: *//p' | head -n1 | tr -cd '0-9.')
	if ! printf '%s\n' "$voisin" | grep -q 'Capabilities:.*Switch'; then
		if [ -n "$nom" ]; then
			ok 3 "$mac sur $ici, port $port (derrière $nom)"
		else
			ok 3 "$mac sur $ici, port $port"
		fi
		exit 0
	fi
	[ -n "$ipv" ] || echec "$port mène au switch $nom, sans adresse CDP : continuer à la main sur $nom"
	[ "$n" -lt "$sauts" ] || echec "plus de $sauts switchs traversés : dernier port vu $ici $port"
	echo "$port mène au switch $nom ($ipv) : suite là-bas"
	RELAIS_CONNEXION=ssh:$ipv
	export RELAIS_CONNEXION
	relais_connect acces || echec "$nom ($ipv) injoignable depuis le boîtier : continuer à la main sur $nom"
	cmd "terminal length 0" >/dev/null
	n=$((n + 1))
done
