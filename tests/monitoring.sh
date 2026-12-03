# Tests de cisco/scripts/ios/monitoring.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/monitoring
P="RELAIS_PARAM_SNMP_UTILISATEUR=supervision RELAIS_PARAM_SNMP_AUTH=AuthSecret1 RELAIS_PARAM_SNMP_PRIV=PrivSecret2"

cas "SNMPv3, syslog, NTP, fuseau CET"
lancer $S $P RELAIS_PARAM_SNMP_STATION=192.0.2.50 RELAIS_PARAM_SYSLOG=192.0.2.51 RELAIS_PARAM_NTP=192.0.2.123 RELAIS_PARAM_FUSEAU=CET-CEST
reussi
etapes_ok 5
envoye "ip access-list standard RELAIS-SNMP"
envoye "permit host 192.0.2.50"
envoye "snmp-server view RELAIS-VUE iso included"
envoye "snmp-server group RELAIS-RO v3 priv read RELAIS-VUE access RELAIS-SNMP"
envoye "snmp-server user supervision RELAIS-RO v3 auth sha AuthSecret1 priv aes 128 PrivSecret2"
envoye "logging host 192.0.2.51"
envoye "logging trap informational"
envoye "ntp server 192.0.2.123"
envoye "clock timezone CET 1 0"
envoye "clock summer-time CEST recurring last Sun Mar 2:00 last Sun Oct 3:00"
envoye "service timestamps log datetime msec localtime show-timezone"
sortie_sans "AuthSecret1"
sortie_sans "PrivSecret2"
grep -q SECRET "$FAUX_DIR/evenements" || faute "relais_envoyer_secret non utilisé"

cas "UTC, sans station ni syslog"
lancer $S $P RELAIS_PARAM_FUSEAU=UTC
reussi
envoye "snmp-server group RELAIS-RO v3 priv read RELAIS-VUE"
envoye "clock timezone UTC 0 0"
pas_envoye_motif "^clock summer-time"
pas_envoye_motif "^logging host"

cas "clé SNMP trop courte"
lancer $S RELAIS_PARAM_SNMP_UTILISATEUR=supervision RELAIS_PARAM_SNMP_AUTH=court RELAIS_PARAM_SNMP_PRIV=PrivSecret2
echoue
etape_ko 1
sortie_sans "court"

cas "chiffrement refusé (image sans crypto) : secret masqué"
scenario <<'IOS'
>>> snmp-server user .*
                                                     ^
% Invalid input detected at '^' marker.
IOS
lancer $S $P
echoue
sortie_sans "AuthSecret1"
derniere_ligne "●●●●"

termine
