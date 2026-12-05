#!/bin/sh
# Push an IOS image (Cisco IOS / IOS-XE in BUNDLE mode): copy from the box,
# verify /md5, boot system, write memory, reload on request.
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

# prefixe NAME : family of an image (c2960x, isr4300, cat4500e…).
prefixe() { printf '%s\n' "${1##*/}" | sed 's/[-.].*//' | tr 'A-Z' 'a-z'; }

# 1. Parameters
image=$(safe_text "image name" "${RELAIS_PARAM_IMAGE:-}" 128 name)
md5=$(safe_text "empreinte MD5" "${RELAIS_PARAM_IMAGE_MD5:-}" 32 hex)
taille=$(safe_number size "${RELAIS_PARAM_IMAGE_TAILLE:-}" 1 999999999999)
protocole=${RELAIS_PARAM_PROTOCOLE:-http}
[ -n "$image" ] || fail "no image chosen"
[ "${#md5}" -eq 32 ] || fail "MD5 hash of the image missing: the copy cannot be checked"
case $taille in '' | *[!0-9]*) fail "image size unknown" ;; esac
case $protocole in tftp | http) ;; *) fail "unknown protocol: $protocole" ;; esac
ok 1 "$image ($taille bytes)"

# 2. Device: running image, mode, stack, redundancy, platform
relais_connect acces || fail "cannot connect to the device ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
version=$(cmd "show version")
actuelle=$(printf '%s\n' "$version" | sed -n 's/^System image file is "\([^"]*\)".*/\1/p' | head -n1)
[ -n "$actuelle" ] || fail "running image not found in show version"
case $actuelle in
*packages.conf | *.conf)
	fail "device in INSTALL mode ($actuelle): use push-ios-install (cisco/scripts/iosxe)"
	;;
esac
if printf '%s\n' "$version" | grep -Eq '(Installation mode is INSTALL|[[:space:]]INSTALL[[:space:]]*$)'; then
	fail "device in INSTALL mode: use push-ios-install (cisco/scripts/iosxe)"
fi
membres=$(printf '%s\n' "$version" | awk '
	/^Switch +Ports +Model/ { t = 1; next }
	t && /^\*? *[0-9]+ +[0-9]+ +[A-Za-z]/ { n++ }
	END { print n + 0 }')
catalyst=non
[ "$membres" -eq 0 ] || catalyst=oui
[ "$membres" -le 1 ] || fail "stack of $membres switches: copying to each member is not handled here (archive download-sw, or INSTALL mode)"
redondance=$(cmd "show redundancy states" | grep -i 'peer state' || true)
case $redondance in
'' | *DISABLED*) ;;
*) fail "dual supervisor detected ($redondance): upgrade not handled by this script" ;;
esac
fs=${actuelle%%:*}:
nom_actuel=${actuelle##*[:/]}
[ "$image" != "$nom_actuel" ] || fail "$image is already the running image: nothing to do"
if [ "$(prefixe "$image")" != "$(prefixe "$nom_actuel")" ] && ! is_true "${RELAIS_PARAM_FORCER_PLATEFORME:-}"; then
	fail "image $image ($(prefixe "$image")) does not seem to be made for this device ($(prefixe "$nom_actuel")): tick the force box if this is intended"
fi
ok 2 "running image $actuelle"

# 3. Space in flash
liste=$(cmd "dir $fs")
libre=$(printf '%s\n' "$liste" | sed -n 's/.*(\([0-9][0-9]*\) bytes free).*/\1/p' | tail -n1)
[ -n "$libre" ] || fail "free space unreadable in dir $fs"
present=non
if printf '%s\n' "$liste" | awk -v n="$image" '$NF == n {t = 1} END {exit !t}'; then
	present=oui
	ok 3 "$image already in $fs, checking the hash"
elif [ "$libre" -lt "$taille" ]; then
	fail "not enough space in $fs: $libre bytes free, $taille needed (see flash-cleanup)"
else
	ok 3 "$libre bytes free in $fs"
fi

# 4. Config backup to the box
ip=$(box_address)
hote=$(cmd "show running-config | include ^hostname" | awk '$1 == "hostname" {print $2; exit}' |
	tr -cd 'A-Za-z0-9._-' | sed 's/^[.-]*//' | cut -c1-63)
hote=${hote:-equipement}
copie="$hote-$(date +%Y%m%d-%H%M)-before-ios.cfg"
sortie=$(dialog "copy running-config tftp://$ip/$copie")
case $sortie in
*"bytes copied"*) ;;
*) fail "cannot back up the config, nothing changed: $(printf '%s\n' "$sortie" | grep -m1 '%' || echo 'copy not confirmed')" ;;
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
*"%Error"* | *"Computed signature"*) fail "MD5 hash differs from the library: corrupted image, boot unchanged" ;;
*Verified*) ;;
*) fail "MD5 hash not confirmed by the device, boot unchanged" ;;
esac
ok 5 "$fs$image, MD5 $md5"

# 6. boot system: new image first, old one second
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
case $sortie in *"[OK]"*) ;; *) fail "write memory not confirmed: check boot system before any reload" ;; esac
# The boot system read again must start with the new image: otherwise the
# reload would boot something else (or nothing, then ROMMON).
_b=$(cmd "show running-config | include ^boot system" |
	awk '$1 == "boot" && $2 == "system" {split($3, a, ";"); print a[1]; exit}')
[ "$_b" = "$fs$image" ] || fail "boot system read again does not start with $fs$image (${_b:-none}): no reload, check boot system"
ok 6 "boot on $fs$image, fallback $actuelle"

# 7. Reload
if is_true "${RELAIS_PARAM_RECHARGER:-}"; then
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
	ok 7 "reload started: the device comes back on $image in a few minutes"
else
	ok 7 "no reload: reload by hand to switch to $image"
fi
