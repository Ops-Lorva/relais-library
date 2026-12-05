#!/bin/sh
# Monitoring (Cisco IOS / IOS-XE): read-only SNMPv3, syslog, timestamps, NTP
# and time zone.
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

# save_config : write memory if the box is ticked; returns the outcome.
# Call: msg=$(save_config) then ok N "$msg".
save_config() {
	if is_true "${RELAIS_PARAM_ENREGISTRER:-}"; then
		_s=$(cmd "write memory" 120)
		case $_s in *"[OK]"*) ;; *) fail "write memory not confirmed" ;; esac
		echo "saved"
	else
		echo "not saved (write memory still to do)"
	fi
}

# 1. Parameters
utilisateur=$(safe_text "SNMPv3 user" "${RELAIS_PARAM_SNMP_UTILISATEUR:-}" 32 name)
groupe=$(safe_text "SNMPv3 group" "${RELAIS_PARAM_SNMP_GROUPE:-RELAIS-RO}" 32 name)
auth=$(safe_text "SNMPv3 authentication key" "${RELAIS_PARAM_SNMP_AUTH:-}" 64 secret)
priv=$(safe_text "SNMPv3 privacy key" "${RELAIS_PARAM_SNMP_PRIV:-}" 64 secret)
station=$(safe_text "monitoring station" "${RELAIS_PARAM_SNMP_STATION:-}" 15 ip)
syslog=$(safe_text "syslog server" "${RELAIS_PARAM_SYSLOG:-}" 15 ip)
ntp=$(safe_text "NTP server" "${RELAIS_PARAM_NTP:-}" 15 ip)
fuseau=${RELAIS_PARAM_FUSEAU:-CET-CEST}
[ -n "$utilisateur" ] || fail "SNMPv3 user missing"
longueurs="${#auth} ${#priv}"
for l in $longueurs; do
	[ "$l" -ge 8 ] || fail "SNMPv3 keys must be at least 8 characters long"
done
case $fuseau in UTC | CET-CEST | WET-WEST) ;; *) fail "unknown time zone: $fuseau" ;; esac
ok 1 "user $utilisateur, group $groupe"

# 2. SNMPv3
relais_connect acces || fail "cannot connect to the device ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
conf "configure terminal"
acces=
if [ -n "$station" ]; then
	conf "ip access-list standard RELAIS-SNMP"
	conf "permit host $station"
	conf "exit"
	acces=" access RELAIS-SNMP"
fi
conf "snmp-server view RELAIS-VUE iso included"
conf "snmp-server group $groupe v3 priv read RELAIS-VUE$acces"
conf_secret "snmp-server user $utilisateur $groupe v3 auth sha $auth priv aes 128 $priv" \
	"snmp-server user $utilisateur $groupe v3 auth sha ●●●● priv aes 128 ●●●●"
ok 2 "read-only${station:+, from $station}"

# 3. Logs
conf "service timestamps log datetime msec localtime show-timezone"
conf "service timestamps debug datetime msec localtime show-timezone"
if [ -n "$syslog" ]; then
	conf "logging host $syslog"
	conf "logging trap informational"
fi
ok 3 "${syslog:+syslog to $syslog}"

# 4. Time
case $fuseau in
UTC) conf "clock timezone UTC 0 0" ;;
CET-CEST)
	conf "clock timezone CET 1 0"
	conf "clock summer-time CEST recurring last Sun Mar 2:00 last Sun Oct 3:00"
	;;
WET-WEST)
	conf "clock timezone WET 0 0"
	conf "clock summer-time WEST recurring last Sun Mar 1:00 last Sun Oct 2:00"
	;;
esac
[ -z "$ntp" ] || conf "ntp server $ntp"
conf "end"
ok 4 "$fuseau${ntp:+, NTP $ntp}"

# 5
msg=$(save_config)
ok 5 "$msg"
