#!/bin/sh
# Configuration de base (Cisco IOS / IOS-XE) : identité, comptes, NTP, SSH,
# lignes VTY et console.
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

# 1. Paramètres
hostname=$(texte_sur hostname "${RELAIS_PARAM_HOSTNAME:-}" 63 nom)
domaine=$(texte_sur domaine "${RELAIS_PARAM_DOMAINE:-}" 64 nom)
utilisateur=$(texte_sur utilisateur "${RELAIS_PARAM_UTILISATEUR:-}" 32 nom)
mdp=$(texte_sur "mot de passe" "${RELAIS_PARAM_MOT_DE_PASSE:-}" 64 secret)
enable=$(texte_sur "enable secret" "${RELAIS_PARAM_ENABLE_SECRET:-}" 64 secret)
banniere=$(texte_sur bannière "${RELAIS_PARAM_BANNIERE:-}" 200 phrase)
ntp=$(texte_sur "serveur NTP" "${RELAIS_PARAM_NTP:-}" 15 ip)
inactif=$(nombre_sur "délai d'inactivité" "${RELAIS_PARAM_EXEC_TIMEOUT:-10}" 1 60)
[ -n "$hostname" ] && [ -n "$domaine" ] && [ -n "$utilisateur" ] || echec "nom, domaine et utilisateur sont obligatoires"
secrets_ok=oui
[ -n "$mdp" ] && [ -n "$enable" ] || secrets_ok=absents
case "$mdp$enable" in *' '* | *'?'*) secrets_ok=invalides ;; esac
case $secrets_ok in
absents) echec "mot de passe et enable secret sont obligatoires" ;;
invalides) echec "les mots de passe ne doivent contenir ni espace ni « ? »" ;;
esac
case $banniere in *'#'*) echec "la bannière ne doit pas contenir « # »" ;; esac
case $inactif in '' | *[!0-9]*) echec "délai d'inactivité invalide" ;; esac
case $RELAIS_CONNEXION in telnet:*) echec "connexion telnet : les VTY passeraient en SSH seul et couperaient la session, passer par SSH ou la console" ;; esac
ok 1 "$hostname.$domaine"

# 2. Identité et comptes
relais_connect acces || echec "connexion à l'équipement impossible ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
conf "configure terminal"
conf "hostname $hostname"
conf "ip domain-name $domaine"
conf_secret "username $utilisateur privilege 15 secret $mdp" "username $utilisateur privilege 15 secret ●●●●"
conf_secret "enable secret $enable" "enable secret ●●●●"
conf "service password-encryption"
[ -z "$banniere" ] || conf "banner motd #$banniere#"
ok 2 "utilisateur $utilisateur"

# 3. Services
[ -z "$ntp" ] || conf "ntp server $ntp"
conf "no ip http server"
conf "no ip http secure-server"
ok 3

# 4. SSH : clé RSA (conservée si elle existe), puis lignes
sortie=$(dialogue "crypto key generate rsa general-keys modulus 2048" "no" 300)
case $sortie in
*"already have RSA keys"*) cles="clés RSA existantes conservées" ;;
*"[OK]"*) cles="clé RSA 2048 générée" ;;
*) echec "génération de la clé RSA non confirmée" ;;
esac
conf "ip ssh version 2"
conf "line vty 0 15"
conf "login local"
conf "transport input ssh"
conf "exec-timeout $inactif 0"
conf "line con 0"
conf "login local"
conf "exec-timeout $inactif 0"
conf "end"
ok 4 "$cles, VTY en SSH seul"

# 5. Enregistrement
if vrai "${RELAIS_PARAM_ENREGISTRER:-}"; then
	sortie=$(cmd "write memory" 120)
	case $sortie in *"[OK]"*) ;; *) echec "write memory non confirmé" ;; esac
	ok 5 "enregistré"
else
	ok 5 "non enregistré"
fi
