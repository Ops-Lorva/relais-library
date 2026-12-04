#!/bin/sh
# Inventory (Cisco IOS / IOS-XE): software, hardware, neighbours and
# interfaces summarised in a Markdown report, sent to the hub
# (relais_deposer). Read-only.
set -eu
LC_ALL=C
export LC_ALL
exec 3>&1
. "${RELAIS_AIDE:?RELAIS_AIDE missing: helper library not found}"

current=1
ok() { echo "@etape $1 ok ${2:-}" >&3; current=$(($1 + 1)); }
fail() { echo "@etape $current ko $*" >&3; echo "$*" >&2; exit 1; }

# cmd LINE [TIMEOUT] [DISPLAY] : sends a command, returns the output up to
# the prompt, without the echo of the command (its first line). With DISPLAY
# (the line holds a secret, masked), the line goes through
# relais_envoyer_secret and only DISPLAY appears in the messages.
cmd() {
	if [ -n "${3:-}" ]; then
		relais_envoyer_secret "$1"
	else
		relais_envoyer "$1"
	fi
	_r=$(relais_attendre_invite '[>#] *$' "${2:-60}") || fail "no answer from the device to « ${3:-$1} »"
	printf '%s\n' "$_r" | sed 1d
}

# read_out COMMAND FILE : output of COMMAND in FILE, without the prompt
# (last line); returns 1 if the platform does not know the command.
read_out() {
	_c=$(cmd "$1" 120)
	printf '%s\n' "$_c" | sed '$d' >"$2"
	! grep -q -e '^% Invalid input' -e '^% Incomplete command' "$2"
}

# cell TEXT : TEXT for a Markdown table cell (« | » replaced, « - » if empty).
cell() { printf '%s' "${1:--}" | tr '|' '/'; }

# 1. Device
relais_connect acces || fail "cannot connect to the device ($RELAIS_CONNEXION)"
cmd "terminal length 0" >/dev/null
ok 1

# 2. System
read_out "show version" version.txt || fail "show version refused by the device"
hote=$(awk '/ uptime is / {print $1; exit}' version.txt | tr -cd 'A-Za-z0-9._-')
hote=${hote:-device}
logiciel=$(grep -m1 '^Cisco IOS Software' version.txt || grep -m1 'Version' version.txt || true)
logiciel=$(printf '%s\n' "$logiciel" | sed -n 's/.*Version \([^ ,]*\).*/\1/p')
uptime=$(sed -n 's/^.* uptime is //p' version.txt | head -n1)
modele=$(sed -n 's/^Model [Nn]umber *: *//p' version.txt | head -n1)
serie=$(sed -n 's/^System [Ss]erial [Nn]umber *: *//p' version.txt | head -n1)
[ -n "$serie" ] || serie=$(sed -n 's/^Processor board ID *//p' version.txt | head -n1)
ok 2 "$hote, ${logiciel:-version not found}"

# 3. Hardware: « NAME: …, DESCR: … » then « PID: …, VID: …, SN: … ».
if read_out "show inventory" inventory.txt; then
	awk '
		function champ(l, k,   v) {
			if (!match(l, k ": *\"[^\"]*\"") && !match(l, k ": *[^,]*")) return ""
			v = substr(l, RSTART, RLENGTH); sub("^" k ": *", "", v); gsub(/"/, "", v); gsub(/ +$/, "", v)
			return v
		}
		/^NAME:/ { nom = champ($0, "NAME"); descr = champ($0, "DESCR") }
		/^PID:/ { printf "%s\t%s\t%s\t%s\t%s\n", nom, descr, champ($0, "PID"), champ($0, "VID"), champ($0, "SN") }
	' inventory.txt >modules.tsv
else
	: >modules.tsv
fi
[ -n "$modele" ] || modele=$(awk -F'\t' 'NR == 1 {print $3}' modules.tsv)
ok 3 "$(wc -l <modules.tsv | tr -d ' ') item(s), ${modele:-model not found}"

# 4. Neighbours: protocol, local port, name, remote port, platform, address.
: >voisins.tsv
remarques=
if read_out "show cdp neighbors detail" cdp.txt; then
	awk '
		function sortir() { if (nom != "") printf "CDP\t%s\t%s\t%s\t%s\t%s\n", local, nom, distant, plateforme, ip; nom = local = distant = plateforme = ip = "" }
		/^-+$/ { sortir(); next }
		/^Device ID:/ { sub(/^Device ID: */, ""); nom = $0 }
		/IP address:/ && ip == "" { sub(/.*IP address: */, ""); ip = $0 }
		/^Platform:/ { p = $0; sub(/^Platform: */, "", p); sub(/, *Capabilities:.*/, "", p); plateforme = p }
		/^Interface:/ {
			l = $0; sub(/^Interface: */, "", l); sub(/,.*/, "", l); local = l
			d = $0; sub(/.*Port ID \(outgoing port\): */, "", d); sub(/ +$/, "", d); distant = d
		}
		END { sortir() }
	' cdp.txt >>voisins.tsv
	grep -q '^CDP' voisins.tsv || remarques="${remarques}No CDP neighbour.
"
else
	remarques="${remarques}show cdp neighbors detail: $(grep -m1 '^%' cdp.txt)
"
fi
read_out "show lldp neighbors detail" lldp.txt || true
if grep -q '^% ' lldp.txt; then
	remarques="${remarques}show lldp neighbors detail: $(grep -m1 '^%' lldp.txt | sed 's/^% *//')
"
else
	awk '
		function sortir() { if (local != "") printf "LLDP\t%s\t%s\t%s\t%s\t%s\n", local, nom, distant, descr, ip; local = nom = distant = descr = ip = ""; dans = 0 }
		/^-+$/ || /^Total entries/ { sortir(); next }
		dans { if ($0 ~ /^ *$/) { dans = 0 } else if (descr == "") { d = $0; sub(/^ +/, "", d); descr = d }; next }
		/^Local Intf:/ { sub(/^Local Intf: */, ""); local = $0 }
		/^Port id:/ { sub(/^Port id: */, ""); distant = $0 }
		/^System Name:/ { sub(/^System Name: */, ""); nom = $0 }
		/^System Description:/ { dans = 1 }
		/^ *IP: / && ip == "" { sub(/^ *IP: */, ""); ip = $0 }
		END { sortir() }
	' lldp.txt >>voisins.tsv
fi
ok 4 "$(wc -l <voisins.tsv | tr -d ' ') neighbour(s)"

# 5. Interfaces: switch ports, or IP interfaces on a router.
if read_out "show interfaces status" status.txt; then
	vue=ports
	awk 'NR > 1 && NF >= 6 {
		# Name may hold spaces or be empty: the columns are read from the right
		# (Status Vlan Duplex Speed Type…), the status being a known word.
		for (i = 2; i <= NF; i++) if ($i ~ /^(connected|notconnect|err-disabled|disabled|inactive|monitoring|suspended|sfpAbsent|xcvrAbsen|noOperMem)$/) break
		if (i > NF) next
		nom = ""; for (k = 2; k < i; k++) nom = nom (nom == "" ? "" : " ") $k
		type = ""; for (k = i + 4; k <= NF; k++) type = type (type == "" ? "" : " ") $k
		printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\n", $1, nom, $i, $(i + 1), $(i + 2), $(i + 3), type
	}' status.txt >interfaces.tsv
	resume=$(awk -F'\t' '
		$3 == "connected" { c++ } $3 == "notconnect" { n++ } $3 == "err-disabled" { e++ } $3 == "disabled" { d++ }
		END { printf "%d connected, %d not connected, %d err-disabled, %d disabled", c, n, e, d }' interfaces.tsv)
else
	vue=ip
	read_out "show ip interface brief" brief.txt || fail "neither show interfaces status nor show ip interface brief on this device"
	awk 'NR > 1 && NF >= 6 {
		etat = $5; proto = $NF
		if ($5 == "administratively") etat = "administratively down"
		printf "%s\t%s\t%s\t%s\n", $1, $2, etat, proto
	}' brief.txt >interfaces.tsv
	resume=$(awk -F'\t' '
		$3 == "up" { u++ } $3 == "down" { d++ } $3 == "administratively down" { a++ }
		END { printf "%d up, %d down, %d administratively down", u, d, a }' interfaces.tsv)
fi
ok 5 "$resume"

# 6. Report
rapport=$hote-$(date +%Y%m%d-%H%M)-inventory.md
{
	echo "# Inventory — $hote"
	echo
	echo "- Date: $(date '+%Y-%m-%d %H:%M %Z')"
	echo "- Connection: $RELAIS_CONNEXION"
	echo
	echo "## System"
	echo
	echo "| | |"
	echo "|---|---|"
	echo "| Host name | $(cell "$hote") |"
	echo "| Software | $(cell "$logiciel") |"
	echo "| Model | $(cell "$modele") |"
	echo "| Serial number | $(cell "$serie") |"
	echo "| Uptime | $(cell "$uptime") |"
	echo
	echo "## Hardware"
	echo
	if [ -s modules.tsv ]; then
		echo "| Name | Description | PID | VID | Serial number |"
		echo "|---|---|---|---|---|"
		awk -F'\t' '{ for (k = 1; k <= 5; k++) { gsub(/\|/, "/", $k); if ($k == "") $k = "-" }
			print "| " $1 " | " $2 " | " $3 " | " $4 " | " $5 " |" }' modules.tsv
	else
		echo "show inventory not available on this device."
	fi
	echo
	echo "## Neighbours"
	echo
	if [ -s voisins.tsv ]; then
		echo "| Protocol | Local port | Neighbour | Neighbour port | Platform | Address |"
		echo "|---|---|---|---|---|---|"
		awk -F'\t' '{ for (k = 1; k <= 6; k++) { gsub(/\|/, "/", $k); if ($k == "") $k = "-" }
			print "| " $1 " | " $2 " | " $3 " | " $4 " | " substr($5, 1, 60) " | " $6 " |" }' voisins.tsv
		echo
	fi
	[ -z "$remarques" ] || printf '%s' "$remarques" | sed 's/^/- /'
	echo
	echo "## Interfaces"
	echo
	echo "$resume."
	echo
	if [ "$vue" = ports ]; then
		echo "| Port | Name | Status | VLAN | Duplex | Speed | Type |"
		echo "|---|---|---|---|---|---|---|"
		awk -F'\t' '{ for (k = 1; k <= 7; k++) { gsub(/\|/, "/", $k); if ($k == "") $k = "-" }
			print "| " $1 " | " $2 " | " $3 " | " $4 " | " $5 " | " $6 " | " $7 " |" }' interfaces.tsv
	else
		echo "| Interface | IP address | Status | Protocol |"
		echo "|---|---|---|---|"
		awk -F'\t' '{ print "| " $1 " | " $2 " | " $3 " | " $4 " |" }' interfaces.tsv
	fi
} >"$rapport"
cat "$rapport"
relais_deposer "$rapport" || fail "report written ($rapport) but not sent to the hub"
ok 6 "$rapport"
