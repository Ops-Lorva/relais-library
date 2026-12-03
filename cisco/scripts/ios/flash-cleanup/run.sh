#!/bin/sh
# Nettoyer la flash (Cisco IOS / IOS-XE en BUNDLE) : images inactives,
# suppression sur confirmation. « run.sh --lister fichiers » liste les candidates.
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

# inactifs : « type nom taille » (type f ou d) des images supprimables.
# Fixe aussi fs (système de fichiers de l'image en service).
inactifs() {
	_v=$(cmd "show version")
	_img=$(printf '%s\n' "$_v" | sed -n 's/^System image file is "\([^"]*\)".*/\1/p' | head -n1)
	[ -n "$_img" ] || echec "image en service introuvable dans show version"
	case $_img in *.conf) echec "équipement en mode INSTALL ($_img) : utiliser cisco/iosxe/nettoyage-install" ;; esac
	fs=${_img%%:*}:
	_boot=$(cmd "show running-config | include ^boot system")
	_sboot=$(cmd "show boot" | grep -i '^BOOT' || true)
	PROTEGES=$(printf '%s\n%s\n%s\n' "$_img" "$_boot" "$_sboot" | tr ';:/ ,' '\n\n\n\n\n')
	export PROTEGES
	cmd "dir $fs" | awk '
		BEGIN { n = split(ENVIRON["PROTEGES"], a, "\n"); for (i = 1; i <= n; i++) if (a[i] != "") p[a[i]] = 1 }
		$1 ~ /^[0-9]+$/ && NF >= 4 {
			nom = $NF
			if (nom in p) next
			if ($2 ~ /^d/) { if (nom ~ /(-mz\.|universalk9|lanbase|ipbase|ipservices)/) print "d", nom, $3 }
			else if (nom ~ /\.(bin|tar|pkg)$/) print "f", nom, $3
		}'
}

if [ "${1:-}" = "--lister" ]; then
	[ "${2:-}" = fichiers ] || echec "liste inconnue : ${2:-}"
	relais_connect acces || echec "connexion à l'équipement impossible ($RELAIS_CONNEXION)"
	cmd "terminal length 0" >/dev/null
	inactifs | while read -r t f o; do
		printf '{"valeur":"%s","libelle":"%s (%s octets)"}\n' "$f" "$f" "$o"
	done
	exit 0
fi

choisis=$(ports "${RELAIS_PARAM_FICHIERS:-}")
[ -n "$choisis" ] || echec "aucun fichier choisi"

# 1
relais_connect acces || echec "connexion à l'équipement impossible ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
ok 1

# 2
fs=
liste=$(inactifs)
fs=$(cmd "show version" | sed -n 's/^System image file is "\([^:"]*:\).*/\1/p' | head -n1)
for f in $choisis; do
	printf '%s\n' "$liste" | awk -v f="$f" '$2 == f {t = 1} END {exit !t}' ||
		echec "$f : fichier protégé ou absent de la liste des images inactives, rien n'est supprimé"
done
ok 2 "$(printf '%s\n' "$liste" | grep -c . || true) image(s) inactive(s) dans $fs"

# 3
if ! vrai "${RELAIS_PARAM_CONFIRMER:-}"; then
	for f in $choisis; do echo "serait supprimé : $fs$f"; done
	ok 3 "aperçu seulement : cocher la confirmation pour supprimer"
	exit 0
fi
for f in $choisis; do
	t=$(printf '%s\n' "$liste" | awk -v f="$f" '$2 == f {print $1; exit}')
	if [ "$t" = d ]; then
		sortie=$(cmd "delete /force /recursive $fs$f" 300)
	else
		sortie=$(cmd "delete /force $fs$f" 300)
	fi
	erreur=$(printf '%s\n' "$sortie" | grep -m1 '%Error' || true)
	[ -z "$erreur" ] || echec "suppression de $f refusée : $erreur"
	echo "supprimé : $fs$f"
done
libre=$(cmd "dir $fs" | sed -n 's/.*(\([0-9][0-9]*\) bytes free).*/\1/p' | tail -n1)
ok 3 "$(echo $choisis | wc -w) élément(s) supprimé(s), ${libre:-?} octets libres"
