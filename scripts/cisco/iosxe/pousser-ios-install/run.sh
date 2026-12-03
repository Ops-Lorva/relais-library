#!/bin/sh
# Mettre à jour en mode INSTALL (Catalyst 9000, IOS-XE) : copie, verify /md5,
# install add … activate commit, retour, versions par membre.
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

# installer COMMANDE RÉPONSE : commande install, répond RÉPONSE (y ou n) à
# « [y/n] », rend la sortie jusqu'à SUCCESS, FAILED ou l'invite.
installer() {
	relais_envoyer "$1"
	_tout=
	while :; do
		_m=$(relais_attendre_invite '(\[y/n\]|SUCCESS: install_[a-z_]+.*|FAILED: .*|[>#]) *$' 5400) ||
			echec "pas de fin de « $1 »"
		_tout="$_tout$_m
"
		_der=$(printf '%s\n' "$_m" | awk 'NF {l = $0} END {print l}')
		case $_der in
		*'[y/n]'*) relais_envoyer "$2" ;;
		*) break ;;
		esac
	done
	printf '%s' "$_tout"
}

# retour : après un redémarrage, se reconnecte dès que l'équipement répond.
retour() {
	_i=0
	while :; do
		sleep "${RETOUR_PAUSE:-30}"
		if relais_connect acces 2>/dev/null; then break; fi
		_i=$((_i + 1))
		[ "$_i" -lt "${RETOUR_ESSAIS:-60}" ] || echec "l'équipement n'est pas revenu après le redémarrage : vérifier en console"
	done
	cmd "terminal length 0" >/dev/null
}

# membres VERSION_SHOW : « numéro version » de chaque membre (tableau de
# show version), ou « 1 version » sans tableau.
membres() {
	printf '%s\n' "$1" | awk '
		/^Switch +Ports +Model/ { t = 1; next }
		t && /^\*? *[0-9]+ +[0-9]+ +[A-Za-z]/ { sub(/^\*/, ""); print $1, $4; n++ }
		/^Cisco IOS XE Software, Version/ { v = $NF }
		END { if (!n && v != "") print 1, v }'
}

# 1. Paramètres
image=$(texte_sur "nom de l'image" "${RELAIS_PARAM_IMAGE:-}" 128 nom)
md5=$(texte_sur "empreinte MD5" "${RELAIS_PARAM_IMAGE_MD5:-}" 32 hex)
taille=$(nombre_sur taille "${RELAIS_PARAM_IMAGE_TAILLE:-}" 1 999999999999)
protocole=${RELAIS_PARAM_PROTOCOLE:-http}
[ -n "$image" ] || echec "aucune image choisie"
[ "${#md5}" -eq 32 ] || echec "empreinte MD5 de l'image absente : impossible de vérifier la copie"
[ -n "$taille" ] || echec "taille de l'image inconnue"
case $protocole in tftp | http) ;; *) echec "protocole inconnu : $protocole" ;; esac
vrai "${RELAIS_PARAM_CONFIRMER:-}" || echec "confirmation absente : toute la pile va redémarrer"
cible=$(printf '%s\n' "$image" | sed -n 's/^[A-Za-z0-9_-]*\.\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*[a-z]*\)\..*/\1/p')
[ -n "$cible" ] || echec "version introuvable dans le nom de l'image (attendu : cat9k_iosxe.17.09.05.SPA.bin)"
ok 1 "$image, version $cible"

# 2. Mode INSTALL et plateforme
relais_connect acces || echec "connexion à l'équipement impossible ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
version=$(cmd "show version")
actuelle=$(printf '%s\n' "$version" | sed -n 's/^System image file is "\([^"]*\)".*/\1/p' | head -n1)
case $actuelle in
*packages.conf) ;;
*) echec "équipement en mode BUNDLE ($actuelle) : convertir d'abord (cisco/iosxe/bundle-vers-install) ou utiliser cisco/ios/pousser-ios" ;;
esac
fs=${actuelle%%:*}:
logiciel=$(printf '%s\n' "$version" | sed -n 's/.*(\(CAT[0-9A-Z_-]*\)).*/\1/p' | head -n1 | tr 'A-Z' 'a-z')
famille=${image%%.*}
if [ -n "$logiciel" ]; then
	case $logiciel in
	"$famille"*) ;;
	*) echec "l'image $famille ne correspond pas au logiciel en service ($logiciel)" ;;
	esac
else
	echo "Plateforme non vérifiée (logiciel non reconnu dans show version)."
fi
avant=$(membres "$version")
ok 2 "$(printf '%s\n' "$avant" | grep -c . || true) membre(s), $fs"

# 3. Place en flash : image + paquets
liste=$(cmd "dir $fs")
libre=$(printf '%s\n' "$liste" | sed -n 's/.*(\([0-9][0-9]*\) bytes free).*/\1/p' | tail -n1)
[ -n "$libre" ] || echec "place libre illisible dans dir $fs"
present=non
if printf '%s\n' "$liste" | awk -v n="$image" '$NF == n {t = 1} END {exit !t}'; then
	present=oui
	besoin=$taille
else
	besoin=$((taille * 2))
fi
[ "$libre" -ge "$besoin" ] || echec "place insuffisante dans $fs : $libre octets libres, $besoin nécessaires (voir nettoyage-install)"
ok 3 "$libre octets libres"

# 4. Sauvegarde de la config sur le boîtier
ip=$(adresse_boitier)
hote=$(cmd "show running-config | include ^hostname" | awk '$1 == "hostname" {print $2; exit}')
hote=${hote:-equipement}
copie="$hote-$(date +%Y%m%d-%H%M)-avant-ios.cfg"
sortie=$(dialogue "copy running-config tftp://$ip/$copie")
case $sortie in
*"bytes copied"*) ;;
*) echec "sauvegarde de la config impossible, rien n'a été modifié" ;;
esac
ok 4 "$copie"

# 5. Copie et empreinte
if [ "$present" = non ]; then
	case $protocole in
	tftp) url="tftp://$ip/$image" ;;
	http) url="http://$ip:8069/$image" ;;
	esac
	sortie=$(dialogue "copy $url $fs$image" "" 5400)
	erreur=$(printf '%s\n' "$sortie" | grep -m1 '%Error' || true)
	[ -z "$erreur" ] || echec "copie refusée : $erreur"
	case $sortie in *"bytes copied"*) ;; *) echec "copie non confirmée par l'équipement" ;; esac
fi
sortie=$(cmd "verify /md5 $fs$image $md5" 1800)
case $sortie in
*"%Error"* | *"Computed signature"*) echec "empreinte MD5 différente de la bibliothèque : image corrompue, rien n'est installé" ;;
*Verified*) ;;
*) echec "empreinte MD5 non confirmée par l'équipement, rien n'est installé" ;;
esac
ok 5 "$fs$image, MD5 $md5"

# 6. Installation (la pile redémarre seule à la fin)
sortie=$(installer "install add file $fs$image activate commit" y)
printf '%s\n' "$sortie"
echoue=$(printf '%s\n' "$sortie" | grep -m1 'FAILED' || true)
[ -z "$echoue" ] || echec "installation refusée : $echoue"
case $sortie in *"SUCCESS: install_add_activate_commit"*) ;; *) echec "installation non confirmée (pas de SUCCESS)" ;; esac
ok 6 "install add activate commit réussi"

# 7. Retour
retour
ok 7

# 8. Versions
apres=$(membres "$(cmd "show version")")
[ -n "$apres" ] || echec "versions illisibles après le redémarrage"
n=0
while read -r num ver; do
	[ -n "$num" ] || continue
	[ "$ver" = "$cible" ] || echec "membre $num en $ver, $cible attendue : vérifier show install summary"
	n=$((n + 1))
done <<FIN
$apres
FIN
ok 8 "$n membre(s) en $cible"
