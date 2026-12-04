# Tests de network/scripts/discovery.
# tcpdump, nbtscan, snmpget, id) sont remplacés par des faux, posés dans
# $FAUX_DIR/bin, qui notent leurs appels dans $FAUX_DIR/journal et rendent
# des sorties enregistrées. Réseau factice : eth0 porte 192.0.2.10/24,
# 198.51.100.10/24 et 172.16.5.10/16 ; vpn0 (WireGuard), tun1 et docker0
# (pont) portent des adresses mais doivent être ignorées.
. "$(dirname "$0")/outils.sh"
S=network/scripts/discovery

# faux_outils : crée les faux outils dans $FAUX_DIR/bin.
faux_outils() {
	B=$FAUX_DIR/bin
	mkdir -p "$B"

	cat >"$B/id" <<'SH'
#!/bin/sh
[ "$1" = -u ] && { echo "${FAUX_UID:-0}"; exit 0; }
echo "uid=${FAUX_UID:-0}"
SH

	cat >"$B/ip" <<'SH'
#!/bin/sh
echo "ip $*" >>"$FAUX_DIR/journal"
case "$*" in
"-d -o link show")
	cat <<'X'
1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536 qdisc noqueue state UNKNOWN\    link/loopback 00:00:00:00:00:00 brd 00:00:00:00:00:00 promiscuity 0
2: eth0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 state UP\    link/ether 02:00:00:00:00:10 brd ff:ff:ff:ff:ff:ff promiscuity 0 parentbus usb
3: eth1: <BROADCAST,MULTICAST> mtu 1500 state DOWN\    link/ether 02:00:00:00:00:11 brd ff:ff:ff:ff:ff:ff promiscuity 0
4: vpn0: <POINTOPOINT,NOARP,UP,LOWER_UP> mtu 1420 state UNKNOWN\    link/none  promiscuity 0 \    wireguard addrgenmode none
5: tun1: <POINTOPOINT,UP> mtu 1500 state UNKNOWN\    link/none  promiscuity 0 \    tun type tun pi off
6: docker0: <BROADCAST,MULTICAST,UP> mtu 1500 state UP\    link/ether 02:42:00:00:00:01 brd ff:ff:ff:ff:ff:ff promiscuity 0 \    bridge forward_delay 1500
X
	;;
"-4 -o addr show")
	cat <<'X'
1: lo    inet 127.0.0.1/8 scope host lo\       valid_lft forever preferred_lft forever
2: eth0    inet 192.0.2.10/24 brd 192.0.2.255 scope global eth0\       valid_lft forever preferred_lft forever
2: eth0    inet 198.51.100.10/24 brd 198.51.100.255 scope global eth0\       valid_lft forever preferred_lft forever
2: eth0    inet 172.16.5.10/16 brd 172.16.255.255 scope global eth0\       valid_lft forever preferred_lft forever
4: vpn0    inet 10.66.0.2/24 scope global vpn0\       valid_lft forever preferred_lft forever
5: tun1    inet 10.67.0.2/24 scope global tun1\       valid_lft forever preferred_lft forever
6: docker0    inet 172.17.0.1/16 brd 172.17.255.255 scope global docker0\       valid_lft forever preferred_lft forever
X
	;;
"-4 route get "*)
	case $4 in
	192.0.2.* | 198.51.100.* | 172.16.*) echo "$4 dev eth0 src 192.0.2.10 uid 0" ;;
	10.66.* | 203.0.113.*) echo "$4 dev vpn0 src 10.66.0.2 uid 0" ;;
	10.67.*) echo "$4 dev tun1 src 10.67.0.2 uid 0" ;;
	*) echo "$4 via 192.0.2.1 dev eth0 src 192.0.2.10 uid 0" ;;
	esac
	;;
"-4 neigh show dev eth0")
	cat <<'X'
192.0.2.1 lladdr 00:00:0c:00:00:01 REACHABLE
172.16.40.7 lladdr 00:00:0c:00:00:47 STALE
192.0.2.99 FAILED
X
	;;
"-6 neigh show dev eth0") echo "fe80::1 lladdr 00:00:0c:00:00:01 router STALE" ;;
"-br addr show"*) echo "eth0             UP             192.0.2.10/24 198.51.100.10/24 172.16.5.10/16" ;;
"-4 route show")
	cat <<'X'
default via 192.0.2.1 dev eth0
10.66.0.0/24 dev vpn0 scope link
10.67.0.0/24 dev tun1 proto kernel scope link src 10.67.0.2
172.16.0.0/16 dev eth0 proto kernel scope link src 172.16.5.10
172.17.0.0/16 dev docker0 proto kernel scope link src 172.17.0.1
192.0.2.0/24 dev eth0 proto kernel scope link src 192.0.2.10
198.51.100.0/24 dev eth0 proto kernel scope link src 198.51.100.10
203.0.113.0/24 dev vpn0 scope link
X
	;;
"-6 route show") echo "fe80::/64 dev eth0 proto kernel metric 256" ;;
esac
SH

	cat >"$B/arp-scan" <<'SH'
#!/bin/sh
echo "arp-scan $*" >>"$FAUX_DIR/journal"
case "$*" in
*192.0.2.0/24*)
	printf '192.0.2.1\t00:00:0c:00:00:01\tCisco Systems, Inc\n'
	printf '192.0.2.20\t44:19:b6:00:00:20\tHangzhou Hikvision Digital Technology Co.,Ltd.\n'
	printf '192.0.2.30\t00:15:5d:00:00:30\tMicrosoft Corporation\n'
	;;
*198.51.100.0/24*)
	printf '198.51.100.40\t00:1b:a9:00:00:40\tBrother industries, LTD.\n'
	;;
*172.16.5.0/24*)
	printf '172.16.5.2\t00:00:0c:00:00:02\tCisco Systems, Inc\n'
	;;
*172.16.0.0/16*)
	printf '172.16.5.2\t00:00:0c:00:00:02\tCisco Systems, Inc\n'
	printf '172.16.200.9\t00:00:0c:00:00:99\tCisco Systems, Inc\n'
	;;
esac
SH

	cat >"$B/nmap" <<'SH'
#!/bin/sh
echo "nmap $*" >>"$FAUX_DIR/journal"
case "$*" in
*--script*)
	cat <<'X'
Pre-scan script results:
| broadcast-wsdd-discover:
|   Devices
|     192.0.2.20
|         Message id: 1
|         Address: http://192.0.2.20/onvif/device_service
|_        Type: Device dn:NetworkVideoTransmitter tds:Device
| broadcast-dns-service-discovery:
|   224.0.0.251
|     631/tcp ipp
|       rp=printers/rdc
|_      Address=198.51.100.40 fe80::40
X
	exit 0
	;;
esac
hote() {
	echo "<host><status state=\"up\" reason=\"arp-response\"/>"
	echo "<address addr=\"$1\" addrtype=\"ipv4\"/>"
	[ -n "$2" ] && echo "<address addr=\"$2\" addrtype=\"mac\" vendor=\"$3\"/>"
	echo "<hostnames>"
	[ -n "$4" ] && echo "<hostname name=\"$4\" type=\"PTR\"/>"
	echo "</hostnames>"
	shift 4
	if [ $# -gt 0 ]; then
		echo "<ports><extraports state=\"closed\" count=\"10\"></extraports>"
		for p in "$@"; do
			echo "<port protocol=\"${p#*/}\" portid=\"${p%/*}\"><state state=\"open\" reason=\"syn-ack\"/><service name=\"x\"/></port>"
		done
		echo "</ports>"
	fi
	echo "</host>"
}
echo '<?xml version="1.0"?><nmaprun>'
case "$*" in
*-sn*)
	case "$*" in *192.0.2.0/24*)
		hote 192.0.2.1 00:00:0C:00:00:01 Cisco gw.example.net
		hote 192.0.2.10 "" "" ""
		hote 192.0.2.20 44:19:B6:00:00:20 Hikvision ""
		hote 192.0.2.30 00:15:5D:00:00:30 Microsoft pc-compta.example.net
		;;
	esac
	case "$*" in *198.51.100.0/24*) hote 198.51.100.40 00:1B:A9:00:00:40 Brother "" ;; esac
	case "$*" in *172.16.0.0/16*) hote 172.16.200.9 00:00:0C:00:00:99 Cisco "" ;; esac
	;;
*)
	f=$(printf '%s\n' "$@" | awk 'p {print; exit} $0 == "-iL" {p = 1}')
	while read -r a; do
		case $a in
		192.0.2.1) hote "$a" "" "" "" 22/tcp 80/tcp 443/tcp ;;
		192.0.2.20)
			if [ -n "${FAUX_SNMP_OUVERT:-}" ]; then hote "$a" "" "" "" 80/tcp 554/tcp 8000/tcp 161/udp
			else hote "$a" "" "" "" 80/tcp 554/tcp 8000/tcp; fi ;;
		192.0.2.30) hote "$a" "" "" "" 445/tcp 3389/tcp ;;
		198.51.100.40) hote "$a" "" "" "" 80/tcp 9100/tcp ;;
		172.16.5.2) hote "$a" "" "" "" 22/tcp 23/tcp ;;
		*) hote "$a" "" "" "" ;;
		esac
	done <"$f"
	;;
esac
echo '</nmaprun>'
SH

	cat >"$B/tcpdump" <<'SH'
#!/bin/sh
echo "tcpdump $*" >>"$FAUX_DIR/journal"
case "$*" in
*-w*)
	f=$(printf '%s\n' "$@" | awk 'p {print; exit} $0 == "-w" {p = 1}')
	echo capture >"$f"
	exit 0
	;;
esac
case "$*" in
*0x88cc*)
	printf '12:00:01.000000 00:00:0c:00:00:02 > 01:80:c2:00:00:0e, ethertype LLDP (0x88cc), length 300: LLDP, length 286\n'
	printf '\tChassis ID TLV (1), length 7\n\t  Subtype MAC address (4): 00:00:0c:00:00:02\n'
	printf '\tPort ID TLV (2), length 13\n\t  Subtype Interface Name (5): Gi1/0/5\n'
	printf '\tPort Description TLV (4), length 21: GigabitEthernet1/0/5\n'
	printf '\tSystem Name TLV (5), length 7: sw-acces\n'
	printf '\tSystem Description TLV (6), length 40\n\t  Cisco IOS Software, C2960X Software\n'
	printf '\tManagement Address TLV (8), length 12\n\t  Management Address length 5, AFI IPv4 (1): 172.16.5.2\n'
	printf '\tOrganization specific TLV (127), OUI IEEE 802.1 Private (0x0080c2), length 6: Subtype Port VLAN ID (0x01)\n\t    port vlan id (PVID): 10\n'
	;;
*01:00:0c:cc:cc:cc*)
	printf "12:00:02.000000 00:00:0c:00:00:02 > 01:00:0c:cc:cc:cc, 802.3, length 400: CDPv2, ttl: 180s, length 392\n"
	printf "\tDevice-ID (0x01), value length: 12 bytes: '000c00000002'\n"
	printf "\tAddress (0x02), value length: 69 bytes: IPv4 (3) 172.16.5.2 pt=0x02, pl=8, pb= aa aa 03 00 00 00 08 00, al=16, a= fe 80 00 00\n"
	printf "\tPort-ID (0x03), value length: 20 bytes: 'GigabitEthernet1/0/5'\n"
	printf "\tCapability (0x04), value length: 4 bytes: (0x00000028): L2 Switch, IGMP snooping\n"
	printf "\tPlatform (0x06), value length: 26 bytes: 'cisco WS-C2960X-24PS-L    '\n"
	printf "\tNative VLAN ID (0x0a), value length: 2 bytes: 10\n"
	printf "\tSystem Name (0x14), value length: 8 bytes: 'sw-acces'\n"
	;;
*"port 67"*)
	printf '12:00:03.000000 00:00:0c:00:00:01 > ff:ff:ff:ff:ff:ff, ethertype IPv4 (0x0800), length 342: (tos 0x0, ttl 64, proto UDP (17), length 328)\n'
	printf '    192.0.2.1.67 > 255.255.255.255.68: BOOTP/DHCP, Reply, length 300\n'
	printf '\t  Client-Ethernet-Address 44:19:b6:00:00:20\n\t  Vendor-rfc1048 Extensions\n'
	printf '\t    DHCP-Message (53), length 1: ACK\n\t    Server-ID (54), length 4: 192.0.2.1\n'
	printf '12:00:04.000000 44:19:b6:00:00:20 > ff:ff:ff:ff:ff:ff, ethertype IPv4 (0x0800), length 342: (tos 0x0, ttl 64, proto UDP (17), length 328)\n'
	printf '    0.0.0.0.68 > 255.255.255.255.67: BOOTP/DHCP, Request from 44:19:b6:00:00:20, length 300\n'
	printf '\t  Client-Ethernet-Address 44:19:b6:00:00:20\n\t  Vendor-rfc1048 Extensions\n'
	printf '\t    DHCP-Message (53), length 1: Request\n\t    Hostname (12), length 9: "camera-01"\n'
	;;
*"port 5353"*)
	printf '12:00:05.000000 IP 198.51.100.40.5353 > 224.0.0.251.5353: 0*- [0q] 2/0/0 (Cache flush) SRV imprimante-rdc.local.:631 0 0, (Cache flush) A 198.51.100.40 (120)\n'
	printf '12:00:06.000000 IP 192.0.2.20.5353 > 224.0.0.251.5353: 0 [3q] [3n] ANY (QU)? AXIS P3275-LV - 00408C000020._axis-video._tcp.local. ANY (QU)? AXIS P3275-LV (3)._http._tcp.local. ANY (QU)? axis-cam20.local. (804)\n'
	printf '12:00:07.000000 IP 192.0.2.30.5353 > 224.0.0.251.5353: 0 PTR (QM)? _googlecast._tcp.local. A (QM)? autre.local. (40)\n'
	;;
*"src port 3702"*)
	printf '12:00:08.000000 IP 192.0.2.20.3702 > 192.0.2.10.54044: UDP, length 1200\n'
	printf 'E..q{.@...<SOAP-ENV:Envelope><d:Types>dn:NetworkVideoTransmitter</d:Types><d:Scopes>onvif://www.onvif.org/hardware/P3275-LV onvif://www.onvif.org/name/AXIS%%20P3275-LV onvif://www.onvif.org/location/</d:Scopes>\n'
	;;
esac
SH

	cat >"$B/nbtscan" <<'SH'
#!/bin/sh
echo "nbtscan $*" >>"$FAUX_DIR/journal"
f=$(printf '%s\n' "$@" | awk 'p {print; exit} $0 == "-f" {p = 1}')
grep -qx 192.0.2.30 "$f" && printf '192.0.2.30|PC-COMPTA       |<server>|<unknown>|00-15-5d-00-00-30\n'
exit 0
SH

	cat >"$B/snmpget" <<'SH'
#!/bin/sh
echo "snmpget $*" >>"$FAUX_DIR/journal"
case "$*" in
*192.0.2.20*) printf '"cam-parking"\n"Hikvision DS-2CD2143"\n' ;;
*) exit 1 ;;
esac
SH
	chmod +x "$B"/*
}

# decouvrir [OPTION…] : lance run.sh avec les faux outils ; le rapport va
# dans $FAUX_DIR/rapport.md. Variables d'environnement en tête : VAR=VALEUR.
# shellcheck disable=SC2034 # CODE est lu par outils.sh
decouvrir() {
	CODE=0
	# shellcheck disable=SC2086 # ENV_EN_PLUS : VAR=VALEUR séparés par des espaces
	env PATH="$FAUX_DIR/bin:$PATH" ${ENV_EN_PLUS:-} sh "$RACINE/$S/run.sh" \
		--sortie "$FAUX_DIR/rapport.md" "$@" >"$FAUX_DIR/sortie" 2>&1 || CODE=$?
}

rapport_contient() { grep -qF -- "$1" "$FAUX_DIR/rapport.md" 2>/dev/null || faute "rapport sans : $1"; }
rapport_sans() { ! grep -qF -- "$1" "$FAUX_DIR/rapport.md" 2>/dev/null || faute "rapport avec : $1"; }
# ligne_equipement IP MOTIF : la ligne du tableau de IP contient MOTIF.
ligne_equipement() {
	grep -F "| $1 |" "$FAUX_DIR/rapport.md" | grep -qF -- "$2" || faute "ligne de $1 sans : $2"
}

cas "découverte normale : tableau, types, voisin LLDP/CDP, DHCP"
faux_outils
decouvrir
reussi
etapes_ok 7
[ -f "$FAUX_DIR/rapport.md" ] || faute "rapport absent"
rapport_contient "# Network discovery"
rapport_contient "eth0"
rapport_contient "sw-acces"
rapport_contient "Gi1/0/5"
rapport_contient "cisco WS-C2960X-24PS-L"
rapport_contient "VLAN 10"
ligne_equipement 192.0.2.1 "Router"
ligne_equipement 192.0.2.1 "gw.example.net"
ligne_equipement 192.0.2.20 "IP camera"
ligne_equipement 192.0.2.20 "camera-01"
ligne_equipement 192.0.2.20 "554/tcp"
ligne_equipement 192.0.2.20 "Hikvision"
ligne_equipement 192.0.2.20 "axis-cam20.local"
ligne_equipement 192.0.2.20 "AXIS P3275-LV"
ligne_equipement 192.0.2.20 "WS-Discovery: ONVIF video"
ligne_equipement 198.51.100.40 "mDNS: ipp"
grep -F "| 192.0.2.30 |" "$FAUX_DIR/rapport.md" | grep -q "autre.local" && faute "nom d'une simple requête mDNS attribué"
grep -F "| CDP |" "$FAUX_DIR/rapport.md" | grep -q "| sw-acces | GigabitEthernet1/0/5 | - | VLAN 10 | 172.16.5.2 | cisco WS-C2960X-24PS-L | L2 Switch, IGMP snooping |" ||
	faute "ligne CDP inattendue : $(grep -F '| CDP |' "$FAUX_DIR/rapport.md")"
ligne_equipement 192.0.2.30 "Windows"
ligne_equipement 192.0.2.30 "PC-COMPTA"
ligne_equipement 198.51.100.40 "Printer"
ligne_equipement 198.51.100.40 "imprimante-rdc"
ligne_equipement 172.16.5.2 "Switch"
ligne_equipement 172.16.40.7 "00:00:0c:00:00:47"
rapport_contient "DHCP server 192.0.2.1"
rapport_contient "192.0.2.1"
# Le boîtier lui-même n'est pas un équipement du tableau.
grep -q "^| 192.0.2.10 |" "$FAUX_DIR/rapport.md" && faute "le boîtier est dans le tableau"
# Tri par adresse : 172.16… avant 192.0.2.1 avant 192.0.2.20 avant 198.51…
ordre=$(grep -oE '^\| [0-9.]+ \|' "$FAUX_DIR/rapport.md" | tr -d '| ' | tr '\n' ' ')
[ "$ordre" = "172.16.5.2 172.16.40.7 192.0.2.1 192.0.2.20 192.0.2.30 198.51.100.40 " ] || faute "ordre : $ordre"
# Le /16 n'est balayé que sur le /24 local, et c'est écrit.
envoye_motif '^arp-scan .*172\.16\.5\.0/24'
pas_envoye_motif '^nmap .*172\.16\.0\.0/16'
rapport_contient "172.16.0.0/16"
rapport_contient "--full"
# Non intrusif.
envoye_motif '^nmap .*-T3'
envoye_motif '^nmap .*--max-rate'
pas_envoye_motif '^nmap .*-sV'
pas_envoye_motif '^nmap .*-A( |$)'
pas_envoye_motif '^nmap .*--script[= ][^ ]*(vuln|brute|exploit|intrusive|auth|default)'
pas_envoye_motif '^nmap .*-sU'
pas_envoye_motif '^snmpget'
# Tunnels et ponts jamais touchés.
pas_envoye_motif '(vpn0|tun1|docker0|10\.66\.|10\.67\.|172\.17\.)'
rapport_sans "10.66."
rapport_sans "10.67."
rapport_sans "172.17."
# Écriture atomique : pas de fichier temporaire laissé.
[ -z "$(find "$FAUX_DIR" -maxdepth 1 -name '*.md.*' -o -maxdepth 1 -name '.discovery.*')" ] || faute "fichier temporaire laissé"

cas "écoute passive bornée et --quick plus court"
faux_outils
decouvrir
envoye_motif '^tcpdump -i eth0 .*-w'
decouvrir --quick
reussi
grep -q "Quick mode" "$FAUX_DIR/rapport.md" || faute "mode rapide non signalé"

cas "--full : le /16 entier est balayé"
faux_outils
decouvrir --full
reussi
envoye_motif '^arp-scan .*172\.16\.0\.0/16'
ligne_equipement 172.16.200.9 "00:00:0c:00:00:99"

cas "--snmp : sysName et sysDescr en public, lecture seule"
faux_outils
ENV_EN_PLUS=FAUX_SNMP_OUVERT=1 decouvrir --snmp
reussi
envoye_motif '^nmap .*-sU'
envoye_motif '^snmpget .*-c public.*192\.0\.2\.20'
pas_envoye_motif '^(snmpset|snmpwalk)'
ligne_equipement 192.0.2.20 "cam-parking"
rapport_contient "Hikvision DS-2CD2143"

cas "--networks : seulement ceux demandés"
faux_outils
decouvrir --networks "198.51.100.0/24"
reussi
envoye_motif '^arp-scan .*198\.51\.100\.0/24'
pas_envoye_motif '^arp-scan .*192\.0\.2\.0/24'
pas_envoye_motif '^nmap .*192\.0\.2\.0/24'

cas "réseau routé par un tunnel : refusé"
faux_outils
decouvrir --networks "203.0.113.0/24"
echoue
pas_envoye_motif '^(nmap|arp-scan).*203\.0\.113'
sortie_contient "203.0.113.0/24"

cas "réseau d'un tunnel mêlé à un bon : ignoré, signalé"
faux_outils
decouvrir --networks "10.66.0.0/24 198.51.100.0/24"
reussi
pas_envoye_motif '^(nmap|arp-scan).*10\.66\.'
sortie_contient "10.66.0.0/24"
rapport_sans "10.66."

cas "réseau mal écrit : refusé"
faux_outils
decouvrir --networks "192.0.2.0/33"
echoue
pas_envoye_motif '^(nmap|arp-scan)'

cas "interface WireGuard refusée sans --include-interface"
faux_outils
decouvrir --interface vpn0
echoue
pas_envoye_motif '^(nmap|arp-scan|tcpdump)'
sortie_contient "--include-interface"

cas "paramètres du hub : RELAIS_PARAM_*"
faux_outils
ENV_EN_PLUS="RELAIS_PARAM_NETWORKS=198.51.100.0/24 RELAIS_PARAM_QUICK=true" decouvrir
reussi
pas_envoye_motif '^arp-scan .*192\.0\.2\.0/24'
grep -q "Quick mode" "$FAUX_DIR/rapport.md" || faute "mode rapide non signalé"
# Sous le hub, le rapport est aussi recopié sur la sortie, et déposé.
sortie_contient "| 198.51.100.40 |"
depose "rapport.md"
cmp -s "$FAUX_DIR/rapport.md" "$FAUX_DIR/depots/rapport.md" || faute "rapport déposé différent"

cas "lancé à la main, sans RELAIS_AIDE : rien de déposé"
faux_outils
ENV_EN_PLUS="RELAIS_AIDE=" decouvrir
reussi
[ -f "$FAUX_DIR/rapport.md" ] || faute "rapport absent"
! grep -q '^DEPOSER' "$FAUX_DIR/evenements" || faute "déposé hors de Relais"
sortie_sans "| 198.51.100.40 |"

cas "dépôt refusé : échec de la dernière étape, rapport gardé"
faux_outils
ENV_EN_PLUS="RELAIS_JETON=" decouvrir
echoue
etape_ko 7
[ -f "$FAUX_DIR/rapport.md" ] || faute "rapport absent"
derniere_ligne "not sent to the hub"

cas "paramètre du hub invalide : refusé"
faux_outils
ENV_EN_PLUS="RELAIS_PARAM_INTERFACES=eth0;reboot" decouvrir
echoue
pas_envoye_motif '^(nmap|arp-scan|tcpdump)'

cas "sans root : mode dégradé signalé"
faux_outils
ENV_EN_PLUS=FAUX_UID=1000 decouvrir
reussi
pas_envoye_motif '^(arp-scan|tcpdump)'
rapport_contient "root"

cas "outil absent : signalé dans les remarques"
faux_outils
mv "$FAUX_DIR/bin/nbtscan" "$FAUX_DIR/bin/nbtscan.absent"
decouvrir
reussi
rapport_contient "nbtscan"
pas_envoye_motif '^nbtscan'

cas "rapport existant remplacé d'un bloc"
faux_outils
echo "ancien" >"$FAUX_DIR/rapport.md"
decouvrir
reussi
rapport_sans "ancien"

termine
