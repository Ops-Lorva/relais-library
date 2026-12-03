<p align="center"><a href="README.md">English</a> · <a href="README.fr.md">Français</a> · <b>Español</b></p>

# relais-library

**El catálogo oficial de scripts y configuraciones tipo para [Relais](https://github.com/Ops-Lorva/relais).**

Un hub Relais lee este repositorio como una *fuente*. Cada script y cada configuración tipo aparece, en solo lectura, en el catálogo de scripts y en la biblioteca del hub. Un administrador puede copiar cualquier elemento a su propia biblioteca para adaptarlo.

Los scripts están escritos para técnicos de redes en campo: enviar una configuración o una imagen de sistema, hacer copias de seguridad, diagnosticar, configurar puertos y VLAN, recuperar una contraseña perdida. Primero Cisco IOS e IOS-XE.

> La ejecución de scripts desde el hub llega con el hito 3 de Relais. Hasta entonces, los scripts se catalogan aquí y se prueban con una biblioteca de ayuda simulada.

## Organización

```
relais-library.yaml                 cabecera del catálogo (formato, nombre, descripción)
scripts/<fabricante>/<familia>/<slug>/   un script: relais.yaml + run.sh
configs/<fabricante>/<familia>/<nombre>/ una configuración tipo: fichier.yaml + el archivo
tests/                              una prueba por script, biblioteca de ayuda simulada
tools/verifier.py                   validador del catálogo (hasta relais-hub check-library)
```

La ruta padre de un elemento (`cisco/ios`) se convierte en su carpeta en el hub. Los manifiestos y los mensajes de los scripts están en francés, el idioma del formato de scripts de Relais.

El repositorio no incluye ninguna imagen de sistema (por licencias): cada uno aporta las suyas. Ningún archivo supera 16 MiB.

## Scripts

| Carpeta | Script | Qué hace |
|---|---|---|
| `cisco/ios` | `pousser-config` | Envía un archivo de configuración desde la caja (TFTP o HTTP) a la startup-config (reemplazada) o a la running-config (fusionada) |
| `cisco/ios` | `pousser-ios` | Envía una imagen IOS: espacio libre, copia, `verify /md5`, `boot system` (la imagen anterior queda de respaldo), guardado, reinicio si se pide |
| `cisco/ios` | `remplacer-config` | Reemplaza toda la running-config (`configure replace` con vuelta atrás automática) |
| `cisco/ios` | `sauvegarde-config` | Copia la running-config y la startup-config a la caja |
| `cisco/ios` | `diagnostic` | Informe de estado en solo lectura |
| `cisco/ios` | `config-base` | Nombre, dominio, usuario local, enable secret, banner, NTP, SSH v2, VTY |
| `cisco/ios` | `vlan-trunk` | Crea una VLAN y la añade a los trunks 802.1Q |
| `cisco/ios` | `ports-acces` | Puertos de acceso: VLAN de datos y de voz, PortFast, BPDU Guard |
| `cisco/ios` | `port-security` | Seguridad de puerto: configuración, estado, recuperación |
| `cisco/ios` | `errdisable` | Puertos en err-disabled: causa, recuperación, recuperación automática |
| `cisco/ios` | `trouver-mac` | Encuentra el puerto de una dirección MAC siguiendo CDP de switch en switch |
| `cisco/ios` | `test-cable` | Prueba de cable TDR, explicada par por par |
| `cisco/ios` | `poe-relancer` | Corta y restablece el PoE de puertos |
| `cisco/ios` | `descriptions-cdp` | Descripciones de interfaces a partir de los vecinos CDP y LLDP |
| `cisco/ios` | `supervision` | SNMPv3, syslog, zona horaria, NTP |
| `cisco/ios` | `dhcp-snooping` | DHCP snooping con puertos de confianza |
| `cisco/ios` | `nettoyage-flash` | Borra las imágenes inactivas de la flash |
| `cisco/ios` | `mot-de-passe-perdu` | Recuperación de contraseña por ROMMON (consola) |
| `cisco/ios` | `remise-a-zero` | Restablecimiento de fábrica (consola) |
| `cisco/iosxe` | `pousser-ios-install` | Actualiza todo un stack en modo INSTALL y comprueba la versión de cada miembro |
| `cisco/iosxe` | `bundle-vers-install` | Pasa un Catalyst 9000 del modo BUNDLE al modo INSTALL |
| `cisco/iosxe` | `pile-etat` | Miembros y cables del stack, prioridad, renumeración |
| `cisco/iosxe` | `nettoyage-install` | `install remove inactive` |
| `cisco/routeur` | `routeur-base-internet` | WAN (DHCP o fija), NAT overload, DHCP en la LAN, administración solo desde la LAN |
| `cisco/routeur` | `routeur-diagnostic` | Informe de estado de un router |

Configuraciones tipo: `switch-acces-base`, `switch-coeur-base`, `routeur-isr-base`. Adáptelas antes de enviarlas: las líneas que hay que cambiar llevan la marca `A ADAPTER`.

Cada `relais.yaml` incluye `compatibilite` y `notes`. Léalos: algunos comandos dependen de la plataforma o de la versión del software.

## Contrato de ejecución (resumen)

El contrato completo está en la documentación de Relais (`docs/scripts.md`). En resumen:

- los parámetros llegan como variables de entorno `RELAIS_PARAM_<ID>` (ID en mayúsculas). Un parámetro `fichier` da el nombre servido por la caja, más `RELAIS_PARAM_<ID>_MD5` y `RELAIS_PARAM_<ID>_TAILLE` (bytes). La caja sirve el archivo por TFTP (puerto 69) y HTTP (puerto 8069);
- un parámetro de credencial da `RELAIS_<ID>_USER`, `_PASS` y `_ENABLE`, que usa la biblioteca de ayuda;
- `RELAIS_CONNEXION` vale `console:<n>` o `ssh:<dirección>`;
- la biblioteca de ayuda en shell se carga desde `RELAIS_AIDE`: `relais_connect`, `relais_envoyer`, `relais_envoyer_secret`, `relais_attendre_invite`, `relais_console_login`, `relais_break`, `relais_ip_vers`;
- el progreso se escribe en líneas `@etape N ok|ko mensaje`. El código 0 indica éxito; si no, la última línea explica el motivo;
- nada destructivo sin un parámetro de confirmación explícito, y cada parámetro de texto libre se valida con una lista blanca antes de llegar al equipo.

## Pruebas

```sh
sh tests/lancer.sh               # validador y todas las pruebas
sh tests/lancer.sh pousser-ios   # un solo script
```

Se necesitan `sh`, `awk` y Python 3 con PyYAML (para el validador). Cada caso de prueba escribe en una carpeta temporal nueva, bajo `$TMPDIR`.

## Licencia

MIT. Véase [LICENSE](LICENSE).
