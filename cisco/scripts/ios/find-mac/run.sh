#!/bin/sh
# Find a MAC address (Catalyst IOS / IOS-XE): MAC table then CDP neighbours,
# from switch to switch, read-only.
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

# hop ADDRESS : SSH session from the current switch to the next one, with
# the same credential, up to its privileged prompt. The box holds a single
# session per run (towards the first switch): the next switches are reached
# from the switches themselves. Fails if the neighbour refuses.
hop() {
	relais_envoyer_secret "ssh -l $user $1"
	_m=$(relais_attendre_invite '([Pp]assword: *|[>#] *)$' 60) || return 1
	if last_line "$_m" | grep -q '[Pp]assword: *$'; then
		relais_envoyer_secret "$RELAIS_ACCES_PASS"
		_m=$(relais_attendre_invite '([Pp]assword: *|[>#] *)$' 60) || return 1
	fi
	case $_m in *"% "*) return 1 ;; esac
	case $(last_line "$_m") in
	*'#' | *'# ') return 0 ;;
	*'>' | *'> ') ;;
	*) return 1 ;;
	esac
	# User mode: enable, with the enable secret (or the password).
	relais_envoyer "enable"
	_m=$(relais_attendre_invite '([Pp]assword: *|[>#] *)$' 60) || return 1
	if last_line "$_m" | grep -q '[Pp]assword: *$'; then
		relais_envoyer_secret "${RELAIS_ACCES_ENABLE:-$RELAIS_ACCES_PASS}"
		_m=$(relais_attendre_invite '([Pp]assword: *|[>#] *)$' 60) || return 1
	fi
	case $(last_line "$_m") in *'#' | *'# ') return 0 ;; esac
	return 1
}

# private_ipv4 ADDRESS : a private IPv4 address (10/8, 172.16/12,
# 192.168/16), the only ones a credential may be sent to (as the SSH
# addresses an admin declares in Relais).
private_ipv4() {
	printf '%s\n' "$1" | awk -F. 'NF != 4 {exit 1}
		{for (i = 1; i <= 4; i++) if ($i !~ /^[0-9]+$/ || length($i) > 3 || $i > 255) exit 1}
		$1 == 10 || ($1 == 172 && $2 >= 16 && $2 <= 31) || ($1 == 192 && $2 == 168) {exit 0}
		{exit 1}'
}

# last_line TEXT : last non-empty line of TEXT.
last_line() { printf '%s\n' "$1" | awk 'NF {l = $0} END {print l}'; }

# 1. Adresse
mac=$(safe_text "adresse MAC" "${RELAIS_PARAM_MAC:-}" 17 mac)
sauts=$(safe_number "number of hops" "${RELAIS_PARAM_SAUTS_MAX:-6}" 1 20)
suivre=non
if is_true "${RELAIS_PARAM_SUIVRE:-}"; then suivre=oui; fi
hexa=$(printf '%s' "$mac" | tr -d ':.-' | tr 'A-F' 'a-f')
[ "${#hexa}" -eq 12 ] || fail "invalid MAC address: 12 hexadecimal digits expected"
mac=$(printf '%s\n' "$hexa" | sed 's/^\(....\)\(....\)\(....\)$/\1.\2.\3/')
ok 1 "$mac"

# 2
user=$(safe_text "credential user name" "${RELAIS_ACCES_USER:-}" 64 secret)
relais_connect acces || fail "cannot connect to the device ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
ok 2 "$RELAIS_CONNEXION"

# 3. Hop by hop
n=1
ici=${RELAIS_CONNEXION#*:}
while :; do
	table=$(cmd "show mac address-table address $mac")
	case $table in *"% Invalid input"*) table=$(cmd "show mac-address-table address $mac") ;; esac
	ligne=$(printf '%s\n' "$table" | awk -v m="$mac" 'tolower($0) ~ m {print; exit}')
	[ -n "$ligne" ] || fail "address $mac not found in the MAC table of $ici"
	port=$(printf '%s\n' "$ligne" | awk '{print $NF}')
	vlan=$(printf '%s\n' "$ligne" | awk '{for (i = 1; i <= NF; i++) if ($i ~ /^[0-9]+$/) {print $i; exit}}')
	[ "$port" != CPU ] || {
		ok 3 "$mac is the address of $ici itself"
		exit 0
	}
	port=$(ports "$port")
	echo "$ici : $mac, VLAN $vlan, port $port"
	lien=$port
	case $port in
	Po* | Port-channel*)
		membre=$(cmd "show interfaces $port | include Members in this channel" |
			sed -n 's/.*Members in this channel: *//p' | awk '{print $1}')
		[ -z "$membre" ] || lien=$(ports "$membre")
		;;
	esac
	voisin=$(cmd "show cdp neighbors $lien detail")
	nom=$(printf '%s\n' "$voisin" | sed -n 's/^Device ID: *//p' | head -n1 | tr -cd 'A-Za-z0-9._()-')
	ipv=$(printf '%s\n' "$voisin" | sed -n 's/^ *IP address: *//p' | head -n1 | tr -cd '0-9.')
	if ! printf '%s\n' "$voisin" | grep -q 'Capabilities:.*Switch'; then
		if [ -n "$nom" ]; then
			ok 3 "$mac on $ici, port $port (behind $nom)"
		else
			ok 3 "$mac on $ici, port $port"
		fi
		exit 0
	fi
	[ -n "$ipv" ] || fail "$port leads to switch $nom, without a CDP address: carry on by hand on $nom"
	if [ "$suivre" = non ]; then
		ok 3 "$mac behind port $port of $ici, towards switch $nom ($ipv)"
		exit 0
	fi
	# The address comes from a CDP frame, which anything on the network can
	# send: the credential only leaves for a private address.
	private_ipv4 "$ipv" || fail "$nom announces $ipv, not a private IPv4 address: not followed, carry on by hand"
	[ "$n" -lt "$sauts" ] || fail "more than $sauts switches crossed: last port seen $ici $port"
	echo "$port leads to switch $nom ($ipv): carrying on there"
	hop "$ipv" || fail "$nom ($ipv) unreachable by SSH from $ici, or credential refused: carry on by hand on $nom"
	ici=$ipv
	cmd "terminal length 0" >/dev/null
	n=$((n + 1))
done
