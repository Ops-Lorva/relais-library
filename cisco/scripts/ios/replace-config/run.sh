#!/bin/sh
# Remplacer la configuration (Cisco IOS / IOS-XE) : configure replace avec
# retour arrière automatique, puis configure confirm.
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

# adresse_boitier : adresse du boîtier vue de l'équipement.
adresse_boitier() {
	_ip=$(texte_sur "adresse du boîtier" "${RELAIS_PARAM_IP_BOITIER:-}" 15 ip)
	if [ -n "$_ip" ]; then
		echo "$_ip"
		return
	fi
	case $RELAIS_CONNEXION in
	console:*)
		_ip=$(cmd "show ip interface brief" |
			awk '$2 ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ && $5 == "up" && $6 == "up" {print $2; exit}')
		[ -n "$_ip" ] || echec "aucune adresse IP active sur l'équipement : copie TFTP/HTTP impossible depuis le boîtier"
		relais_ip_vers "$_ip"
		;;
	*) relais_ip_vers "${RELAIS_CONNEXION#*:}" ;;
	esac
}

# 1. Paramètres
fichier=$(texte_sur "nom du fichier" "${RELAIS_PARAM_CONFIG:-}" 128 nom)
protocole=${RELAIS_PARAM_PROTOCOLE:-tftp}
delai=$(nombre_sur délai "${RELAIS_PARAM_DELAI:-5}" 1 120)
[ -n "$fichier" ] || echec "aucun fichier de configuration choisi"
vrai "${RELAIS_PARAM_CONFIRMER:-}" || echec "confirmation absente : cochez la case de confirmation pour remplacer la configuration"
case $protocole in tftp | http) ;; *) echec "protocole inconnu : $protocole" ;; esac
case $delai in '' | *[!0-9]*) echec "délai invalide : $delai" ;; esac
ok 1 "$fichier, retour arrière après $delai min"

# 2. Équipement
relais_connect acces || echec "connexion à l'équipement impossible ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
ip=$(adresse_boitier)
hote=$(cmd "show running-config | include ^hostname" | awk '$1 == "hostname" {print $2; exit}')
hote=${hote:-equipement}
ok 2 "$hote"

# 3. Archive (exigée par « time ») et sauvegarde sur le boîtier
if cmd "show running-config | include ^archive|^ path " | grep -q '^ path '; then
	archive="archive existante"
else
	conf "configure terminal"
	conf "archive"
	conf "path flash:relais-archive"
	conf "end"
	archive="archive ajoutée (flash:relais-archive)"
fi
copie="$hote-$(date +%Y%m%d-%H%M)-avant-remplacement.cfg"
sortie=$(dialogue "copy running-config tftp://$ip/$copie")
case $sortie in
*"bytes copied"*) ;;
*) echec "sauvegarde de la config impossible, rien n'a été modifié" ;;
esac
ok 3 "$archive, sauvegarde $copie"

# 4. Remplacement
case $protocole in
tftp) url="tftp://$ip/$fichier" ;;
http) url="http://$ip:8069/$fichier" ;;
esac
sortie=$(cmd "configure replace $url force time $delai" 900)
printf '%s\n' "$sortie"
case $sortie in
*"Rollback Done"*) ;;
*) echec "remplacement échoué, ancienne configuration conservée : $(printf '%s\n' "$sortie" | grep -m1 -e '%Error' -e 'aborted' || echo 'pas de « Rollback Done »')" ;;
esac
ok 4 "configuration remplacée"

# 5. Confirmation (la session répond encore : l'accès n'est pas perdu)
cmd "configure confirm" >/dev/null
if vrai "${RELAIS_PARAM_ENREGISTRER:-}"; then
	sortie=$(cmd "write memory" 120)
	case $sortie in *"[OK]"*) ;; *) echec "write memory non confirmé" ;; esac
	ok 5 "confirmé et enregistré"
else
	ok 5 "confirmé, non enregistré"
fi
