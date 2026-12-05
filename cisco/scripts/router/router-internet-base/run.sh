#!/bin/sh
# Router — basic Internet access (Cisco IOS / IOS-XE): WAN, LAN, NAT
# overload, DHCP, DNS, management from the LAN only.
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

# reseau IP MASK : « network wildcard_mask », or nothing if the mask is not
# contiguous.
reseau() {
	printf '%s %s\n' "$1" "$2" | awk '{
		split($1, a, "."); split($2, m, ".")
		v = 0; for (i = 1; i <= 4; i++) v = v * 256 + m[i]
		inv = 4294967295 - v
		x = inv + 1; while (x > 1 && x % 2 == 0) x /= 2
		if (x != 1) exit 1
		r = ""; w = ""
		for (i = 1; i <= 4; i++) {
			n = 0; b = a[i]; c = m[i]
			for (k = 128; k >= 1; k /= 2) { if (b >= k && c >= k) n += k; if (b >= k) b -= k; if (c >= k) c -= k }
			r = r (i > 1 ? "." : "") n; w = w (i > 1 ? "." : "") (255 - m[i])
		}
		print r, w
	}'
}

# 1. Parameters
wan=$(ports "${RELAIS_PARAM_WAN:-}")
lan=$(ports "${RELAIS_PARAM_LAN:-}")
mode=${RELAIS_PARAM_WAN_MODE:-dhcp}
wan_ip=$(safe_text "adresse WAN" "${RELAIS_PARAM_WAN_IP:-}" 15 ip)
wan_masque=$(safe_text "masque WAN" "${RELAIS_PARAM_WAN_MASQUE:-}" 15 ip)
passerelle=$(safe_text passerelle "${RELAIS_PARAM_PASSERELLE:-}" 15 ip)
lan_ip=$(safe_text "adresse LAN" "${RELAIS_PARAM_LAN_IP:-}" 15 ip)
lan_masque=$(safe_text "masque LAN" "${RELAIS_PARAM_LAN_MASQUE:-255.255.255.0}" 15 ip)
dns1=$(safe_text "serveur DNS" "${RELAIS_PARAM_DNS1:-}" 15 ip)
dns2=$(safe_text "serveur DNS secondaire" "${RELAIS_PARAM_DNS2:-}" 15 ip)
domaine=$(safe_text domaine "${RELAIS_PARAM_DOMAINE:-}" 64 name)
[ -n "$wan" ] && [ -n "$lan" ] || fail "WAN and LAN interfaces must be chosen"
[ "$wan" != "$lan" ] || fail "WAN and LAN on the same interface"
[ -n "$lan_ip" ] || fail "LAN address missing"
[ -n "$dns1" ] || fail "DNS server missing"
case $mode in
dhcp) ;;
fixe) [ -n "$wan_ip" ] && [ -n "$wan_masque" ] && [ -n "$passerelle" ] || fail "static WAN: address, mask and gateway required" ;;
*) fail "unknown WAN mode: $mode" ;;
esac
if [ "$mode" = fixe ]; then
	reseau "$wan_ip" "$wan_masque" >/dev/null || fail "invalid WAN mask: $wan_masque"
fi
lan_reseau=$(reseau "$lan_ip" "$lan_masque") || fail "invalid LAN mask: $lan_masque"
net=${lan_reseau% *}
inverse=${lan_reseau#* }
is_true "${RELAIS_PARAM_CONFIRMER:-}" || fail "confirmation missing: the interface addresses will change"
dns="$dns1${dns2:+ $dns2}"
ok 1 "LAN $net/$lan_masque, WAN $mode"

# 2. Interfaces
relais_connect acces || fail "cannot connect to the device ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
conf "configure terminal"
conf "interface $wan"
conf "description WAN"
if [ "$mode" = dhcp ]; then
	conf "ip address dhcp"
else
	conf "ip address $wan_ip $wan_masque"
fi
conf "ip nat outside"
conf "no shutdown"
conf "exit"
conf "interface $lan"
conf "description LAN"
conf "ip address $lan_ip $lan_masque"
conf "ip nat inside"
conf "no shutdown"
conf "exit"
[ "$mode" = dhcp ] || conf "ip route 0.0.0.0 0.0.0.0 $passerelle"
ok 2 "WAN $wan, LAN $lan"

# 3. NAT
conf "ip access-list standard RELAIS-NAT"
conf "permit $net $inverse"
conf "exit"
conf "ip nat inside source list RELAIS-NAT interface $wan overload"
ok 3

# 4. DHCP and DNS
if is_true "${RELAIS_PARAM_DHCP:-true}"; then
	conf "ip dhcp excluded-address $lan_ip"
	conf "ip dhcp pool RELAIS-LAN"
	conf "network $net $lan_masque"
	conf "default-router $lan_ip"
	conf "dns-server $dns"
	[ -z "$domaine" ] || conf "domain-name $domaine"
	conf "exit"
fi
conf "ip name-server $dns"
ok 4 "DNS $dns"

# 5. Management from the LAN only
conf "ip access-list standard RELAIS-GESTION"
conf "permit $net $inverse"
conf "exit"
conf "line vty 0 15"
conf "access-class RELAIS-GESTION in"
conf "exit"
conf "no ip http server"
conf "no ip http secure-server"
conf "end"
ok 5 "SSH and telnet from $net only"

# 6
msg=$(save_config)
ok 6 "$msg"
