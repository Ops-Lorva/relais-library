# Tests de cisco/scripts/router/router-diagnostic.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/router/router-diagnostic

cas "relevé et résumé"
scenario <<'IOS'
>>> show processes cpu \| include CPU utilization
CPU utilization for five seconds: 4%/1%; one minute: 3%; five minutes: 7%
>>> show ip interface brief
Interface              IP-Address      OK? Method Status                Protocol
GigabitEthernet0/0/0   203.0.113.10    YES DHCP   up                    up      
GigabitEthernet0/0/1   192.0.2.1       YES NVRAM  up                    up      
GigabitEthernet0/0/2   unassigned      YES NVRAM  up                    down    
GigabitEthernet0/0/3   unassigned      YES NVRAM  administratively down down    
>>> show ip nat statistics
Total active translations: 42 (0 static, 42 dynamic; 42 extended)
>>> show crypto session
                    ^
% Invalid input detected at '^' marker.
IOS
lancer $S
reussi
etapes_ok 5
envoye "show version"
envoye "show ip route"
envoye "show arp"
envoye "show ip nat translations"
sortie_contient "CPU sur 5 min : 7%"
sortie_contient "2 interface(s) active(s), 1 en panne (up/down), 1 coupée(s)"
sortie_contient "42 traduction(s) NAT"

termine
