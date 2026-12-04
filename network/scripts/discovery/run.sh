#!/bin/sh
# Network discovery: inventories the devices reachable from the box's
# Ethernet interfaces and writes a Markdown report.
#
# Non-intrusive by design (production networks): ARP and ping sweep, a short
# list of TCP ports at a polite rate (-T3, limited packet rate, no version
# detection, no vulnerability or brute-force script), passive listening
# (LLDP, CDP, DHCP, mDNS), multicast service discovery (mDNS, WS-Discovery),
# NetBIOS names, and read-only SNMP with the "public" community only with
# --snmp.
#
# Tunnels are never scanned: WireGuard, tun/tap, relais*, loopback, bridges
# and other virtual links are skipped, together with the networks routed
# through them, unless forced with --include-interface.
#
# Usage: sudo ./run.sh [--output FILE.md] [--interface IF]... [--networks "CIDR ..."]
#                      [--quick] [--full] [--snmp] [--listen SECONDS]
#                      [--include-interface IF]...
# French aliases: --sortie, --reseaux, --rapide, --complet, --ecoute,
# --inclure-interface.
set -eu
LC_ALL=C
export LC_ALL
PATH=$PATH:/usr/sbin:/sbin
export PATH
umask 027
exec 3>&1
# Under Relais, the helper library sends the report to the hub
# (relais_deposer); by hand, it is only written.
[ -z "${RELAIS_AIDE:-}" ] || . "$RELAIS_AIDE"

current=1
ok() { echo "@etape $1 ok ${2:-}" >&3; current=$(($1 + 1)); }
fail() { echo "@etape $current ko $*" >&3; echo "$*" >&2; exit 1; }
warn() { echo "$*" >&2; }
is_true() { case ${1:-} in true | 1 | oui | yes | on) return 0 ;; *) return 1 ;; esac; }
have() { command -v "$1" >/dev/null 2>&1; }

# safe_text NAME VALUE MAX [SET] : returns VALUE if it is at most MAX
# characters long and only uses the SET whitelist; otherwise fails without
# echoing the value. Empty is accepted (optional parameter).
safe_text() {
	_v=$2
	case ${4:-name} in
	name) _set='A-Za-z0-9._-' _what="letters without accents, digits, . _ -" ;;
	phrase) _set='A-Za-z0-9 ._:/,()+@=-' _what="letters without accents, digits, space and . _ : / , ( ) + @ = -" ;;
	*) fail "$1: unknown character set" ;;
	esac
	[ "${#_v}" -le "$3" ] || fail "$1: more than $3 characters"
	case $_v in *[!$_set]*) fail "$1: character refused ($_what expected)" ;; esac
	printf '%s\n' "$_v"
}

# safe_number NAME VALUE MIN MAX : returns VALUE if it is an integer from MIN
# to MAX; empty is accepted (optional parameter).
safe_number() {
	[ -n "$2" ] || return 0
	case $2 in *[!0-9]*) fail "$1: number expected" ;; esac
	[ "${#2}" -le 12 ] && [ "$2" -ge "$3" ] && [ "$2" -le "$4" ] || fail "$1: outside $3 to $4"
	printf '%s\n' "$2"
}

usage() {
	sed -n '/^# Usage:/,/^# --inclure/p' "$0" | sed 's/^# \{0,1\}//'
}

# Parameters: from the hub (RELAIS_PARAM_*), then the command line.
interfaces=$(safe_text interfaces "${RELAIS_PARAM_INTERFACES:-}" 128 phrase)
networks=$(safe_text networks "${RELAIS_PARAM_NETWORKS:-}" 512 phrase)
listen=$(safe_number listen "${RELAIS_PARAM_LISTEN:-}" 0 600)
quick=
full=
snmp=
is_true "${RELAIS_PARAM_QUICK:-}" && quick=1
is_true "${RELAIS_PARAM_FULL:-}" && full=1
is_true "${RELAIS_PARAM_SNMP:-}" && snmp=1
include=
output=
while [ $# -gt 0 ]; do
	case $1 in
	--output | --sortie | --interface | --include-interface | --inclure-interface | \
		--networks | --reseaux | --listen | --ecoute)
		[ $# -ge 2 ] || fail "$1: value missing"
		case $1 in
		--output | --sortie) output=$2 ;;
		--interface) interfaces="$interfaces $(safe_text "$1" "$2" 32 name)" ;;
		--include-interface | --inclure-interface) include="$include $(safe_text "$1" "$2" 32 name)" ;;
		--networks | --reseaux) networks=$(safe_text "$1" "$2" 512 phrase) ;;
		--listen | --ecoute) listen=$(safe_number "$1" "$2" 0 600) ;;
		esac
		shift 2
		;;
	--quick | --rapide) quick=1 && shift ;;
	--full | --complet) full=1 && shift ;;
	--snmp) snmp=1 && shift ;;
	-h | --help) usage && exit 0 ;;
	*) fail "unknown option: $1 (see --help)" ;;
	esac
done
for i in $interfaces $include; do
	safe_text interface "$i" 32 name >/dev/null
done
# norm LIST : words separated by single spaces.
norm() {
	set -f
	# shellcheck disable=SC2086 # split on purpose
	set -- $1
	set +f
	printf '%s' "$*"
}
interfaces=$(norm "$interfaces")
networks=$(norm "$networks")
include=$(norm "$include")
if [ -z "$listen" ]; then
	if [ -n "$quick" ]; then listen=30; else listen=90; fi
fi

start=$(date +%s)
work=$(mktemp -d "${TMPDIR:-/tmp}/discovery.XXXXXX")
pids=
cleanup() {
	for p in $pids; do kill "$p" 2>/dev/null || true; done
	rm -rf -- "$work"
}
trap cleanup EXIT
trap 'exit 130' INT TERM
: >"$work/hosts"
: >"$work/names"
: >"$work/ports"
: >"$work/info"
: >"$work/remarks"
remark() { printf '%s\n' "$*" >>"$work/remarks"; }

root=
[ "$(id -u)" -eq 0 ] && root=1
[ -n "$root" ] || remark "Not run as root: no ARP sweep (arp-scan), no passive listening (tcpdump), no SYN or UDP scan. Run with sudo for a complete inventory."
missing=
for t in nmap arp-scan tcpdump nbtscan; do
	have "$t" || missing="$missing $t"
done
[ -z "$snmp" ] || have snmpget || missing="$missing snmpget"
[ -z "$missing" ] || remark "Missing tools (steps skipped):$missing."

# Shared awk functions: IPv4 addresses as numbers.
AWKLIB='
function ip2n(s,   a) { split(s, a, "."); return ((a[1] * 256 + a[2]) * 256 + a[3]) * 256 + a[4] }
function n2ip(n,   d, c, b) { d = n % 256; n = int(n / 256); c = n % 256; n = int(n / 256); b = n % 256; n = int(n / 256); return n "." b "." c "." d }
function base(n, p,   b) { b = 2 ^ (32 - p); return int(n / b) * b }
function overlap(n1, p1, n2, p2) { if (p2 < p1) p1 = p2; return base(n1, p1) == base(n2, p1) }
'

# cidr_ok CIDR : a.b.c.d/p, each byte up to 255, p from 1 to 32.
cidr_ok() {
	printf '%s\n' "$1" | awk -F'[./]' 'NF != 5 { exit 1 }
		{ for (i = 1; i <= 5; i++) if ($i !~ /^[0-9]+$/ || length($i) > 3) exit 1
		  for (i = 1; i <= 4; i++) if ($i > 255) exit 1
		  if ($5 < 1 || $5 > 32) exit 1 }'
}

# 1. Interfaces and networks
ip -d -o link show >"$work/links"
ip -4 -o addr show | awk '{ split($4, a, "/"); print $2, a[1], a[2] }' >"$work/addrs"

# eligible IF : Ethernet interface (VLAN included), up, not a tunnel nor a
# bridge or other virtual link.
eligible() {
	case $1 in lo | tun* | tap* | relais*) return 1 ;; esac
	awk -v i="$1" '{ n = $2; sub(/:$/, "", n); sub(/@.*/, "", n) }
		n == i { found = 1
			if ($0 !~ /link\/ether /) bad = 1
			if ($0 ~ / (wireguard|bridge|veth|dummy|vxlan|gretap|geneve|ipip|gre) / || $0 ~ / tun type /) bad = 1
			if ($0 !~ /[<,]UP[,>]/) bad = 1 }
		END { exit !(found && !bad) }' "$work/links"
}
selected=
excluded_count=0
if [ -n "$interfaces" ]; then
	for i in $interfaces; do
		grep -q "^$i " "$work/addrs" || fail "interface $i: no IPv4 address"
		case " $include " in *" $i "*) ;; *)
			eligible "$i" || fail "interface $i excluded (tunnel, WireGuard, virtual or down): use --include-interface $i to force it"
			;;
		esac
		selected="$selected $i"
	done
else
	for i in $(awk '{print $1}' "$work/addrs" | sort -u | tr '\n' ' '); do
		if eligible "$i"; then selected="$selected $i"; else excluded_count=$((excluded_count + 1)); fi
	done
fi
for i in $include; do
	case " $selected " in *" $i "*) ;; *)
		grep -q "^$i " "$work/addrs" || fail "interface $i: no IPv4 address"
		selected="$selected $i"
		;;
	esac
done
selected=$(norm "$selected")
[ -n "$selected" ] || fail "no Ethernet interface with an IPv4 address"
[ "$excluded_count" -eq 0 ] || remark "Tunnel, WireGuard and virtual interfaces are never scanned ($excluded_count skipped, with the networks routed through them)."

# Prefixes that belong to other interfaces (tunnels…): never swept.
ip -4 route show >"$work/routes"
{
	awk -v sel=" $selected " '$1 != "default" {
		for (k = 2; k < NF; k++) if ($k == "dev") d = $(k + 1)
		if (index(sel, " " d " ") == 0) { p = $1; if (p !~ /\//) p = p "/32"; print p } }' "$work/routes"
	awk -v sel=" $selected " 'index(sel, " " $1 " ") == 0 { print $2 "/" $3 }' "$work/addrs"
} | awk -F/ "$AWKLIB"'{ print ip2n($1), $2 }' >"$work/forbidden"

# Candidate networks: "iface network/prefix source-address local".
: >"$work/cand"
refused=0
if [ -n "$networks" ]; then
	for n in $networks; do
		cidr_ok "$n" || fail "network $n: CIDR expected (for example 192.0.2.0/24)"
		probe=$(printf '%s\n' "$n" | awk -F/ "$AWKLIB"'{ p = $2; b = base(ip2n($1), p); print n2ip(p >= 31 ? b : b + 1) }')
		route=$(ip -4 route get "$probe" 2>/dev/null | head -n1) || route=
		dev=$(printf '%s\n' "$route" | awk '{ for (k = 1; k < NF; k++) if ($k == "dev") print $(k + 1) }')
		src=$(printf '%s\n' "$route" | awk '{ for (k = 1; k < NF; k++) if ($k == "src") print $(k + 1) }')
		case " $selected " in *" $dev "*) ;; *)
			warn "network $n refused: routed through an excluded interface"
			refused=$((refused + 1))
			continue
			;;
		esac
		loc=1
		case $route in *" via "*) loc=0 ;; esac
		echo "$dev $n $src $loc" >>"$work/cand"
	done
else
	awk -v sel=" $selected " 'index(sel, " " $1 " ") { print $1, $2 "/" $3, $2, 1 }' "$work/addrs" >"$work/cand"
fi

# Sweep plan: "iface network sweep source local note"; /16 to /23 only on
# the local /24 without --full; never larger than a /16.
awk -v full="$full" "$AWKLIB"'
	FILENAME == ARGV[1] { fn[++nf] = $1; fp[nf] = $2; next }
	function free(n, p,   k) { for (k = 1; k <= nf; k++) if (overlap(n, p, fn[k], fp[k])) return 0; return 1 }
	{
		split($2, c, "/"); p = c[2]; b = base(ip2n(c[1]), p); net = n2ip(b) "/" p
		if (seen[net]++) next
		s = ip2n($3); sw = ""; note = ""
		if (!free(b, p)) note = "overlaps a tunnel or virtual interface"
		else if (p >= 24 || (full && p >= 16)) sw = net
		else note = (p < 16 ? "larger than /16" : "larger than /24, use --full")
		if (sw == "" && p < 24 && $3 != "" && base(s, p) == b && free(base(s, 24), 24)) {
			sw = n2ip(base(s, 24)) "/24"; note = note ", only the local " sw " was swept"
		}
		if (note == "overlaps a tunnel or virtual interface" && sw == "") { print "REFUSED", net; next }
		print $1, net, (sw == "" ? "-" : sw), $3, $4, note
	}' "$work/forbidden" "$work/cand" >"$work/plan"
if grep -q '^REFUSED ' "$work/plan"; then
	while read -r _ n; do
		warn "network $n refused: overlaps a tunnel or virtual interface"
	done <<EOF2
$(grep '^REFUSED ' "$work/plan")
EOF2
	refused=$((refused + $(grep -c '^REFUSED ' "$work/plan")))
	sed -i '/^REFUSED /d' "$work/plan"
fi
[ "$refused" -eq 0 ] || remark "$refused requested network(s) refused: routed through or overlapping an excluded interface."
awk '$3 != "-"' "$work/plan" | grep -q . || fail "no network left to scan"
nb=$(awk '$3 != "-"' "$work/plan" | wc -l)
ok 1 "$selected: $nb network(s) to sweep"

# 2. Box survey; the passive listening starts now and runs in the background.
box=$(hostname 2>/dev/null || cat /etc/hostname 2>/dev/null || echo "?")
for i in $selected; do
	ip -br addr show dev "$i" 2>/dev/null
done >"$work/box-ifaces"
awk -v sel=" $selected " '{ d = ""; for (k = 1; k < NF; k++) if ($k == "dev") d = $(k + 1) } index(sel, " " d " ")' "$work/routes" >"$work/box-routes"
gateway=$(awk '$1 == "default" { for (k = 1; k < NF; k++) if ($k == "via") { print $(k + 1); exit } }' "$work/box-routes")
dns=$(awk '$1 == "nameserver" { printf "%s%s", s, $2; s = ", " }' /etc/resolv.conf 2>/dev/null || true)
for i in $selected; do
	ip -4 neigh show dev "$i" 2>/dev/null | awk -v i="$i" '$2 == "lladdr" { print $1 "\t" tolower($3) "\t\tneigh\t" i }' >>"$work/hosts"
done
if [ -n "$root" ] && have tcpdump && [ "$listen" -gt 0 ]; then
	for i in $selected; do
		timeout "$listen" tcpdump -i "$i" -p -nn -s 1500 -U -Z root -w "$work/listen-$i.pcap" \
			'ether proto 0x88cc or ether dst 01:00:0c:cc:cc:cc or udp port 67 or udp port 68 or udp port 5353 or udp port 3702' \
			>/dev/null 2>"$work/listen-$i.err" &
		pids="$pids $!"
	done
	listening=1
else
	listening=
fi
# Multicast service discovery (mDNS, WS-Discovery) while listening: the
# WS-Discovery answers are read from the capture.
bpids=
if have nmap && [ -n "$root" ]; then
	for i in $selected; do
		nmap -e "$i" -T3 --script broadcast-dns-service-discovery,broadcast-wsdd-discover \
			>"$work/multicast-$i.txt" 2>>"$work/errors" &
		bpids="$bpids $!"
	done
	pids="$pids $bpids"
fi
ok 2 "$box"

# nmap_xml SOURCE IFACE : reads nmap -oX on stdin, appends hosts, names and
# ports.
nmap_xml() {
	awk -v src="$1" -v ifc="$2" -v H="$work/hosts" -v N="$work/names" -v P="$work/ports" '
		function attr(k,   s) { if (!match($0, k "=\"[^\"]*\"")) return ""; return substr($0, RSTART + length(k) + 2, RLENGTH - length(k) - 3) }
		/<host[ >]/ { ip = ""; mac = ""; ven = ""; nm = ""; np = 0; up = 1 }
		/<status state=/ { up = ($0 ~ /state="up"/) }
		/addrtype="ipv4"/ { ip = attr("addr") }
		/addrtype="mac"/ { mac = tolower(attr("addr")); ven = attr("vendor") }
		/<hostname / && /type="PTR"/ { nm = attr("name") }
		/<port / && /<state state="open"/ { pp[++np] = attr("portid") "/" attr("protocol") }
		/<\/host>/ {
			if (ip == "" || !up) next
			if (src != "ports") print ip "\t" mac "\t" ven "\t" src "\t" ifc >>H
			if (nm != "") print ip "\t" nm "\tDNS" >>N
			for (k = 1; k <= np; k++) print ip "\t" pp[k] >>P
		}'
}

# 3. Hosts: arp-scan on local networks, nmap -sn, ARP table.
for i in $selected; do
	if [ -n "$root" ] && have arp-scan; then
		awk -v i="$i" '$1 == i && $3 != "-" && $5 == 1 { print $3, $4 }' "$work/plan" | while read -r sw src; do
			arp-scan -I "$i" -x -g --retry=2 --arpspa="$src" "$sw" 2>>"$work/errors" |
				awk -F'\t' -v i="$i" '$1 ~ /^[0-9.]+$/ { v = $3; if (v ~ /^\(Unknown/) v = ""; print $1 "\t" tolower($2) "\t" v "\tarp-scan\t" i }' >>"$work/hosts" || true
		done
	fi
	if have nmap; then
		# arp-scan already covers large local networks: nmap -sn only up to a /24 there.
		targets=$(awk -v i="$i" -v arp="$([ -n "$root" ] && have arp-scan && echo 1)" '$1 == i && $3 != "-" {
			split($3, c, "/"); if (arp && $5 == 1 && c[2] < 24) next; printf "%s ", $3 }' "$work/plan")
		if [ -n "$targets" ]; then
			# shellcheck disable=SC2086 # one word per network
			nmap -sn -T3 --max-rate 100 --max-retries 1 -e "$i" -oX - $targets 2>>"$work/errors" | nmap_xml ping "$i" || true
		fi
	fi
	ip -4 neigh show dev "$i" 2>/dev/null | awk -v i="$i" '$2 == "lladdr" { print $1 "\t" tolower($3) "\t\tneigh\t" i }' >>"$work/hosts"
done
awk '{ print $2 }' "$work/addrs" | sort -u >"$work/self"
awk -F'\t' 'FNR == NR { self[$1] = 1; next } !self[$1] && !seen[$1]++ { print $1 "\t" $5 }' "$work/self" "$work/hosts" >"$work/live"
nlive=$(wc -l <"$work/live")
ok 3 "$nlive host(s)"

# 4. Short list of ports, polite rate, no version detection.
if [ -n "$quick" ]; then
	tcp=22,23,80,443,554
else
	tcp=22,23,80,443,445,502,554,3389,5000,5001,8000,8080,8443,9100,37777
fi
if have nmap && [ "$nlive" -gt 0 ]; then
	for i in $selected; do
		awk -F'\t' -v i="$i" '$2 == i { print $1 }' "$work/live" >"$work/targets-$i"
		[ -s "$work/targets-$i" ] || continue
		if [ -n "$root" ] && [ -n "$snmp" ]; then
			set -- -sS -sU -p "T:$tcp,U:161"
		elif [ -n "$root" ]; then
			set -- -sS -p "T:$tcp"
		else
			set -- -sT -p "$tcp"
		fi
		nmap -Pn -T3 --max-rate 100 --max-retries 1 --host-timeout 120s -e "$i" "$@" \
			-oX - -iL "$work/targets-$i" 2>>"$work/errors" | nmap_xml ports "$i" || true
	done
fi
[ -n "$snmp" ] || remark "161/udp (SNMP) not probed: use --snmp for a read-only query with the public community."
ok 4 "$(cut -f1 "$work/ports" | sort -u | wc -l) host(s) with open ports"

# 5. Names and identification: multicast discovery, NetBIOS, SNMP.
for p in $bpids; do wait "$p" 2>/dev/null || true; done
for i in $selected; do
	[ -s "$work/multicast-$i.txt" ] || continue
	# mDNS: "N/tcp service" then "Address=IP …" lines; WS-Discovery: an
	# address line, then "Type: …".
	awk '
		function v4(s) { return s ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ }
		/^\| broadcast-wsdd-discover:/ { s = "wsdd"; next }
		/^\| broadcast-dns-service-discovery:/ { s = "mdns"; next }
		/^[^|]/ { s = "" }
		s == "mdns" && /^\|_? +[0-9]+\/(tcp|udp) / { svc = $NF; next }
		s == "mdns" && /Address=/ { l = $0; sub(/.*Address=/, "", l); n = split(l, a, " "); for (k = 1; k <= n; k++) if (v4(a[k]) && svc != "") print a[k] "\tmDNS\t" svc; next }
		s == "wsdd" && NF == 2 && v4($NF) { ip = $NF; next }
		s == "wsdd" && ip != "" && /Type:/ { l = $0; sub(/.*Type: */, "", l); if (l ~ /NetworkVideoTransmitter/) l = "ONVIF video"; print ip "\tWS-Discovery\t" l }' \
		"$work/multicast-$i.txt" >>"$work/info" || true
done
cut -f1 "$work/live" >"$work/all-targets"
if have nbtscan && [ -s "$work/all-targets" ]; then
	nbtscan -q -s '|' -f "$work/all-targets" 2>>"$work/errors" |
		awk -F'|' '{ n = $2; gsub(/^ +| +$/, "", n); if ($1 ~ /^[0-9.]+$/ && n != "") print $1 "\t" n "\tNetBIOS" }' >>"$work/names" || true
fi
if [ -n "$snmp" ] && have snmpget; then
	if [ -n "$root" ]; then
		awk -F'\t' '$2 == "161/udp" { print $1 }' "$work/ports" | sort -u >"$work/snmp-targets"
	else
		cp "$work/all-targets" "$work/snmp-targets"
	fi
	while read -r a; do
		r=$(snmpget -v2c -c public -t 1 -r 1 -Oqv "$a" 1.3.6.1.2.1.1.5.0 1.3.6.1.2.1.1.1.0 2>/dev/null) || continue
		printf '%s\n' "$r" | awk -v a="$a" -v N="$work/names" -v I="$work/info" '
			{ gsub(/^"|"$/, ""); gsub(/[\r\t]/, " ") }
			NR == 1 && $0 != "" { print a "\t" $0 "\tSNMP" >>N }
			NR == 2 && $0 != "" { print a "\tSNMP\t" substr($0, 1, 120) >>I }'
	done <"$work/snmp-targets"
fi
ok 5 "$(cut -f1 "$work/names" | sort -u | wc -l) host(s) named so far"

# 6. Passive listening: LLDP, CDP, DHCP, mDNS.
: >"$work/neighbors"
: >"$work/dhcp"
: >"$work/macnames"
if [ -n "$listening" ]; then
	for p in $pids; do wait "$p" 2>/dev/null || true; done
	pids=
	for i in $selected; do
		f=$work/listen-$i.pcap
		[ -s "$f" ] || continue
		tcpdump -r "$f" -nn -e -v 'ether proto 0x88cc' 2>/dev/null | awk -v i="$i" '
			function flush() { if (name != "" || port != "") print "LLDP\t" i "\t" name "\t" port "\t" pdesc "\t" vlan "\t" mgmt "\t" descr "\t" caps; name = port = pdesc = vlan = mgmt = descr = caps = "" }
			/^[0-9]/ { flush(); nx = ""; next }
			nx == "port" { port = $0; sub(/.*\): /, "", port); nx = ""; next }
			nx == "descr" { descr = $0; gsub(/^[ \t]+|[ \t]+$/, "", descr); nx = ""; next }
			/Port ID TLV/ { nx = "port"; next }
			/System Description TLV/ { nx = "descr"; next }
			/System Name TLV/ { name = $0; sub(/.*length [0-9]+: /, "", name); next }
			/Port Description TLV/ { pdesc = $0; sub(/.*length [0-9]+: /, "", pdesc); next }
			/AFI IPv4/ && mgmt == "" { mgmt = $NF; next }
			/port vlan id \(PVID\)/ { vlan = $NF; next }
			/Enabled Capabilities/ { caps = $0; sub(/.*Capabilities \[/, "", caps); sub(/\].*/, "", caps); next }
			END { flush() }' >>"$work/neighbors"
		tcpdump -r "$f" -nn -e -v 'ether dst 01:00:0c:cc:cc:cc' 2>/dev/null | awk -v i="$i" '
			function q(s) { sub(/.*bytes: */, "", s); gsub(/^'"'"'|'"'"'$/, "", s); return s }
			function t(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
			function flush() { if (name != "") print "CDP\t" i "\t" (sys != "" ? sys : name) "\t" port "\t\t" vlan "\t" mgmt "\t" t(plat) "\t" caps; name = sys = port = vlan = mgmt = plat = caps = "" }
			/^[0-9]/ { flush(); next }
			/Device-ID \(0x01\)/ { name = q($0); next }
			/System Name \(0x14\)/ { sys = q($0); next }
			/Port-ID \(0x03\)/ { port = q($0); next }
			/Platform \(0x06\)/ { plat = q($0); next }
			/Capability \(0x04\)/ { caps = $0; sub(/.*\): */, "", caps); next }
			/Native VLAN ID/ { vlan = $NF; next }
			mgmt == "" && match($0, /IPv4 \([0-9]+\) [0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/) { l = substr($0, RSTART, RLENGTH); mgmt = l; sub(/.* /, "", mgmt); next }
			END { flush() }' >>"$work/neighbors"
		tcpdump -r "$f" -nn -e -v 'udp port 67 or udp port 68' 2>/dev/null | awk -v D="$work/dhcp" -v M="$work/macnames" '
			/^[0-9]/ { mac = "" }
			/Client-Ethernet-Address/ { mac = tolower($2) }
			/Server-ID \(54\)/ { print $NF >>D }
			/Hostname \(12\)/ && mac != "" { n = $0; sub(/.*: */, "", n); gsub(/"/, "", n); if (n != "") print mac "\t" n "\tDHCP" >>M }'
		# mDNS: host names from probes and answers (ANY ?, PTR, SRV), device
		# names from service instances ("AXIS P3275-LV._http._tcp.local.").
		tcpdump -r "$f" -nn 'udp port 5353' 2>/dev/null | awk -v N="$work/names" -v I="$work/info" '
			{ s = ""; for (k = 1; k < NF; k++) if ($k == ">") { s = $(k - 1); break } }
			s !~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+\.5353$/ { next }
			{
				sub(/\.5353$/, "", s)
				n = split($0, part, /ANY \(Q[UM]\)\? |PTR |SRV /)
				for (k = 2; k <= n; k++) {
					x = part[k]
					if (x ~ /^\(/ || !(j = index(x, ".local."))) continue
					x = substr(x, 1, j - 1)
					if (j = index(x, "._")) {
						inst = substr(x, 1, j - 1); svc = substr(x, j + 2); sub(/\._(tcp|udp)$/, "", svc)
						if (inst ~ /^_/ || svc !~ /^(http|axis-video|ipp|printer|device-info|workstation|smb|airplay|googlecast)$/) continue
						sub(/ \([0-9]+\)$/, "", inst); sub(/ - [0-9A-Fa-f]+$/, "", inst); sub(/ \[[0-9a-f:]+\]$/, "", inst)
						if (inst != "") print s "\tname\t" substr(inst, 1, 40) >>I
					} else if (x !~ / / && x != "") print s "\t" x ".local\tmDNS" >>N
				}
			}'
		# WS-Discovery answers (ONVIF cameras): model and name from the scopes.
		tcpdump -r "$f" -nn -A 'udp src port 3702' 2>/dev/null | awk -v I="$work/info" '
			function dec(s) { gsub(/%20/, " ", s); gsub(/[|\t]/, " ", s); return substr(s, 1, 40) }
			/^[0-9][0-9]:[0-9][0-9]:/ && / IP / { s = ""; for (k = 1; k < NF; k++) if ($k == ">") { s = $(k - 1); sub(/\.[0-9]+$/, "", s) } next }
			s != "" {
				if (/NetworkVideoTransmitter/) print s "\tWS-Discovery\tONVIF video" >>I
				l = $0
				while (match(l, /onvif:\/\/www\.onvif\.org\/(hardware|name)\/[^ <"]+/)) {
					v = substr(l, RSTART, RLENGTH); l = substr(l, RSTART + RLENGTH)
					sub(/.*\//, "", v); print s "\tname\t" dec(v) >>I
				}
			}'
	done
	sort -u -o "$work/neighbors" "$work/neighbors"
	ok 6 "$(wc -l <"$work/neighbors") LLDP/CDP neighbor(s), $(sort -u "$work/dhcp" | wc -l) DHCP server(s)"
else
	remark "No passive listening (needs root and tcpdump): LLDP/CDP neighbor and DHCP servers unknown."
	ok 6 "skipped"
fi

# 7. Report.
oui=
for f in /usr/share/arp-scan/ieee-oui.txt /usr/share/nmap/nmap-mac-prefixes; do
	[ -r "$f" ] && oui=$f && break
done
awk -F'\t' -v gw="$gateway" -v OUI="$oui" -v SELF="$work/self" "$AWKLIB"'
	BEGIN {
		while ((getline l < SELF) > 0) self[l] = 1
	}
	FILENAME ~ /\/hosts$/ {
		if ($1 in self) next
		if (!($1 in mac) || (mac[$1] == "" && $2 != "")) mac[$1] = $2
		if (ven[$1] == "" && $3 != "") ven[$1] = $3
		order[$1] = 1; next
	}
	FILENAME ~ /\/macnames$/ { if (!($1 in mname)) mname[$1] = $2; next }
	FILENAME ~ /\/names$/ { addname($1, $2); next }
	FILENAME ~ /\/ports$/ { if (!(($1, $2) in pseen)) { pseen[$1, $2] = 1; ports[$1] = ports[$1] " " $2 } next }
	FILENAME ~ /\/info$/ {
		info[$1] = info[$1] " " $2 ": " $3
		v = $3; gsub(/[|\t]/, " ", v)
		if (!(($1, $2, v) in iseen)) { iseen[$1, $2, v] = 1; det[$1, $2] = det[$1, $2] == "" ? v : det[$1, $2] ", " v }
		next
	}
	FILENAME ~ /\/neighbors$/ { if ($7 != "") { nb[$7] = 1; addname($7, $3) } next }
	FILENAME ~ /\/dhcp$/ { dh[$1] = 1; next }
	function addname(ip, n) {
		gsub(/[|\t]/, " ", n); n = substr(n, 1, 60)
		if (n == "" || ((ip, n) in nseen)) return
		nseen[ip, n] = 1; names[ip] = names[ip] == "" ? n : names[ip] ", " n
	}
	function has(ip, p) { return index(ports[ip] " ", " " p " ") > 0 }
	function sortports(s,   a, n, k, j, t, r) {
		n = split(s, a, " ")
		for (k = 2; k <= n; k++) for (j = k; j > 1 && a[j - 1] + 0 > a[j] + 0; j--) { t = a[j]; a[j] = a[j - 1]; a[j - 1] = t }
		for (k = 1; k <= n; k++) r = r (k > 1 ? ", " : "") a[k]
		return r
	}
	function details(ip,   r, k, n, kinds) {
		n = split("name WS-Discovery SNMP mDNS", kinds, " ")
		for (k = 1; k <= n; k++) if ((ip, kinds[k]) in det)
			r = r (r == "" ? "" : "; ") (kinds[k] == "name" ? "" : kinds[k] ": ") det[ip, kinds[k]]
		return r == "" ? "-" : substr(r, 1, 100)
	}
	function kind(ip,   t) {
		t = tolower(ven[ip] " " names[ip] " " info[ip])
		if (ip == gw) return "Router (default gateway)"
		if (ip in nb) return "Switch (LLDP/CDP neighbor)"
		if (t ~ /nvr|dvr|recorder/) return "NVR / video recorder"
		if (t ~ /networkvideotransmitter|rtsp|axis-video/ || has(ip, "554/tcp")) return "IP camera"
		if (t ~ /hikvision|dahua|axis comm|hanwha|samsung techwin|uniview|vivotek|mobotix|avigilon|pelco|milesight|reolink|amcrest|bosch security/) return "IP camera (by vendor)"
		if (has(ip, "9100/tcp") || t ~ /printdevicetype|ipp|printer|pdl-datastream/) return "Printer"
		if (has(ip, "502/tcp")) return "PLC / Modbus device"
		if ((has(ip, "5000/tcp") || has(ip, "5001/tcp")) && t ~ /synology|qnap/) return "NAS"
		if (has(ip, "3389/tcp") || (has(ip, "445/tcp") && t !~ /synology|qnap/)) return "Windows PC / server"
		if (t ~ /cisco|aruba|hewlett packard enterprise|netgear|tp-link|d-link|zyxel|ubiquiti|juniper|allied telesis|mikrotik|ruckus|extreme networks|fortinet|edgecore/) return "Network device"
		if (t ~ /raspberry/) return "Raspberry Pi"
		if (t ~ /apple/) return "Apple device"
		if (substr(mac[ip], 2, 1) ~ /[26ae]/) return "Phone / laptop (random MAC)"
		if (has(ip, "22/tcp")) return "Linux / embedded (SSH)"
		return "Unknown"
	}
	END {
		if (OUI != "") {
			for (ip in order) if (ven[ip] == "" && mac[ip] != "") { p = toupper(substr(mac[ip], 1, 8)); gsub(/:/, "", p); want[p] = 1 }
			while ((getline l < OUI) > 0) { p = toupper(substr(l, 1, 6)); if (p in want) { v = substr(l, 8); gsub(/^[ \t]+/, "", v); oven[p] = v } }
		}
		for (ip in order) {
			if (mac[ip] != "" && (mac[ip] in mname)) addname(ip, mname[mac[ip]])
			v = ven[ip]
			if (v == "" && mac[ip] != "") { p = toupper(substr(mac[ip], 1, 8)); gsub(/:/, "", p); v = oven[p] }
			if (v == "" && substr(mac[ip], 2, 1) ~ /[26ae]/) v = "(random MAC)"
			gsub(/[|\t]/, " ", v)
			print ip "\t" (mac[ip] == "" ? "-" : mac[ip]) "\t" (v == "" ? "-" : substr(v, 1, 40)) "\t" (names[ip] == "" ? "-" : names[ip]) "\t" kind(ip) "\t" (ports[ip] == "" ? "-" : sortports(ports[ip])) "\t" details(ip)
		}
	}' "$work/hosts" "$work/macnames" "$work/names" "$work/ports" "$work/info" "$work/neighbors" "$work/dhcp" |
	sort -t. -k1,1n -k2,2n -k3,3n -k4,4n >"$work/table"
ndev=$(wc -l <"$work/table")

v6=0
for i in $selected; do
	n=$(ip -6 neigh show dev "$i" 2>/dev/null | grep -c lladdr || true)
	v6=$((v6 + n))
done
[ "$v6" -eq 0 ] || remark "$v6 IPv6 neighbor(s) in the neighbor table: IPv6 is not swept (IPv4 only)."
awk '$6 != "" { $1 = $1; print }' "$work/plan" | while read -r i net sw src loc note; do
	remark "$net ($i): $note."
done
[ -z "$full" ] && awk '$3 != "-"' "$work/plan" | awk '{ split($2, c, "/"); if (c[2] < 24) f = 1 } END { exit !f }' &&
	remark "Full sweep of the networks larger than /24: run again with --full (longer)."
[ -z "$quick" ] || remark "Quick mode: $listen s of passive listening, ports $tcp only."

mode=normal
[ -z "$quick" ] || mode=quick
[ -z "$full" ] || mode="$mode, full"
[ -z "$snmp" ] || mode="$mode, SNMP"
finish=$(date +%s)
elapsed=$((finish - start))

if [ -z "$output" ]; then
	name=discovery-$(date +%Y%m%d-%H%M%S).md
	if [ -d /var/lib/relais/rapports ] && [ -w /var/lib/relais/rapports ]; then
		output=/var/lib/relais/rapports/$name
	elif [ -d /var/lib/relais ] && [ -w /var/lib/relais ] && mkdir /var/lib/relais/rapports 2>/dev/null; then
		chown --reference=/var/lib/relais /var/lib/relais/rapports 2>/dev/null || true
		output=/var/lib/relais/rapports/$name
	else
		output=./$name
	fi
fi
dir=$(dirname -- "$output")
[ -d "$dir" ] && [ -w "$dir" ] || fail "cannot write in $dir"
tmp=$(mktemp "$dir/.discovery.XXXXXX")

{
	echo "# Network discovery — $box"
	echo
	echo "- Date: $(date '+%Y-%m-%d %H:%M %Z')"
	echo "- Box: $box"
	echo "- Mode: $mode"
	echo "- Duration: $((elapsed / 60)) min $((elapsed % 60)) s"
	echo "- Interfaces scanned: $selected"
	echo "- Devices found: $ndev"
	echo
	echo "## Box"
	echo
	echo "| Interface | State | Addresses |"
	echo "|---|---|---|"
	awk '{ i = $1; s = $2; $1 = $2 = ""; sub(/^ +/, ""); print "| " i " | " s " | " $0 " |" }' "$work/box-ifaces"
	echo
	echo "- Default gateway: ${gateway:--}"
	echo "- DNS servers: ${dns:--}"
	echo
	echo "Routes:"
	echo
	echo '```'
	cat "$work/box-routes"
	echo '```'
	echo
	echo "## Networks"
	echo
	echo "| Interface | Network | Swept | Note |"
	echo "|---|---|---|---|"
	awk '{ i = $1; n = $2; s = $3; $1 = $2 = $3 = $4 = $5 = ""; sub(/^ +/, ""); print "| " i " | " n " | " s " | " ($0 == "" ? "-" : $0) " |" }' "$work/plan"
	echo
	echo "## Switch port (LLDP/CDP neighbor)"
	echo
	if [ -s "$work/neighbors" ]; then
		echo "| Protocol | Interface | Switch | Port | Port description | VLAN | Management IP | Platform | Capabilities |"
		echo "|---|---|---|---|---|---|---|---|---|"
		awk -F'\t' '{ for (k = 1; k <= 9; k++) { gsub(/\|/, "/", $k); if ($k == "") $k = "-" }
			print "| " $1 " | " $2 " | " $3 " | " $4 " | " $5 " | " ($6 == "-" ? "-" : "VLAN " $6) " | " $7 " | " substr($8, 1, 60) " | " $9 " |" }' "$work/neighbors"
		echo
		echo "The box is plugged into the port of the neighbor with switch capabilities; other lines are devices whose frames reach the box (an access point, a hub, or a switch that forwards CDP/LLDP)."
	elif [ -n "$listening" ]; then
		echo "No LLDP or CDP frame received during the $listen s listening window."
	else
		echo "Not listened (see remarks)."
	fi
	echo
	echo "## DHCP servers seen"
	echo
	if [ -s "$work/dhcp" ]; then
		sort "$work/dhcp" | uniq -c | awk '{ print "- DHCP server " $2 " (" $1 " reply/replies)" }'
	elif [ -n "$listening" ]; then
		echo "None during the $listen s listening window."
	else
		echo "Not listened (see remarks)."
	fi
	echo
	echo "## Devices ($ndev)"
	echo
	echo "| IP | MAC | Vendor | Name | Probable type | Open ports | Details |"
	echo "|---|---|---|---|---|---|---|"
	awk -F'\t' '{ print "| " $1 " | " $2 " | " $3 " | " $4 " | " $5 " | " $6 " | " $7 " |" }' "$work/table"
	echo
	echo "## Remarks"
	echo
	if [ -s "$work/remarks" ]; then
		sed 's/^/- /' "$work/remarks"
	else
		echo "- None."
	fi
} >"$tmp"
chmod 640 "$tmp"
case $output in /var/lib/relais/*) chown --reference="$dir" "$tmp" 2>/dev/null || true ;; esac
mv -f -- "$tmp" "$output"

echo "Report: $output"
if [ -n "${RELAIS_AIDE:-}" ]; then
	cat "$output"
	relais_deposer "$output" || fail "report written ($output) but not sent to the hub"
fi
ok 7 "$ndev device(s) — $output"
