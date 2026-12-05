# Writing a script for relais-library

This page describes how a script of this catalogue is laid out, what it receives from Relais, and what `tools/verifier.py` and the tests expect. The reference for the Relais format itself is the Relais documentation ([`docs/en/scripts.md`](https://github.com/Ops-Lorva/relais/blob/main/docs/en/scripts.md) in the Relais repository); this page only adds the catalogue conventions. The catalogue targets the Relais 1.0 engine.

## Where it goes

```
<vendor>/scripts/<family>/<slug>/relais.yaml     manifest
<vendor>/scripts/<family>/<slug>/run.sh          POSIX shell script, executable
<vendor>/configs/<family>/<name>/fichier.yaml    configuration template manifest
<vendor>/configs/<family>/<name>/<name>.cfg      the template itself (ASCII only)
network/scripts/<slug>/                          vendor-independent scripts
tests/<slug>.sh                                  one test per script (required)
```

The hub picks up any folder holding `relais.yaml` (a script) or `fichier.yaml` (a template), wherever it sits; `tests/` and `tools/` are ignored. The parent path (`cisco/scripts/ios`) becomes the folder shown in the hub. The slug is the item folder name: English, lower case, words joined by dashes, unique across the whole catalogue.

## Language

Everything a person reads is in English: `nom`, `description`, `libelle`, `aide`, `etapes`, `compatibilite`, `notes`, script messages, comments and generated reports.

These stay as they are, because they belong to the Relais format or to the hub/agent contract:

- the manifest keys (`nom`, `parametres`, `libelle`, `etapes`, `besoin`…) and their fixed values (`technicien`, `equipement`, `texte`, `case`…);
- the parameter identifiers (`acces`, `confirmer`, `enregistrer`…) and therefore the `RELAIS_PARAM_<ID>` variables;
- the choice values in `options` (`etat`, `ajouter`, `remplacer`…), which the script compares against;
- the helper library functions (`relais_connect`, `relais_envoyer`, `relais_envoyer_secret`…) and the `@etape` progress lines.

## Manifest (`relais.yaml`)

Top-level keys: `nom`, `description`, `version`, `public` (`client` or `technicien`), `besoin` (list among `equipement`, `console`, `reseau`, `aucun`), `parametres`, `etapes`, `duree_max` (Go duration, e.g. `15m`, 4 h at most), `executable` (defaults to `run.sh`), and `depose: true` for a script that sends files to the hub with `relais_deposer` (the launch form then offers « file the result in »; the checker requires it exactly when the script calls `relais_deposer`), and `roles` with `familles` for a script the hub launches by itself (below). The catalogue adds two optional keys, `compatibilite` and `notes`: say which platforms and software versions the commands were written for, and what the script will refuse or cannot do.

Parameter identifiers: lower case, digits and `_`, a letter first, 32 characters at most (`_connexion`, `_destination` are reserved to Relais). Parameter keys: `id`, `type`, `libelle`, `aide`, `source`, `filtre`, `dossier`, `visible_si`, `motif`, `requis`, `multiple`, `defaut`, `min`, `max`, `options`. Types: `texte`, `nombre`, `choix`, `case`, `ip`, `reseau`, `vlan`, `interface`, `mot_de_passe`, `identifiant`, `fichier`, `port_console`.

`etapes` lists the step labels in order; step N of the list is announced by `@etape N`.

## What the script receives

- `RELAIS_PARAM_<ID>` for every parameter (ID in upper case); the values of a `multiple` parameter are separated by one space (the `ports` helper also accepts commas). A `fichier` parameter also gives `RELAIS_PARAM_<ID>_MD5` and `RELAIS_PARAM_<ID>_TAILLE` (bytes); the box serves the file over TFTP (port 69) and HTTP (port 8069).
- For an `identifiant` parameter: `RELAIS_<ID>_USER`, `_PASS` and `_ENABLE`, used by the helper library. Never print them, never put them on a command line of the box. Credentials belong to the site of the run; Relais only hands a vault credential to a declared connection of the box (a console, or an SSH address declared by an admin), so a script must not carry it further on its own initiative (`find-mac` only does so when the technician ticks « follow », and only towards a private IPv4 address).
- `RELAIS_CONNEXION`: `console:<port>`, `ssh:<address>` or `telnet:<address>`.
- `RELAIS_AIDE`: path of the shell helper library to source (`relais_connect`, `relais_envoyer`, `relais_envoyer_secret`, `relais_attendre_invite`, `relais_console_login`, `relais_break`, `relais_ip_vers`, `relais_deposer`, `relais_fin`). Each returns 0 on success, 1 on an expected failure (timeout, credential refused, connection impossible), 2 on a usage error, 3 outside a run.

The helper library holds **one session per run**, towards `RELAIS_CONNEXION`, set by Relais: changing the variable does not move the session. `relais_connect ID` logs in and goes to the privileged prompt; over SSH the credential is mandatory. A second `relais_connect` is refused until `relais_fin` (after a reload, call `relais_fin` before reconnecting). To reach another device, open a session from the device itself (`ssh -l …`, as `find-mac` does). `relais_attendre_invite` returns what the device sent, starting with the echo of the command: the `cmd` helper drops that first line, and shifts by one space any device line that starts with `@`, so that a banner, a log line or a CDP/LLDP neighbour can never pass for a step or a structured line of the script. `cmd_raw` keeps the output as sent, for a configuration written to a file; never print its output.

Scripts with `besoin: [reseau]` or `[aucun]` (such as `network/scripts/discovery`) run on the box itself and may also be started by hand, with command-line options; they must work without `RELAIS_AIDE`.

## What the script must do

- Write progress to file descriptor 3 as `@etape N ok|ko message` (`exec 3>&1` first: Relais reads the steps on the standard output).
- Write a produced file (report, saved configuration) in the current folder (the run folder, the only writable place) and send it with `relais_deposer FILE [NAME]`; Relais files it where the run asked (`RELAIS_DESTINATION`), the script never chooses. Exit 0 on success; otherwise the last line says why.
- Check every free-text parameter against an allow-list **on the line where it is read**, with `safe_text NAME VALUE MAX [SET]` (sets: `name`, `phrase`, `secret`, `list`, `ip`, `hex`, `mac`), `safe_number NAME VALUE MIN MAX`, or the `ports` helper. The checker rejects a `RELAIS_PARAM_*` read that goes through none of them.
- Send secrets only with `relais_envoyer_secret`, never through `echo`, `printf`, `fail`, `dialog` or `relais_envoyer`.
- Do nothing destructive without an explicit confirmation parameter (`case`, unticked by default), and never leave a device in ROMMON: check the boot variable again before any reload, and on a failure at the ROMMON prompt, boot the device before exiting (`password-recovery`).
- A file read from the device (hostname in a file name…) goes through an allow-list too (`tr -cd 'A-Za-z0-9._-'`).
- `source: script` (`run.sh --lister ID`) runs without a connection, parameters or credential, 10 s at most: it can only list what the script knows by itself. A list read on the device comes from `source: interfaces` or `vlans` (the « Read » button of the form).
- Stay POSIX `sh` and `awk` (Debian `dash` and `mawk` on the box). Run `shellcheck -s sh`.

Copy the small helpers (`ok`, `fail`, `is_true`, `safe_text`, `safe_number`) from an existing script rather than inventing new ones, so every script reads the same.

## Structured lines, typed deposits and roles

Relais 1.0 reads three structured lines on the standard output (grammar in the Relais documentation) and removes them from the readable output:

- `@interface` and `@vlan`, written by `inventory`: the « Read » button of a form runs it and offers the interfaces and VLANs in the `source: interfaces` and `vlans` lists for 15 minutes. Quote every free value (`nom="…"`, with `\"` and `\\` escaped).
- `@alerte`, only for a device that does not come back after a reload (the hub raises `equipement.non_revenu`).

The hub keeps no device inventory since Relais 0.7: `@equipement`, `@voisin`, `@stockage` and `@fichier` are received and ignored, and the checker refuses them.

`relais_deposer --type running|startup|autre FILE [NAME]` files a configuration in the « Configurations » folder of the site of the run.

**TFTP uploads.** The box only accepts a TFTP upload during a run, from the connection address (SSH or telnet) or from an address announced with `relais_ip_vers` (16 at most); on the console, with no announced address, a single upload within 5 minutes. A script that has the device copy a file to the box (`backup-config`, `push-ios` and the others with the `box_address` helper) announces every active address of the device first, even when the box address is given. Downloads from the box (TFTP or HTTP on 8069) are not limited.

`roles` (closed list: `inventaire`, `inventaire-stockage`, `sauvegarde-config`) and `familles` (`cisco-ios`, `cisco-iosxe`, required with a role) mark the scripts the hub launches from its own buttons: `inventory` (`inventaire`, the « Read » button, without parameters nor credential) and `get-config` (`sauvegarde-config`, the « Save the configuration » panel of the Terminal tab). The credential parameter of a script with a role is never `requis`: without it, the script works on a console or telnet line that asks for no login, failing at once, with a clear message and without retrying, on a login or enable password prompt (`connect_device` helper). `sauvegarde-config` deposits with `--type`. No script of the catalogue carries `inventaire-stockage`, which no screen of Relais 1.0 uses. The checker enforces these rules, the hub (`relais-hub check-library`) the closed lists.

Copy `connect_device` and `last_line` from `get-config` like the other helpers.

## Tests

Each script has `tests/<slug>.sh`. Device scripts run against `tests/aide-factice.sh`, a fake helper library with the same functions, arguments and return codes as the real one, that replays canned device output (echo of the command included) and records what was sent and what was deposited (`depose_type TYPE NAME` checks a typed deposit); box scripts put fake tools (`ip`, `nmap`…) first in `PATH`. `lignes_valides`, `ligne TYPE key=value…` and `pas_de_ligne TYPE` (`tests/outils.sh`) read the structured lines of the output as the agent does; `FAUX_DEPOSER_KO` and `FAUX_CONNECT_KO_APRES=N` make a deposit fail, or the connections after the N-th (a device that does not come back). Cover at least: the normal run, every refusal of a bad parameter, and the confirmation guard. `tests/aide.sh` checks the fake against the Relais contract.

```sh
sh tests/lancer.sh               # checker + every test
sh tests/lancer.sh <slug>        # one script
python3 tools/verifier.py .      # checker alone
RELAIS_AIDE=reelle sh tests/lancer.sh   # same tests, real relais.sh
```

With `RELAIS_AIDE=reelle`, the scripts source the real `deploy/aide/relais.sh` of the Relais repository (`RELAIS_DEPOT`, `../Relais` by default), which calls a fake `relais-agent` (`tests/faux-agent/`) playing the same scenarios: this checks every call goes through the real library with the right arguments, and that a secret never appears in the arguments of `relais-agent`.

A Relais hub also validates the catalogue with `relais-hub check-library <folder>`.

## Configuration templates

`fichier.yaml` holds `nom`, `fichier`, `type: config`, `compatibilite` and `notes`; the hub offers the template as a library file (« Copy to my library »). The template uses RFC 5737 or RFC 1918 example addresses, keeps secrets commented out as `<placeholders>`, marks every line to change with `! ADAPT`, and contains ASCII only (`tests/configs.sh` checks it).
