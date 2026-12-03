# Tests de cisco/scripts/ios/base-config.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/base-config
P="RELAIS_PARAM_HOSTNAME=sw-test RELAIS_PARAM_DOMAINE=example.net RELAIS_PARAM_UTILISATEUR=admin RELAIS_PARAM_MOT_DE_PASSE=Secret-1 RELAIS_PARAM_ENABLE_SECRET=Secret-2 RELAIS_PARAM_NTP=192.0.2.123 RELAIS_PARAM_BANNIERE=Acces_reserve"

cas "configuration de base complète"
scenario <<'IOS'
>>> crypto key generate rsa general-keys modulus 2048
The name for the keys will be: sw-test.example.net

% The key modulus size is 2048 bits
% Generating 2048 bit RSA keys, keys will be non-exportable...
[OK] (elapsed time was 2 seconds)
>>> write memory
Building configuration...
[OK]
IOS
lancer $S $P RELAIS_PARAM_ENREGISTRER=true RELAIS_PARAM_EXEC_TIMEOUT=15
reussi
etapes_ok 5
envoye "hostname sw-test"
envoye "ip domain-name example.net"
pas_envoye "username admin privilege 15 secret Secret-2"
envoye "username admin privilege 15 secret Secret-1"
envoye "enable secret Secret-2"
envoye "banner motd #Acces_reserve#"
envoye "ntp server 192.0.2.123"
envoye "no ip http server"
envoye "no ip http secure-server"
envoye "ip ssh version 2"
envoye "line vty 0 15"
envoye "transport input ssh"
envoye "exec-timeout 15 0"
envoye "write memory"
avant "username admin privilege 15 secret Secret-1" "line vty 0 15"
avant "crypto key generate rsa general-keys modulus 2048" "ip ssh version 2"
sortie_sans "Secret-1"

cas "clés RSA déjà présentes : conservées"
scenario <<'IOS'
>>> crypto key generate rsa general-keys modulus 2048
% You already have RSA keys defined named sw-test.example.net.
% Do you really want to replace them? [yes/no]: 
@@
% Key generation aborted
IOS
lancer $S $P
reussi
envoye "no"
pas_envoye "yes"
pas_envoye "write memory"

cas "refus en telnet"
lancer $S $P RELAIS_CONNEXION=telnet:198.51.100.2
echoue
etape_ko 1
[ ! -s "$FAUX_DIR/journal" ] || faute "commande envoyée malgré le refus"

cas "bannière avec # refusée"
lancer $S $P RELAIS_PARAM_BANNIERE="a#b"
echoue
etape_ko 1

cas "ligne refusée par l'équipement"
scenario <<'IOS'
>>> ntp server .*
               ^
% Invalid input detected at '^' marker.
IOS
lancer $S $P
echoue
derniere_ligne "ntp server"

cas "secret refusé : jamais affiché"
scenario <<'IOS'
>>> enable secret .*
                     ^
% Invalid input detected at '^' marker.
IOS
lancer $S $P
echoue
sortie_sans "Secret-2"
derniere_ligne "enable secret ●●●●"

cas "secret sans réponse : jamais affiché, envoyé en secret"
scenario <<'IOS'
>>> username .*
@invite
IOS
lancer $S $P
echoue
sortie_sans "Secret-1"
derniere_ligne "secret ●●●●"
[ "$(grep -c SECRET "$FAUX_DIR/evenements")" -ge 1 ] || faute "relais_envoyer_secret non utilisé"

cas "hostname avec saut de ligne : injection refusée"
lancer $S RELAIS_PARAM_HOSTNAME="sw
no enable secret" RELAIS_PARAM_DOMAINE=example.net RELAIS_PARAM_UTILISATEUR=admin RELAIS_PARAM_MOT_DE_PASSE=Secret-1 RELAIS_PARAM_ENABLE_SECRET=Secret-2
echoue
etape_ko 1
[ ! -s "$FAUX_DIR/journal" ] || faute "commande envoyée malgré le refus"

cas "secret avec « ? » refusé sans être affiché"
lancer $S $P RELAIS_PARAM_MOT_DE_PASSE="abc?def"
echoue
etape_ko 1
sortie_sans "abc?def"

termine
