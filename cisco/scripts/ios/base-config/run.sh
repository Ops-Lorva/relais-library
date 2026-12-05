#!/bin/sh
# Base configuration (Cisco IOS / IOS-XE): identity, accounts, NTP, SSH, VTY
# and console lines.
set -eu
LC_ALL=C
export LC_ALL
exec 3>&1
. "${RELAIS_AIDE:?RELAIS_AIDE missing: helper library not found}"

current=1
ok() { echo "@etape $1 ok ${2:-}" >&3; current=$(($1 + 1)); }
fail() { echo "@etape $current ko $*" >&3; echo "$*" >&2; exit 1; }
is_true() { case ${1:-} in true | 1 | oui | yes | on) return 0 ;; *) return 1 ;; esac; }

# safe_text NAME VALUE MAX [SET] : returns VALUE if it is at most MAX
# characters long and only uses the SET allow-list (never a control
# character, « ? », « # » or « | »); otherwise fails, without showing the
# value. Empty is accepted (optional parameter).
safe_text() {
	_v=$2
	case ${4:-name} in
	name) _set='A-Za-z0-9._-' _what="letters without accents, digits, . _ -" ;;
	phrase) _set='A-Za-z0-9 ._:/,()+@=-' _what="letters without accents, digits, space and . _ : / , ( ) + @ = -" ;;
	secret) _set='A-Za-z0-9!$%&*+,./:;<=>@^_{}~-' _what="letters without accents, digits and ! \$ % & * + , . / : ; < = > @ ^ _ { } ~ -" ;;
	list) _set='0-9,-' _what="digits, commas and dashes" ;;
	ip) _set='0-9.' _what="an IPv4 address" ;;
	hex) _set='0-9a-fA-F' _what="hexadecimal digits" ;;
	mac) _set='0-9a-fA-F:.-' _what="a MAC address" ;;
	*) fail "$1: unknown character set" ;;
	esac
	[ "${#_v}" -le "$3" ] || fail "$1: more than $3 characters"
	case $_v in *[!$_set]*) fail "$1: character refused ($_what expected)" ;; esac
	if [ "${4:-}" = ip ] && [ -n "$_v" ]; then
		printf '%s\n' "$_v" | awk -F. 'NF != 4 {exit 1} {for (i = 1; i <= 4; i++) if ($i == "" || $i > 255) exit 1}' ||
			fail "$1: invalid IPv4 address"
	fi
	printf '%s\n' "$_v"
}

# safe_number NAME VALUE MIN MAX : returns VALUE if it is an integer from
# MIN to MAX; empty is accepted (optional parameter).
safe_number() {
	[ -n "$2" ] || return 0
	case $2 in *[!0-9]*) fail "$1: number expected" ;; esac
	[ "${#2}" -le 12 ] && [ "$2" -ge "$3" ] && [ "$2" -le "$4" ] || fail "$1: outside $3 to $4"
	printf '%s\n' "$2"
}

# cmd LINE [TIMEOUT] [DISPLAY] : sends a command, returns the output up to
# the prompt, without the echo of the command (its first line); a line of
# the device that starts with « @ » is shifted by a space, so that it never
# reads as a step or a structured line of the script. With DISPLAY
# (the line holds a secret, masked), the line goes through
# relais_envoyer_secret and only DISPLAY appears in the messages.
cmd() {
	if [ -n "${3:-}" ]; then
		relais_envoyer_secret "$1"
	else
		relais_envoyer "$1"
	fi
	_r=$(relais_attendre_invite '[>#] *$' "${2:-60}") || fail "no answer from the device to « ${3:-$1} »"
	printf '%s\n' "$_r" | sed '1d; s/^@/ @/'
}

# conf LINE : configuration line; refused → failure.
conf() {
	_s=$(cmd "$1")
	case $_s in
	*"% Invalid input"* | *"% Incomplete command"* | *"% Ambiguous command"*) fail "command refused by the device: $1" ;;
	esac
}

# conf_secret LINE DISPLAY : like conf, for a line that holds a secret; the
# output (echo included) is dropped, only DISPLAY is shown.
conf_secret() {
	_s=$(cmd "$1" 60 "$2")
	case $_s in
	*"% Invalid input"* | *"% Incomplete command"* | *"% Ambiguous command"*) fail "command refused by the device: $2" ;;
	esac
}

# dialog LINE [YES_NO] [TIMEOUT] : sends a command and answers the IOS
# questions (Enter for « […]? » and « [confirm] », never for an erase;
# YES_NO for « [yes/no] »), up to the prompt.
dialog() {
	relais_envoyer "$1"
	_tout=
	while :; do
		_m=$(relais_attendre_invite '(\]\?|\[confirm\]|\[yes/no\]:?|[>#]) *$' "${3:-120}") ||
			fail "no answer from the device to « $1 »"
		_tout="$_tout$_m
"
		_der=$(printf '%s\n' "$_m" | awk 'NF {l = $0} END {print l}')
		case $_der in
		*[Ee]rase*) relais_envoyer n ;;
		*'[yes/no]'*)
			[ -n "${2:-}" ] || fail "unexpected question: $_der"
			relais_envoyer "$2"
			;;
		*'[confirm]'* | *']?'*) relais_envoyer "" ;;
		*) break ;;
		esac
	done
	printf '%s' "$_tout" | sed 's/^@/ @/'
}

# 1. Parameters
hostname=$(safe_text hostname "${RELAIS_PARAM_HOSTNAME:-}" 63 name)
domaine=$(safe_text domaine "${RELAIS_PARAM_DOMAINE:-}" 64 name)
utilisateur=$(safe_text utilisateur "${RELAIS_PARAM_UTILISATEUR:-}" 32 name)
mdp=$(safe_text "password" "${RELAIS_PARAM_MOT_DE_PASSE:-}" 64 secret)
enable=$(safe_text "enable secret" "${RELAIS_PARAM_ENABLE_SECRET:-}" 64 secret)
banniere=$(safe_text banner "${RELAIS_PARAM_BANNIERE:-}" 200 phrase)
ntp=$(safe_text "serveur NTP" "${RELAIS_PARAM_NTP:-}" 15 ip)
inactif=$(safe_number "idle timeout" "${RELAIS_PARAM_EXEC_TIMEOUT:-10}" 1 60)
[ -n "$hostname" ] && [ -n "$domaine" ] && [ -n "$utilisateur" ] || fail "name, domain and user are required"
secrets_ok=oui
[ -n "$mdp" ] && [ -n "$enable" ] || secrets_ok=absents
case "$mdp$enable" in *' '* | *'?'*) secrets_ok=invalides ;; esac
case $secrets_ok in
absents) fail "password and enable secret are required" ;;
invalides) fail "passwords must contain neither a space nor « ? »" ;;
esac
case $banniere in *'#'*) fail "the banner must not contain « # »" ;; esac
case $inactif in '' | *[!0-9]*) fail "invalid idle timeout" ;; esac
case $RELAIS_CONNEXION in telnet:*) fail "telnet connection: the VTYs would switch to SSH only and cut the session, use SSH or the console" ;; esac
ok 1 "$hostname.$domaine"

# 2. Identity and accounts
relais_connect acces || fail "cannot connect to the device ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
conf "configure terminal"
conf "hostname $hostname"
conf "ip domain-name $domaine"
conf_secret "username $utilisateur privilege 15 secret $mdp" "username $utilisateur privilege 15 secret ●●●●"
conf_secret "enable secret $enable" "enable secret ●●●●"
conf "service password-encryption"
[ -z "$banniere" ] || conf "banner motd #$banniere#"
ok 2 "user $utilisateur"

# 3. Services
[ -z "$ntp" ] || conf "ntp server $ntp"
conf "no ip http server"
conf "no ip http secure-server"
ok 3

# 4. SSH: RSA key (kept if it exists), then lines
sortie=$(dialog "crypto key generate rsa general-keys modulus 2048" "no" 300)
case $sortie in
*"already have RSA keys"*) cles="existing RSA keys kept" ;;
*"[OK]"*) cles="RSA 2048 key generated" ;;
*) fail "RSA key generation not confirmed" ;;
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
ok 4 "$cles, VTY on SSH only"

# 5. Save
if is_true "${RELAIS_PARAM_ENREGISTRER:-}"; then
	sortie=$(cmd "write memory" 120)
	case $sortie in *"[OK]"*) ;; *) fail "write memory not confirmed" ;; esac
	ok 5 "saved"
else
	ok 5 "not saved"
fi
