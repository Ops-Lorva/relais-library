#!/bin/sh
# Pousser une image IOS (Cisco IOS / IOS-XE en mode BUNDLE) : copie depuis le
# boîtier, verify /md5, boot system, write memory, reload sur demande.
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

# prefixe NOM : famille d'une image (c2960x, isr4300, cat4500e…).
prefixe() { printf '%s\n' "${1##*/}" | sed 's/[-.].*//' | tr 'A-Z' 'a-z'; }

# 1. Paramètres
image=$(texte_sur "nom de l'image" "${RELAIS_PARAM_IMAGE:-}" 128 nom)
md5=$(texte_sur "empreinte MD5" "${RELAIS_PARAM_IMAGE_MD5:-}" 32 hex)
taille=$(nombre_sur taille "${RELAIS_PARAM_IMAGE_TAILLE:-}" 1 999999999999)
protocole=${RELAIS_PARAM_PROTOCOLE:-http}
[ -n "$image" ] || echec "aucune image choisie"
[ "${#md5}" -eq 32 ] || echec "empreinte MD5 de l'image absente : impossible de vérifier la copie"
case $taille in '' | *[!0-9]*) echec "taille de l'image inconnue" ;; esac
case $protocole in tftp | http) ;; *) echec "protocole inconnu : $protocole" ;; esac
ok 1 "$image ($taille octets)"

# 2. Équipement : image en service, mode, pile, redondance, plateforme
relais_connect acces || echec "connexion à l'équipement impossible ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
version=$(cmd "show version")
actuelle=$(printf '%s\n' "$version" | sed -n 's/^System image file is "\([^"]*\)".*/\1/p' | head -n1)
[ -n "$actuelle" ] || echec "image en service introuvable dans show version"
case $actuelle in
*packages.conf | *.conf)
	echec "équipement en mode INSTALL ($actuelle) : utiliser cisco/iosxe/pousser-ios-install"
	;;
esac
if printf '%s\n' "$version" | grep -Eq '(Installation mode is INSTALL|[[:space:]]INSTALL[[:space:]]*$)'; then
	echec "équipement en mode INSTALL : utiliser cisco/iosxe/pousser-ios-install"
fi
membres=$(printf '%s\n' "$version" | awk '
	/^Switch +Ports +Model/ { t = 1; next }
	t && /^\*? *[0-9]+ +[0-9]+ +[A-Za-z]/ { n++ }
	END { print n + 0 }')
catalyst=non
[ "$membres" -eq 0 ] || catalyst=oui
[ "$membres" -le 1 ] || echec "pile de $membres switchs : la copie sur chaque membre n'est pas gérée ici (archive download-sw, ou mode INSTALL)"
redondance=$(cmd "show redundancy states" | grep -i 'peer state' || true)
case $redondance in
'' | *DISABLED*) ;;
*) echec "double superviseur détecté ($redondance) : mise à jour non gérée par ce script" ;;
esac
fs=${actuelle%%:*}:
nom_actuel=${actuelle##*[:/]}
[ "$image" != "$nom_actuel" ] || echec "$image est déjà l'image en service : rien à faire"
if [ "$(prefixe "$image")" != "$(prefixe "$nom_actuel")" ] && ! vrai "${RELAIS_PARAM_FORCER_PLATEFORME:-}"; then
	echec "l'image $image ($(prefixe "$image")) ne semble pas faite pour cet équipement ($(prefixe "$nom_actuel")) : cocher le forçage si c'est voulu"
fi
ok 2 "image en service $actuelle"

# 3. Place en flash
liste=$(cmd "dir $fs")
libre=$(printf '%s\n' "$liste" | sed -n 's/.*(\([0-9][0-9]*\) bytes free).*/\1/p' | tail -n1)
[ -n "$libre" ] || echec "place libre illisible dans dir $fs"
present=non
if printf '%s\n' "$liste" | awk -v n="$image" '$NF == n {t = 1} END {exit !t}'; then
	present=oui
	ok 3 "$image déjà présente dans $fs, vérification de l'empreinte"
elif [ "$libre" -lt "$taille" ]; then
	echec "place insuffisante dans $fs : $libre octets libres, $taille nécessaires (voir nettoyage-flash)"
else
	ok 3 "$libre octets libres dans $fs"
fi

# 4. Sauvegarde de la config sur le boîtier
ip=$(adresse_boitier)
hote=$(cmd "show running-config | include ^hostname" | awk '$1 == "hostname" {print $2; exit}')
hote=${hote:-equipement}
copie="$hote-$(date +%Y%m%d-%H%M)-avant-ios.cfg"
sortie=$(dialogue "copy running-config tftp://$ip/$copie")
case $sortie in
*"bytes copied"*) ;;
*) echec "sauvegarde de la config impossible, rien n'a été modifié : $(printf '%s\n' "$sortie" | grep -m1 '%' || echo 'pas de confirmation de copie')" ;;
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
*"%Error"* | *"Computed signature"*) echec "empreinte MD5 différente de la bibliothèque : image corrompue, démarrage non modifié" ;;
*Verified*) ;;
*) echec "empreinte MD5 non confirmée par l'équipement, démarrage non modifié" ;;
esac
ok 5 "$fs$image, MD5 $md5"

# 6. boot system : nouvelle image en premier, ancienne en second
conf "configure terminal"
conf "no boot system"
if [ "$catalyst" = oui ]; then
	conf "boot system $fs$image;$actuelle"
else
	conf "boot system $fs$image"
	conf "boot system $actuelle"
fi
conf "end"
sortie=$(cmd "write memory" 120)
case $sortie in *"[OK]"*) ;; *) echec "write memory non confirmé : vérifier boot system avant tout redémarrage" ;; esac
ok 6 "démarrage sur $fs$image, secours $actuelle"

# 7. Redémarrage
if vrai "${RELAIS_PARAM_RECHARGER:-}"; then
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
	ok 7 "redémarrage lancé : l'équipement revient dans quelques minutes sur $image"
else
	ok 7 "pas de redémarrage : reload à faire à la main pour passer sur $image"
fi
