#!/bin/sh
# Descriptions from CDP and LLDP (Cisco IOS / IOS-XE): preview, then applied
# on request.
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

# ports LIST : values separated by spaces (several choices, as Relais
# passes them) or commas, one per line, checked.
ports() {
	case $1 in *[!A-Za-z0-9/.:,\ -]*) fail "invalid port list" ;; esac
	printf '%s\n' "$1" | tr ',' ' ' | tr ' ' '\n' | while read -r _p; do
		[ -n "$_p" ] || continue
		case $_p in *[!A-Za-z0-9/.:-]*) fail "invalid port name" ;; esac
		[ "${#_p}" -le 48 ] || fail "port name too long"
		echo "$_p"
	done
}

# abrege : shortened interface names, on standard input.
abrege() {
	sed -e 's/TwentyFiveGigE/Twe/g' -e 's/HundredGigE/Hu/g' -e 's/FortyGigabitEthernet/Fo/g' \
		-e 's/TenGigabitEthernet/Te/g' -e 's/TwoGigabitEthernet/Tw/g' -e 's/AppGigabitEthernet/Ap/g' \
		-e 's/GigabitEthernet/Gi/g' -e 's/FastEthernet/Fa/g'
}

# 1
relais_connect acces || fail "cannot connect to the device ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
ok 1

# 2. Neighbours: « local port|proposed description »
cdp=$(cmd "show cdp neighbors detail" | awk '
	/^Device ID:/ { d = $0; sub(/^Device ID: */, "", d); sub(/\(.*/, "", d); sub(/\..*/, "", d) }
	/^Interface:/ {
		l = $2; sub(/,$/, "", l)
		p = $0; sub(/.*Port ID \(outgoing port\): */, "", p)
		print l "|" d ":" p
	}' | abrege)
lldp=$(cmd "show lldp neighbors detail" | awk '
	function sortie() { if (l != "" && n != "") print l "|" n ":" (pd != "" ? pd : pi); l = n = pd = pi = "" }
	/^-----/ { sortie() }
	/^Local Intf:/ { l = $3 }
	/^Port id:/ { pi = $0; sub(/^Port id: */, "", pi) }
	/^Port Description:/ { pd = $0; sub(/^Port Description: */, "", pd) }
	/^System Name:/ { n = $0; sub(/^System Name: */, "", n); sub(/\..*/, "", n) }
	END { sortie() }' | abrege)
# CDP first, LLDP for the remaining ports; names filtered before the config.
propositions=$(printf '%s\n%s\n' "$cdp" "$lldp" | awk -F'|' 'NF == 2 && !vu[$1]++ {
	d = $2; gsub(/[^A-Za-z0-9._:\/ -]/, "", d); d = substr(d, 1, 60); print $1 "|" d }')
existantes=$(cmd "show interfaces description" | awk '
	/^Interface +Status/ { c = index($0, "Description"); next }
	c { d = substr($0, c); sub(/[ \r]+$/, "", d); if (d != "") print $1 "|" d }')
n=$(printf '%s\n' "$propositions" | grep -c '|' || true)
ok 2 "$n port(s) with a neighbour"

# 3. Preview or apply
a_faire=
while IFS='|' read -r port d; do
	[ -n "$port" ] || continue
	actuelle=$(printf '%s\n' "$existantes" | awk -F'|' -v p="$port" '$1 == p {print $2; exit}')
	if [ -n "$actuelle" ] && ! is_true "${RELAIS_PARAM_ECRASER:-}"; then
		echo "$port: already described (« $actuelle »), left as is"
	else
		echo "$port : $d"
		a_faire="$a_faire$port|$d
"
	fi
done <<FIN
$propositions
FIN
if ! is_true "${RELAIS_PARAM_APPLIQUER:-}"; then
	ok 3 "preview only, nothing changed"
	exit 0
fi
conf "configure terminal"
printf '%s' "$a_faire" | while IFS='|' read -r port d; do
	[ -n "$port" ] || continue
	port=$(ports "$port")
	conf "interface $port"
	conf "description $d"
	conf "exit"
done
conf "end"
msg=$(save_config)
ok 3 "descriptions applied, $msg"
