# Tests de cisco/scripts/ios/push-ios.
. "$(dirname "$0")/outils.sh"
S=cisco/scripts/ios/push-ios
NEUVE=c2960x-universalk9-mz.152-7.E9.bin
MD5=5b3c9e2a7d41f08e6c1b2a3d4e5f6071
P="RELAIS_PARAM_IMAGE=$NEUVE RELAIS_PARAM_IMAGE_MD5=$MD5 RELAIS_PARAM_IMAGE_TAILLE=26843648"

# switch2960 [MEMBRES] : show version d'un 2960-X seul (ou d'une pile).
switch2960() {
	scenario <<'IOS'
>>> show version
Cisco IOS Software, C2960X Software (C2960X-UNIVERSALK9-M), Version 15.2(7)E8, RELEASE SOFTWARE (fc3)
Technical Support: http://www.cisco.com/techsupport
ROM: Bootstrap program is C2960X boot loader
BOOTLDR: C2960X Boot Loader (C2960X-HBOOT-M) Version 15.2(7r)E1, RELEASE SOFTWARE (fc1)

sw-test uptime is 3 weeks, 2 days, 4 hours, 11 minutes
System returned to ROM by power-on
System image file is "flash:/c2960x-universalk9-mz.152-7.E8.bin"

cisco WS-C2960X-48FPD-L (APM86XXX) processor (revision B0) with 524288K bytes of memory.
Processor board ID FOC0000X0XX
64K bytes of flash-simulated non-volatile configuration memory.
Base ethernet MAC Address       : 00:00:5E:00:53:01
Model number                    : WS-C2960X-48FPD-L

Switch Ports Model                     SW Version            SW Image
------ ----- -----                     ----------            ----------
*    1 52    WS-C2960X-48FPD-L         15.2(7)E8             C2960X-UNIVERSALK9-M
IOS
	if [ "${1:-1}" -gt 1 ]; then
		echo "     2 52    WS-C2960X-48FPD-L         15.2(7)E8             C2960X-UNIVERSALK9-M" | scenario
	fi
	scenario <<'IOS'

Configuration register is 0xF
>>> show redundancy states
                ^
% Invalid input detected at '^' marker.
>>> show running-config \| include \^hostname
hostname sw-test
>>> copy running-config tftp://.*
Address or name of remote host [192.0.2.10]? 
@@
Destination filename [sw-test-avant-ios.cfg]? 
@@
!!
3150 bytes copied in 0.420 secs (7500 bytes/sec)
>>> write memory
Building configuration...
[OK]
IOS
	# boot system relu après write memory (BOOT_PRIS=non : inchangé).
	echo '>>> show running-config \| include \^boot system' | scenario
	if [ "${BOOT_PRIS:-oui}" = oui ]; then
		echo "boot system flash:c2960x-universalk9-mz.152-7.E9.bin;flash:/c2960x-universalk9-mz.152-7.E8.bin" | scenario
	else
		echo "boot system flash:/c2960x-universalk9-mz.152-7.E8.bin" | scenario
	fi
}

# flash LIBRE : dir flash: avec LIBRE octets libres.
flash() {
	scenario <<IOS
>>> dir flash:
Directory of flash:/

    2  -rwx        1048   Mar 1 1993 00:01:23 +00:00  multiple-fs
    3  -rwx    26672128   Mar 1 1993 00:12:40 +00:00  c2960x-universalk9-mz.152-7.E8.bin
    4  -rwx        3150   Mar 1 1993 00:20:11 +00:00  config.text

122185728 bytes total ($1 bytes free)
IOS
}

copie_ok() {
	scenario <<'IOS'
>>> copy http://192\.0\.2\.10:8069/c2960x-universalk9-mz\.152-7\.E9\.bin flash:c2960x-universalk9-mz\.152-7\.E9\.bin
Destination filename [c2960x-universalk9-mz.152-7.E9.bin]? 
@@
Accessing http://192.0.2.10:8069/c2960x-universalk9-mz.152-7.E9.bin...
Loading http://192.0.2.10:8069/c2960x-universalk9-mz.152-7.E9.bin !!!!!!!!!!!!!!!!!!!!
26843648 bytes copied in 98.312 secs (273042 bytes/sec)
IOS
}

verify_ok() {
	scenario <<'IOS'
>>> verify /md5 flash:c2960x-universalk9-mz\.152-7\.E9\.bin 5b3c9e2a7d41f08e6c1b2a3d4e5f6071
....................................................Done!
Verified (flash:c2960x-universalk9-mz.152-7.E9.bin) = 5b3c9e2a7d41f08e6c1b2a3d4e5f6071
IOS
}

BOOT="boot system flash:$NEUVE;flash:/c2960x-universalk9-mz.152-7.E8.bin"

cas "switch seul, sans redémarrage"
switch2960
flash 60145664
copie_ok
verify_ok
lancer $S $P
reussi
etapes_ok 7
envoye "copy http://192.0.2.10:8069/$NEUVE flash:$NEUVE"
envoye "verify /md5 flash:$NEUVE $MD5"
envoye "no boot system"
envoye "$BOOT"
envoye "write memory"
avant "verify /md5 flash:$NEUVE $MD5" "$BOOT"
envoye_motif "^copy running-config tftp://192\.0\.2\.10/sw-test-[0-9]{8}-[0-9]{4}-before-ios\.cfg$"
avant "end" "write memory"
pas_envoye "reload"
sortie_contient "by hand"

cas "boot system non pris : échec avant tout redémarrage"
BOOT_PRIS=non switch2960
flash 60145664
copie_ok
verify_ok
lancer $S $P RELAIS_PARAM_RECHARGER=true
echoue
etape_ko 6
pas_envoye "reload"
derniere_ligne "boot system"

cas "place insuffisante"
switch2960
flash 12000000
copie_ok
lancer $S $P
echoue
etape_ko 3
pas_envoye_motif "^copy http"
derniere_ligne "not enough space"

cas "MD5 faux : refus avant boot system"
switch2960
flash 60145664
copie_ok
scenario <<'IOS'
>>> verify /md5 flash:c2960x.*
....................................................Done!
%Error verifying flash:c2960x-universalk9-mz.152-7.E9.bin
Computed signature  = 0f0e0d0c0b0a09080706050403020100
Submitted signature = 5b3c9e2a7d41f08e6c1b2a3d4e5f6071
IOS
lancer $S $P
echoue
etape_ko 5
pas_envoye_motif "boot system"
pas_envoye "write memory"
pas_envoye "reload"
derniere_ligne "hash"

cas "mode INSTALL refusé"
scenario <<'IOS'
>>> show version
Cisco IOS XE Software, Version 17.09.04a
Cisco IOS Software [Cupertino], Catalyst L3 Switch Software (CAT9K_IOSXE), Version 17.9.4a, RELEASE SOFTWARE (fc3)
System image file is "flash:packages.conf"
cisco C9300-48P (X86) processor with 1331521K/6147K bytes of memory.

Switch Ports Model              SW Version        SW Image              Mode   
------ ----- -----              ----------        ----------            ----   
*    1 64    C9300-48P          17.09.04a         CAT9K_IOSXE           INSTALL
IOS
lancer $S $P
echoue
etape_ko 2
pas_envoye_motif "^copy "
derniere_ligne "INSTALL"

cas "pile refusée"
switch2960 2
flash 60145664
lancer $S $P
echoue
etape_ko 2
pas_envoye_motif "^copy "
derniere_ligne "stack"

cas "double superviseur refusé"
scenario <<'IOS'
>>> show version
Cisco IOS Software, IOS-XE Software, Catalyst 4500 L3 Switch  Software (cat4500e-UNIVERSALK9-M), Version 03.11.03.E RELEASE SOFTWARE (fc3)
System image file is "bootflash:cat4500e-universalk9.SPA.03.11.03.E.152-7.E3.bin"
cisco WS-C4507R+E (MPC8572) processor (revision 11) with 2097152K/20480K bytes of memory.
>>> show redundancy states
       my state = 13 -ACTIVE 
     peer state = 8  -STANDBY HOT 
           Mode = Duplex
IOS
lancer $S RELAIS_PARAM_IMAGE=cat4500e-universalk9.SPA.03.11.07.E.152-7.E7.bin RELAIS_PARAM_IMAGE_MD5=$MD5 RELAIS_PARAM_IMAGE_TAILLE=1000
echoue
etape_ko 2
pas_envoye_motif "^copy "
derniere_ligne "supervisor"

cas "plateforme différente sans forçage"
switch2960
flash 60145664
lancer $S RELAIS_PARAM_IMAGE=c3560cx-universalk9-mz.152-7.E9.bin RELAIS_PARAM_IMAGE_MD5=$MD5 RELAIS_PARAM_IMAGE_TAILLE=1000
echoue
etape_ko 2
pas_envoye_motif "^copy "
derniere_ligne "c3560cx"

cas "routeur : une ligne boot system par image, puis redémarrage"
scenario <<'IOS'
>>> show version
Cisco IOS XE Software, Version 16.09.05
Cisco IOS Software [Fuji], ISR Software (X86_64_LINUX_IOSD-UNIVERSALK9-M), Version 16.9.5, RELEASE SOFTWARE (fc1)
ROM: IOS-XE ROMMON
rt-test uptime is 10 weeks, 1 day, 2 hours, 3 minutes
System image file is "bootflash:isr4300-universalk9.16.09.05.SPA.bin"
cisco ISR4321/K9 (1RU) processor with 1695545K/6147K bytes of memory.
Configuration register is 0x2102
>>> show redundancy states
       my state = 13 -ACTIVE 
     peer state = 1  -DISABLED 
           Mode = Simplex
>>> show running-config \| include \^hostname
hostname rt-test
>>> dir bootflash:
Directory of bootflash:/

   12  -rw-   421323917  Jan 10 2026 10:00:00 +00:00  isr4300-universalk9.16.09.05.SPA.bin

7090864128 bytes total (5523431424 bytes free)
>>> copy running-config tftp://.*
Address or name of remote host [192.0.2.10]? 
@@
Destination filename [rt-test.cfg]? 
@@
!!
4120 bytes copied in 0.420 secs (9809 bytes/sec)
>>> copy tftp://192\.0\.2\.10/isr4300-universalk9\.17\.09\.05a\.SPA\.bin bootflash:isr4300-universalk9\.17\.09\.05a\.SPA\.bin
Destination filename [isr4300-universalk9.17.09.05a.SPA.bin]? 
@@
Accessing tftp://192.0.2.10/isr4300-universalk9.17.09.05a.SPA.bin...
Loading isr4300-universalk9.17.09.05a.SPA.bin from 192.0.2.10 (via GigabitEthernet0/0/1): !!!!!!
[OK - 1000 bytes]
1000 bytes copied in 312.120 secs (3 bytes/sec)
>>> verify /md5 .*
....Done!
Verified (bootflash:isr4300-universalk9.17.09.05a.SPA.bin) = 5b3c9e2a7d41f08e6c1b2a3d4e5f6071
>>> write memory
Building configuration...
[OK]
>>> show running-config \| include \^boot system
boot system bootflash:isr4300-universalk9.17.09.05a.SPA.bin
boot system bootflash:isr4300-universalk9.16.09.05.SPA.bin
>>> reload
Proceed with reload? [confirm]
@invite
IOS
lancer $S RELAIS_PARAM_IMAGE=isr4300-universalk9.17.09.05a.SPA.bin RELAIS_PARAM_IMAGE_MD5=$MD5 RELAIS_PARAM_IMAGE_TAILLE=1000 RELAIS_PARAM_PROTOCOLE=tftp RELAIS_PARAM_RECHARGER=true
reussi
etapes_ok 7
envoye "boot system bootflash:isr4300-universalk9.17.09.05a.SPA.bin"
envoye "boot system bootflash:isr4300-universalk9.16.09.05.SPA.bin"
avant "boot system bootflash:isr4300-universalk9.17.09.05a.SPA.bin" "boot system bootflash:isr4300-universalk9.16.09.05.SPA.bin"
envoye "reload"
avant "write memory" "reload"

cas "image déjà en flash avec la bonne empreinte : pas de copie"
switch2960
scenario <<'IOS'
>>> dir flash:
Directory of flash:/

    3  -rwx    26672128   Mar 1 1993 00:12:40 +00:00  c2960x-universalk9-mz.152-7.E8.bin
    5  -rwx    26843648   Mar 1 1993 01:12:40 +00:00  c2960x-universalk9-mz.152-7.E9.bin

122185728 bytes total (20000000 bytes free)
IOS
verify_ok
lancer $S $P
reussi
pas_envoye_motif "^copy http"
envoye "$BOOT"

cas "image déjà en service"
switch2960
flash 60145664
lancer $S RELAIS_PARAM_IMAGE=c2960x-universalk9-mz.152-7.E8.bin RELAIS_PARAM_IMAGE_MD5=$MD5 RELAIS_PARAM_IMAGE_TAILLE=1000
echoue
pas_envoye_motif "^copy "
derniere_ligne "already"

cas "refus sans empreinte MD5"
lancer $S RELAIS_PARAM_IMAGE=$NEUVE
echoue
etape_ko 1
[ ! -s "$FAUX_DIR/journal" ] || faute "commande envoyée malgré le refus"

termine
