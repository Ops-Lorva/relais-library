#!/bin/sh
# Pousser une configuration (Cisco IOS / IOS-XE) : copy tftp:|http: depuis le
# boîtier vers startup-config ou running-config.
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
cible=${RELAIS_PARAM_CIBLE:-startup-config}
protocole=${RELAIS_PARAM_PROTOCOLE:-tftp}
taille=$(nombre_sur taille "${RELAIS_PARAM_CONFIG_TAILLE:-}" 0 999999999999)
[ -n "$fichier" ] || echec "aucun fichier de configuration choisi"
vrai "${RELAIS_PARAM_CONFIRMER:-}" || echec "confirmation absente : cochez la case de confirmation pour envoyer la configuration"
case $cible in startup-config | running-config) ;; *) echec "destination inconnue : $cible" ;; esac
case $protocole in tftp | http) ;; *) echec "protocole inconnu : $protocole" ;; esac
if [ "$cible" = running-config ] && vrai "${RELAIS_PARAM_RECHARGER:-}"; then
	echec "redémarrer après une fusion dans la running-config perdrait la configuration : enregistrer, ou viser la startup-config"
fi
ok 1 "$fichier vers $cible en $protocole"

# 2. Équipement
relais_connect acces || echec "connexion à l'équipement impossible ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
ip=$(adresse_boitier)
hote=$(cmd "show running-config | include ^hostname" | awk '$1 == "hostname" {print $2; exit}')
hote=${hote:-equipement}
ok 2 "$hote, boîtier joint en $ip"

# 3. Sauvegarde de la config que l'on va modifier, sur le boîtier (TFTP)
copie="$hote-$(date +%Y%m%d-%H%M)-${cible%-config}.cfg"
sortie=$(dialogue "copy $cible tftp://$ip/$copie")
case $sortie in
*"bytes copied"*) ;;
*) echec "sauvegarde de la $cible impossible, rien n'a été envoyé : $(printf '%s\n' "$sortie" | grep -m1 '%' || echo 'pas de confirmation de copie')" ;;
esac
ok 3 "$copie"

# 4. Copie
case $protocole in
tftp) url="tftp://$ip/$fichier" ;;
http) url="http://$ip:8069/$fichier" ;;
esac
sortie=$(dialogue "copy $url $cible" "" 600)
printf '%s\n' "$sortie"
erreur=$(printf '%s\n' "$sortie" | grep -m1 '^%Error' || true)
[ -z "$erreur" ] || echec "copie refusée : $erreur"
refus=$(printf '%s\n' "$sortie" | grep -c -e '% Invalid input' -e '% Incomplete command' -e '% Ambiguous command' || true)
if [ "$refus" -gt 0 ]; then
	echec "fusion faite en partie : $refus ligne(s) refusée(s) par l'équipement, rien n'est enregistré (voir la sortie)"
fi
copies=$(printf '%s\n' "$sortie" | sed -n 's/^\([0-9][0-9]*\) bytes copied.*/\1/p' | head -n1)
case $sortie in *"bytes copied"* | *"[OK"*) ;; *) echec "copie non confirmée par l'équipement" ;; esac
if [ -n "$taille" ] && [ -n "$copies" ] && [ "$copies" != "$taille" ]; then
	echec "copie incomplète : $copies octets reçus, $taille attendus"
fi
if [ "$cible" = running-config ]; then
	ok 4 "fusion dans la running-config ($copies octets) : les lignes absentes du fichier restent en place"
else
	ok 4 "startup-config remplacée ($copies octets)"
fi

# 5. Enregistrement ou redémarrage
if [ "$cible" = running-config ]; then
	if vrai "${RELAIS_PARAM_ENREGISTRER:-}"; then
		sortie=$(cmd "write memory" 120)
		case $sortie in *"[OK]"*) ;; *) echec "write memory non confirmé" ;; esac
		ok 5 "configuration enregistrée"
	else
		ok 5 "non enregistrée : la running-config sera perdue au prochain redémarrage"
	fi
elif vrai "${RELAIS_PARAM_RECHARGER:-}"; then
	# « Save? » : non, sinon la running-config écraserait la startup-config poussée.
	relais_envoyer "reload"
	while :; do
		_m=$(relais_attendre_invite '(\[yes/no\]:?|\[confirm\]|[>#]) *$' 60) || echec "pas de demande de confirmation du redémarrage"
		case $_m in
		*'[yes/no]'*) relais_envoyer "no" ;;
		*'[confirm]'*)
			relais_envoyer ""
			break
			;;
		*) echec "redémarrage refusé par l'équipement" ;;
		esac
	done
	ok 5 "redémarrage lancé sur la nouvelle startup-config"
else
	ok 5 "pas de redémarrage : la startup-config sera prise au prochain démarrage"
fi
