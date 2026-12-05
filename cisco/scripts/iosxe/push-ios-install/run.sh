#!/bin/sh
# Upgrade in INSTALL mode (Catalyst 9000, IOS-XE): copy, verify /md5,
# install add … activate commit, return, versions per member.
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

# installer COMMAND ANSWER : install command, answers ANSWER (y or n) to
# « [y/n] », returns the output up to SUCCESS, FAILED or the prompt.
installer() {
	relais_envoyer "$1"
	_tout=
	while :; do
		_m=$(relais_attendre_invite '(\[y/n\]|SUCCESS: install_[a-z_]+.*|FAILED: .*|[>#]) *$' 5400) ||
			fail "no end to « $1 »"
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

# retour : after a reload, closes the dead session (one session per run:
# relais_connect refuses a second one) and reconnects as soon as the device
# answers.
retour() {
	relais_fin 2>/dev/null || true
	_i=0
	while :; do
		sleep "${RETOUR_PAUSE:-30}"
		if relais_connect acces 2>/dev/null; then break; fi
		_i=$((_i + 1))
		[ "$_i" -lt "${RETOUR_ESSAIS:-60}" ] || fail "the device did not come back after the reload: check on the console"
	done
	cmd "terminal length 0" >/dev/null
}

# membres VERSION_SHOW : « number version » of each member (table of show
# version), or « 1 version » without a table.
membres() {
	printf '%s\n' "$1" | awk '
		/^Switch +Ports +Model/ { t = 1; next }
		t && /^\*? *[0-9]+ +[0-9]+ +[A-Za-z]/ { sub(/^\*/, ""); print $1, $4; n++ }
		/^Cisco IOS XE Software, Version/ { v = $NF }
		END { if (!n && v != "") print 1, v }'
}

# 1. Parameters
image=$(safe_text "image name" "${RELAIS_PARAM_IMAGE:-}" 128 name)
md5=$(safe_text "empreinte MD5" "${RELAIS_PARAM_IMAGE_MD5:-}" 32 hex)
taille=$(safe_number size "${RELAIS_PARAM_IMAGE_TAILLE:-}" 1 999999999999)
protocole=${RELAIS_PARAM_PROTOCOLE:-http}
[ -n "$image" ] || fail "no image chosen"
[ "${#md5}" -eq 32 ] || fail "MD5 hash of the image missing: the copy cannot be checked"
[ -n "$taille" ] || fail "image size unknown"
case $protocole in tftp | http) ;; *) fail "unknown protocol: $protocole" ;; esac
is_true "${RELAIS_PARAM_CONFIRMER:-}" || fail "confirmation missing: the whole stack will reload"
cible=$(printf '%s\n' "$image" | sed -n 's/^[A-Za-z0-9_-]*\.\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*[a-z]*\)\..*/\1/p')
[ -n "$cible" ] || fail "version not found in the image name (expected: cat9k_iosxe.17.09.05.SPA.bin)"
ok 1 "$image, version $cible"

# 2. INSTALL mode and platform
relais_connect acces || fail "cannot connect to the device ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
version=$(cmd "show version")
actuelle=$(printf '%s\n' "$version" | sed -n 's/^System image file is "\([^"]*\)".*/\1/p' | head -n1)
case $actuelle in
*packages.conf) ;;
*) fail "device in BUNDLE mode ($actuelle): convert it first (bundle-to-install) or use push-ios" ;;
esac
fs=${actuelle%%:*}:
logiciel=$(printf '%s\n' "$version" | sed -n 's/.*(\(CAT[0-9A-Z_-]*\)).*/\1/p' | head -n1 | tr 'A-Z' 'a-z')
famille=${image%%.*}
if [ -n "$logiciel" ]; then
	case $logiciel in
	"$famille"*) ;;
	*) fail "image $famille does not match the running software ($logiciel)" ;;
	esac
else
	echo "Platform not checked (software not recognised in show version)."
fi
avant=$(membres "$version")
ok 2 "$(printf '%s\n' "$avant" | grep -c . || true) member(s), $fs"

# 3. Space in flash: image + packages
liste=$(cmd "dir $fs")
libre=$(printf '%s\n' "$liste" | sed -n 's/.*(\([0-9][0-9]*\) bytes free).*/\1/p' | tail -n1)
[ -n "$libre" ] || fail "free space unreadable in dir $fs"
present=non
if printf '%s\n' "$liste" | awk -v n="$image" '$NF == n {t = 1} END {exit !t}'; then
	present=oui
	besoin=$taille
else
	besoin=$((taille * 2))
fi
[ "$libre" -ge "$besoin" ] || fail "not enough space in $fs: $libre bytes free, $besoin needed (see install-cleanup)"
ok 3 "$libre bytes free"

# 4. Config backup to the box
ip=$(box_address)
hote=$(cmd "show running-config | include ^hostname" | awk '$1 == "hostname" {print $2; exit}' |
	tr -cd 'A-Za-z0-9._-' | sed 's/^[.-]*//' | cut -c1-63)
hote=${hote:-equipement}
copie="$hote-$(date +%Y%m%d-%H%M)-before-ios.cfg"
sortie=$(dialog "copy running-config tftp://$ip/$copie")
case $sortie in
*"bytes copied"*) ;;
*) fail "cannot back up the config, nothing changed" ;;
esac
ok 4 "$copie"

# 5. Copy and hash
if [ "$present" = non ]; then
	case $protocole in
	tftp) url="tftp://$ip/$image" ;;
	http) url="http://$ip:8069/$image" ;;
	esac
	sortie=$(dialog "copy $url $fs$image" "" 5400)
	erreur=$(printf '%s\n' "$sortie" | grep -m1 '%Error' || true)
	[ -z "$erreur" ] || fail "copy refused: $erreur"
	case $sortie in *"bytes copied"*) ;; *) fail "copy not confirmed by the device" ;; esac
fi
sortie=$(cmd "verify /md5 $fs$image $md5" 1800)
case $sortie in
*"%Error"* | *"Computed signature"*) fail "MD5 hash differs from the library: corrupted image, nothing installed" ;;
*Verified*) ;;
*) fail "MD5 hash not confirmed by the device, nothing installed" ;;
esac
ok 5 "$fs$image, MD5 $md5"

# 6. Installation (the stack reloads by itself at the end)
sortie=$(installer "install add file $fs$image activate commit" y)
printf '%s\n' "$sortie"
echoue=$(printf '%s\n' "$sortie" | grep -m1 'FAILED' || true)
[ -z "$echoue" ] || fail "installation refused: $echoue"
case $sortie in *"SUCCESS: install_add_activate_commit"*) ;; *) fail "installation not confirmed (no SUCCESS)" ;; esac
ok 6 "install add activate commit succeeded"

# 7. Return
retour
ok 7

# 8. Versions
apres=$(membres "$(cmd "show version")")
[ -n "$apres" ] || fail "versions unreadable after the reload"
n=0
while read -r num ver; do
	[ -n "$num" ] || continue
	[ "$ver" = "$cible" ] || fail "member $num on $ver, $cible expected: check show install summary"
	n=$((n + 1))
done <<FIN
$apres
FIN
ok 8 "$n member(s) on $cible"
