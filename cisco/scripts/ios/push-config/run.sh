#!/bin/sh
# Push a configuration (Cisco IOS / IOS-XE): copy tftp:|http: from the box to
# startup-config or running-config.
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

# box_address : address of the box as seen from the device (given, or found
# by relais_ip_vers). Every address of the device is announced with
# relais_ip_vers, even when the box address is given: the box only accepts a
# TFTP upload during the run, and from an announced address (on the console,
# without one, a single upload within 5 minutes).
box_address() {
	_ip=$(safe_text "box address" "${RELAIS_PARAM_IP_BOITIER:-}" 15 ip)
	case $RELAIS_CONNEXION in
	console:*)
		_eq=$(cmd "show ip interface brief" |
			awk '$2 ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ && $5 == "up" && $6 == "up" {print $2}' | head -n 8)
		if [ -z "$_eq" ]; then
			[ -n "$_ip" ] || fail "no active IP address on the device: TFTP/HTTP copy from the box impossible"
			echo "$_ip"
			return
		fi
		;;
	*) _eq=${RELAIS_CONNEXION#*:} ;;
	esac
	_vu=
	for _a in $_eq; do
		_b=$(relais_ip_vers "$_a") || continue
		[ -n "$_vu" ] || _vu=$_b
	done
	[ -n "$_ip$_vu" ] || fail "no route from the box to the device: TFTP/HTTP copy from the box impossible"
	echo "${_ip:-$_vu}"
}

# 1. Parameters
fichier=$(safe_text "file name" "${RELAIS_PARAM_CONFIG:-}" 128 name)
cible=${RELAIS_PARAM_CIBLE:-startup-config}
protocole=${RELAIS_PARAM_PROTOCOLE:-tftp}
taille=$(safe_number size "${RELAIS_PARAM_CONFIG_TAILLE:-}" 0 999999999999)
[ -n "$fichier" ] || fail "no configuration file chosen"
is_true "${RELAIS_PARAM_CONFIRMER:-}" || fail "confirmation missing: tick the confirmation box to send the configuration"
case $cible in startup-config | running-config) ;; *) fail "unknown destination: $cible" ;; esac
case $protocole in tftp | http) ;; *) fail "unknown protocol: $protocole" ;; esac
if [ "$cible" = running-config ] && is_true "${RELAIS_PARAM_RECHARGER:-}"; then
	fail "reloading after a merge into the running-config would lose the configuration: save it, or target the startup-config"
fi
ok 1 "$fichier to $cible over $protocole"

# 2. Device
relais_connect acces || fail "cannot connect to the device ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
ip=$(box_address)
hote=$(cmd "show running-config | include ^hostname" | awk '$1 == "hostname" {print $2; exit}' |
	tr -cd 'A-Za-z0-9._-' | sed 's/^[.-]*//' | cut -c1-63)
hote=${hote:-equipement}
ok 2 "$hote, box reached at $ip"

# 3. Backup of the config about to change, to the box (TFTP)
copie="$hote-$(date +%Y%m%d-%H%M)-${cible%-config}.cfg"
sortie=$(dialog "copy $cible tftp://$ip/$copie")
case $sortie in
*"bytes copied"*) ;;
*) fail "cannot back up the $cible, nothing sent: $(printf '%s\n' "$sortie" | grep -m1 '%' || echo 'copy not confirmed')" ;;
esac
ok 3 "$copie"

# 4. Copy
case $protocole in
tftp) url="tftp://$ip/$fichier" ;;
http) url="http://$ip:8069/$fichier" ;;
esac
sortie=$(dialog "copy $url $cible" "" 600)
printf '%s\n' "$sortie"
erreur=$(printf '%s\n' "$sortie" | grep -m1 '^%Error' || true)
[ -z "$erreur" ] || fail "copy refused: $erreur"
refus=$(printf '%s\n' "$sortie" | grep -c -e '% Invalid input' -e '% Incomplete command' -e '% Ambiguous command' || true)
if [ "$refus" -gt 0 ]; then
	fail "merge done in part: $refus line(s) refused by the device, nothing saved (see the output)"
fi
copies=$(printf '%s\n' "$sortie" | sed -n 's/^\([0-9][0-9]*\) bytes copied.*/\1/p' | head -n1)
case $sortie in *"bytes copied"* | *"[OK"*) ;; *) fail "copy not confirmed by the device" ;; esac
if [ -n "$taille" ] && [ -n "$copies" ] && [ "$copies" != "$taille" ]; then
	fail "incomplete copy: $copies bytes received, $taille expected"
fi
if [ "$cible" = running-config ]; then
	ok 4 "merged into the running-config ($copies bytes): lines missing from the file stay in place"
else
	ok 4 "startup-config replaced ($copies bytes)"
fi

# 5. Save or reload
if [ "$cible" = running-config ]; then
	if is_true "${RELAIS_PARAM_ENREGISTRER:-}"; then
		sortie=$(cmd "write memory" 120)
		case $sortie in *"[OK]"*) ;; *) fail "write memory not confirmed" ;; esac
		ok 5 "configuration saved"
	else
		ok 5 "not saved: the running-config will be lost at the next reload"
	fi
elif is_true "${RELAIS_PARAM_RECHARGER:-}"; then
	# « Save? »: no, otherwise the running-config would overwrite the pushed startup-config.
	relais_envoyer "reload"
	while :; do
		_m=$(relais_attendre_invite '(\[yes/no\]:?|\[confirm\]|[>#]) *$' 60) || fail "no reload confirmation prompt"
		case $_m in
		*'[yes/no]'*) relais_envoyer "no" ;;
		*'[confirm]'*)
			relais_envoyer ""
			break
			;;
		*) fail "reload refused by the device" ;;
		esac
	done
	ok 5 "reload started on the new startup-config"
else
	ok 5 "no reload: the startup-config will be used at the next boot"
fi
