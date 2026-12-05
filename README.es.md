<p align="center"><a href="README.md">English</a> · <a href="README.fr.md">Français</a> · <b>Español</b></p>

# relais-library

**El catálogo oficial de scripts y configuraciones tipo para [Relais](https://github.com/Ops-Lorva/relais).**

Un hub Relais lee este repositorio como una *fuente*. Cada script y cada configuración tipo aparece, en solo lectura, en el catálogo de scripts y en la biblioteca del hub. Un administrador puede copiar cualquier elemento a su propia biblioteca para adaptarlo.

Los scripts están escritos para técnicos de redes en campo: enviar una configuración o una imagen de sistema, hacer copias de seguridad, diagnosticar, configurar puertos y VLAN, recuperar una contraseña perdida, inventariar una red. Primero Cisco IOS e IOS-XE.

> Escrito para Relais 1.0 y posteriores. Un hub hace las comprobaciones de `relais-hub check-library` al leer la fuente.

## Organización

El catálogo se ordena por fabricante, o por dominio para lo que no depende de ningún fabricante:

```
relais-library.yaml                        cabecera del catálogo (formato, nombre, descripción)
<fabricante>/scripts/<familia>/<slug>/     un script: relais.yaml + run.sh
<fabricante>/configs/<familia>/<nombre>/   una configuración tipo: fichier.yaml + el archivo
network/scripts/<slug>/                    scripts independientes del fabricante (en la caja)
tests/                                     una prueba por script, biblioteca de ayuda simulada
tools/verifier.py                          reglas de la casa (complementa relais-hub check-library)
docs/scripts.md                            cómo escribir un script para este catálogo (en inglés)
```

El hub encuentra un elemento esté donde esté: una carpeta que contiene `relais.yaml` es un script, una carpeta que contiene `fichier.yaml` es una configuración tipo. La ruta padre de un elemento (`cisco/scripts/ios`) se convierte en su carpeta en el hub. Los slugs (nombres de las carpetas de elementos) son únicos en todo el catálogo.

Los scripts, los manifiestos y los mensajes están en inglés. Las claves de los manifiestos (`nom`, `parametres`, `libelle`…), los identificadores de parámetros y los valores de las opciones forman parte del formato Relais y no cambian.

El repositorio no incluye ninguna imagen de sistema (por licencias): cada uno aporta las suyas. Ningún archivo supera 16 MiB.

## Scripts

| Carpeta | Script | Qué hace |
|---|---|---|
| `cisco/scripts/ios` | `push-config` | Envía un archivo de configuración desde la caja (TFTP o HTTP) a la startup-config (reemplazada) o a la running-config (fusionada) |
| `cisco/scripts/ios` | `push-ios` | Envía una imagen IOS: espacio libre, copia, `verify /md5`, `boot system` (la imagen anterior queda de respaldo), guardado, reinicio a petición |
| `cisco/scripts/ios` | `ios-upgrade` | Actualización IOS asistida lanzada por el cliente desde una operación preparada: cada salvaguarda se vuelve a comprobar, la configuración va al hub primero, versión comprobada al volver, alerta si el equipo no vuelve |
| `cisco/scripts/ios` | `replace-config` | Reemplaza toda la running-config (`configure replace` con reversión automática) |
| `cisco/scripts/ios` | `backup-config` | Hace que el equipo copie su running-config y su startup-config a la caja por TFTP; el hub las guarda en las configuraciones del sitio |
| `cisco/scripts/ios` | `get-config` | Recupera la running-config, la startup-config y `show version` por la sesión, enviadas al hub como archivos; las configuraciones se guardan en las configuraciones del sitio (rol `sauvegarde-config`, panel « Guardar la configuración ») |
| `cisco/scripts/ios` | `diagnostic` | Informe de estado en solo lectura |
| `cisco/scripts/ios` | `inventory` | Inventario legible: software, números de serie y módulos, vecinos CDP/LLDP, interfaces, en un informe Markdown enviado al hub; da las interfaces y las VLAN a los formularios (rol `inventaire`, botón « Leer ») |
| `cisco/scripts/ios` | `base-config` | Nombre, dominio, usuario local, enable secret, banner, NTP, SSH v2, VTY |
| `cisco/scripts/ios` | `vlan-trunk` | Crea una VLAN y la añade a los trunks 802.1Q |
| `cisco/scripts/ios` | `access-ports` | Puertos de acceso: VLAN de datos y de voz, PortFast, BPDU Guard |
| `cisco/scripts/ios` | `port-security` | Seguridad de puerto: configuración, estado, recuperación |
| `cisco/scripts/ios` | `errdisable` | Puertos en err-disabled: causa, recuperación, recuperación automática |
| `cisco/scripts/ios` | `find-mac` | Encuentra el puerto de una dirección MAC; a petición, sigue CDP de switch en switch (solo direcciones privadas) |
| `cisco/scripts/ios` | `cable-test` | Prueba de cable TDR, explicada par por par |
| `cisco/scripts/ios` | `poe-restart` | Corta y restablece el PoE de puertos |
| `cisco/scripts/ios` | `cdp-descriptions` | Descripciones de interfaces a partir de los vecinos CDP y LLDP |
| `cisco/scripts/ios` | `monitoring` | SNMPv3, syslog, zona horaria, NTP |
| `cisco/scripts/ios` | `dhcp-snooping` | DHCP snooping con puertos de confianza |
| `cisco/scripts/ios` | `flash-cleanup` | Lista las imágenes inactivas de la flash y borra las indicadas tras confirmación |
| `cisco/scripts/ios` | `password-recovery` | Recuperación de contraseña por ROMMON (consola) |
| `cisco/scripts/ios` | `factory-reset` | Restablecimiento de fábrica (consola) |
| `cisco/scripts/iosxe` | `push-ios-install` | Actualiza toda una pila en modo INSTALL, con la versión comprobada en cada miembro |
| `cisco/scripts/iosxe` | `ios-upgrade-install` | Actualización asistida de un conmutador solo en modo INSTALL, lanzada por el cliente desde una operación preparada |
| `cisco/scripts/iosxe` | `bundle-to-install` | Pasa un Catalyst 9000 del modo BUNDLE al modo INSTALL |
| `cisco/scripts/iosxe` | `stack-status` | Miembros y cables de la pila, prioridad, renumeración |
| `cisco/scripts/iosxe` | `install-cleanup` | `install remove inactive` |
| `cisco/scripts/router` | `router-internet-base` | WAN (DHCP o fija), NAT overload, DHCP en la LAN, administración solo desde la LAN |
| `cisco/scripts/router` | `router-diagnostic` | Informe de estado de un router |
| `network/scripts` | `discovery` | Inventario no intrusivo de los equipos alcanzables desde la caja (ARP, ping, lista corta de puertos, LLDP/CDP, DHCP, mDNS, NetBIOS), en un informe Markdown; se ejecuta en la propia caja |

Configuraciones tipo (`cisco/configs/`): `access-switch-base`, `core-switch-base`, `isr-router-base`. Adáptelas antes de enviarlas: las líneas que hay que cambiar llevan la marca `ADAPT`.

Cada `relais.yaml` incluye `compatibilite` y `notes`. Léalos: algunos comandos dependen de la plataforma o de la versión del software.

## Contrato de ejecución (resumen)

El contrato completo está en [docs/scripts.md](docs/scripts.md). En resumen:

- los parámetros llegan como variables de entorno `RELAIS_PARAM_<ID>` (ID en mayúsculas). Un parámetro `fichier` da el nombre servido por la caja, más `RELAIS_PARAM_<ID>_MD5` y `RELAIS_PARAM_<ID>_TAILLE` (bytes). La caja sirve el archivo por TFTP (puerto 69) y HTTP (puerto 8069);
- un parámetro de credencial da `RELAIS_<ID>_USER`, `_PASS` y `_ENABLE`, que usa la biblioteca de ayuda; las credenciales pertenecen al sitio y nunca aparecen en una línea de comandos ni en la salida;
- `RELAIS_CONNEXION` vale `console:<n>`, `ssh:<dirección>` o `telnet:<dirección>`; los valores de una elección múltiple van separados por un espacio;
- la biblioteca de ayuda en shell se carga desde `RELAIS_AIDE`: `relais_connect`, `relais_envoyer`, `relais_envoyer_secret`, `relais_attendre_invite`, `relais_console_login`, `relais_break`, `relais_ip_vers`, `relais_deposer`, `relais_fin`;
- la caja solo acepta una subida TFTP durante una ejecución, desde la dirección del equipo anunciada con `relais_ip_vers`;
- el progreso se escribe en líneas `@etape N ok|ko mensaje`. El código 0 indica éxito; si no, la última línea explica el motivo;
- nada destructivo sin un parámetro de confirmación explícito, ningún equipo queda en ROMMON, y cada parámetro de texto libre se valida con una lista blanca antes de llegar al equipo.

## Pruebas

```sh
sh tests/lancer.sh               # validador y todas las pruebas
sh tests/lancer.sh push-ios      # un solo script, por su slug
RELAIS_AIDE=reelle sh tests/lancer.sh   # las mismas pruebas con la relais.sh real (RELAIS_DEPOT=<repositorio de Relais>)
```

Se necesitan `sh`, `awk` y Python 3 con PyYAML (para el validador). Cada caso de prueba escribe en una carpeta temporal nueva, bajo `$TMPDIR`.

## Licencia

MIT. Véase [LICENSE](LICENSE).
