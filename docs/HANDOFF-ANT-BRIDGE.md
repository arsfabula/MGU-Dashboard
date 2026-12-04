# Handover — pont BLE Sigma → ANT+ *Bicycle Power* émis par Connect IQ

**À lire en premier si tu repars sans contexte.** Ce document s'adresse à la même IA, dans une
session neuve. Il ne suppose rien de la conversation précédente : chaque affirmation porte sa
source (fichier, offset, ligne, log). Il remplace le fil de discussion, pas le carnet de banc.

Date des mesures : 2026‑11‑26. Matériel de validation : **epix Pro 51 mm** (pièce `006-B4314-00`,
fw 28.08, id produit CIQ **`epix2pro51mm`**, produit FIT **4314**) et **Edge Explore**
(`006-B3011-00`, fw 5.40, CIQ 6.0.4, id produit **`edgeexplore`**). SDK Connect IQ
**`connectiq-sdk-win-9.3.0-2026-10-20-95888f262`** (Windows ; les chemins Linux de la section 8 sont
historiques). **État au 2026‑11‑26 soir : toutes les questions de la section 5 sont fermées sur
l'appareil par la sonde `tx.df1` (trois sorties sur l'Edge + trois `.FIT` relus). La suite est la
section 6 : écrire le pont dans `ebike-df`.**

**Décision de conception actée** : le projet émettra **deux profils ANT+** — *Bicycle Power*
(device type 11) pour la puissance du cycliste et la cadence, *LEV* (device type 20) pour la
vitesse, l'assistance, la batterie et l'autonomie. Le détail normatif des deux (configuration de
canal, pages obligatoires, motifs d'entrelacement, mises en page octet par octet, ce que LEV ne
peut **pas** transporter) et la correspondance ANT+ → FIT observée sur un appareil sont dans
**`docs/ANT-PROFILES.md`**. Ce handover ne garde que la recette et l'état.

---

## 1. Le but, et où on en est

**But produit** : la puissance et la cadence de l'eBike (reçues en BLE via le service
propriétaire Sigma `0000fd6d-…`, décodées par `source/Sigma.mc`) doivent entrer dans le
**pipeline natif** de la montre Garmin, pour que FTP, zones de puissance, records et Training
Load fonctionnent. Un *data field* peut afficher des nombres ; il ne peut pas, seul, créer un
capteur.

**État : atteint, mesuré.** Un profil ANT+ *Bicycle Power* (`deviceType 11`) **synthétisé par
Connect IQ est appairé par l'epix Pro comme capteur natif**, et l'activité enregistrée par la
montre contient `record.power` et `record.cadence` avec un `device_info` de source `antplus`.
La preuve est un fichier : `ebike-sandbox/t1-bikepower/logs/25205307891_ACTIVITY.fit`
(section 3). Ce qui restait bloqué depuis la v0.0.11 du banc était la **clé de réseau** :
la recette est la section 2.

Le travail qui reste est du **transport** : prendre la configuration gagnante du banc et la
faire vivre dans `ebike-df` avec de vraies valeurs vélo (section 6), puis la revérifier avec le
même protocole FIT (section 7).

---

## 2. La recette qui marche (recopie-la telle quelle)

Émetteur = **canal maître** sur un **réseau `NETWORK_PRIVATE`** auquel on a **posé la clé ANT+
en 64 et 128 bits** :

| réglage | valeur | source |
|---|---|---|
| type de canal | `Ant.CHANNEL_TYPE_TX_NOT_RX` (0x10) | `t1-bikepower/source/AntBpTest.mc:539` |
| réseau | `Ant.NETWORK_PRIVATE` (index 2) | log `v0.0.14-BPTXEDPR.TXT:7` (`net 2 PRIVATE`) |
| clé 64 bits | `B9 A5 21 FB BD 72 C3 45` (clé ANT+) | `AntBp.NETWORK_KEY` |
| clé 128 bits | `B9 A5 21 FB BD 72 C3 45` **+ 8 octets à zéro** | log `:7` (`key128 [185,…,69,0×8]`) |
| `deviceNumber` (ANT-id) | **252** pour *Bicycle Power*, **253** pour LEV — numéros fixés du produit (décision D6, 2026‑11‑26) | log `:23` (`OPEN id 252`) ; sonde `tx.df1` |
| `deviceType` | **11** (*Bicycle Power*) | `AntBp.DEVICE_TYPE` |
| `transmissionType` | **0x05** — Table 5‑2 du profil : un maître doit `MSN = 0` **et `LSN = 5`**. Joué tel quel sur l'appareil par la sonde `tx.df1` (2026‑11‑26) : l'epix s'appaire et enregistre. Le banc historique avait émis 0 sans conséquence visible, mais il n'y a plus de raison de déroger | exigence : `docs/ant/bicycle-power-5.1.txt` Table 5‑2 ; mesure : sonde `tx.df1`, relectures `CFG tt=5` |
| `messagePeriod` | **8182** ticks (= 8182/32768 s ≈ 4 Hz) | `AntBp.MESSAGE_PERIOD` |
| `radioFrequency` | **57** | `AntBp.RF_CHANNEL` |
| trame | **8 octets** de charge utile | `AntBp.PAYLOAD_LENGTH` |
| pages émises | 0x10 (Table 8‑1) + 0x50 + 0x51 en rotation | `AntBp.SEND_COMMON_PAGES` |

Pourquoi le réseau privé : la doc du SDK dit mot à mot « **Master Channels are not allowed on
the ANT+ Network** » et « **Both 64 and 128 bit keys are required** » pour un réseau privé
(`$SDK/doc/Toybox/Ant/ChannelAssignment.html`). Sur `NETWORK_PUBLIC` et `NETWORK_PLUS`, la même
configuration n'a jamais été découverte par la montre.

Pièges d'écriture déjà payés à ta place :

- un ANT-id tient sur **un octet** : ids déjà employés par le banc — 250 (public), 251 (PLUS),
  **252 (privé, celui qui marche)**. Choisis-en un, documente-le.
- la charge utile ANT fait **8 octets**, pas 9 (une trame à 9 octets a été refusée en v0.0.7).
- `Ant.DeviceConfig` **se construit** : `new Ant.DeviceConfig(config)`. Passer le dictionnaire
  directement à `setDeviceConfig()` est une erreur de compilation (vérifié avec SDK 9.3.0 sur
  `edgeexplore`, dans `t1-bikepower/probe-datafield-ant/`).

Page 0x10 (profil *Bicycle Power* 5.1, Table 8‑1) : octet 0 = 0x10, octet 1 = *update event
count*, octet 3 = cadence, octets 4‑5 = puissance cumulée (u16 LE, en **J**), octets 6‑7 =
puissance instantanée (u16 LE, en W). Pages 0x50/0x51 **requises** par le profil : 0x50 =
révision matérielle (octet 3), fabricant (4‑5), modèle (6‑7) ; 0x51 = révision logiciel
(octet 3), numéro de série u32 (4‑7). Ces valeurs sont **recopiées telles quelles** dans le
`.FIT` de la montre (section 3) — c'est le moyen le plus sûr de vérifier que c'est bien *ton*
émetteur qui a été appairé.

---

## 3. La preuve (à citer, ne pas redémontrer)

`ebike-sandbox/t1-bikepower/logs/25205307891_ACTIVITY.fit` — activité enregistrée par l'epix le
2026‑11‑26 13:21:28 UTC, 10 446 o, en‑tête 14 o avec CRC, profil FIT **21198**, décodée en
entier : « 36 définitions, 113 messages normaux, corps entier lu »
(`logs/v0.0.14-epix-activity-fit-decode.txt`).

**`device_info` à `@0x0cee`** (coupe octet par octet : `logs/v0.0.14-epix-fit-device-info-cut.txt`) :

| champ FIT (n°) | octets | valeur | provenance |
|---|---|---|---|
| `source_type` (25) | `01` | **antplus** | le tube d'entrée est ANT+, pas Connect IQ interne |
| `ant_network` (22) | `01` | **antplus** | réseau ANT+ (notre réseau privé + clé ANT+) |
| `device_type` (1) | `0b` | **11** | notre `deviceType` |
| `serial_number` (3) | `fc 00 00 00` | **252** | notre ANT-id (posé aussi en n° de série page 0x51) |
| `product` (4) | `31 54` | **0x5431** | `AntBp.MODEL_NUMBER` (page 0x50, octets 6‑7) |
| `software_version` (5) | `6e 00` | 110 → **1.1** | `AntBp.SW_REVISION = 11` (page 0x51, octet 3) |
| `hardware_version` (6) | `01` | **1** | `AntBp.HW_REVISION` (page 0x50, octet 3) |
| `manufacturer` (2) | `01 00` | 1 | `AntBp.MANUFACTURER_ID` (réserve, pas une revendication) |
| `ant_device_number` (21) | `00 00` | *non renseigné* (`uint16z` : 0 = invalide) | la montre met le numéro dans `serial_number`, pas là |
| `ant_transmission_type` (20) | `00` | *non renseigné* (`uint8z`) | notre type de transmission n'est pas stocké |

**Cinq valeurs à nous** (252, 0x5431, 1.1, 1, 11) revenues par la radio et rangées dans les
champs d'un capteur **appairé** : le pipeline est le natif.

**Les points, pas seulement les totaux** : 24 messages `record` sur 23 s ; `power` (champ 7)
présent 24/24, 140 → 236 W ; `cadence` (champ 4) + `fractional_cadence` (53) présents 24/24,
66 → 98 rpm. `session`/`lap` : `avg_power` 190, `max_power` 236, `avg_cadence` 82,
`max_cadence` 98, `sport` 2 = `cycling`, `sub_sport` 47 = `e_bike_mountain`,
`sport_profile_name` `eVTT`.

**Contrôle de cohérence** : les valeurs suivaient la rampe synthétique du banc
(+4,00 W/s, +1,333 rpm/s, `AntBpTest.mc:1255-1265`) ; régression sur les records :
**+3,95 W/s** et **+1,33 rpm/s**. Maxima identiques entre records et `session` (236 W, 98 rpm) ;
l'écart de moyenne (195,9 vs 190) vient de la pondération temporelle de `session`, pas d'un
problème. Trois `record` identiques d'affilée = secondes de radio manquées recopiées par la
montre, pas réinventées : les écarts d'`accumulated_power` valent `156, 0, 0, 492 (=3×164), …`.
Les trois premiers records (140, 222, 223 puis retour à 156) sont un artefact de démarrage
d'appairage, sans effet sur les maxima.

**Ce que le même `.FIT` dit du projet `ebike-df`** (utile, et contre-intuitif) : les colonnes
*developer* des records (`Cyclist Power` 0, `Cadence` 1, `Assistance` 2, `Battery` 3,
`Range` 4, `Motor Power` 10, + moyennes 5‑9) sont **exactement** le jeu déclaré par
`ebikedf-fit_contributions.json` et `source/EbikeFitContributor.mc`. Le fichier les attribue à
`application_id 4e184d99-01fc-4d09-bb44-7cf91195dd13`, `application_version 11`
(`developer_data_id @0x00e1`) — pas l'id du `manifest.xml` publié
(`5E8597AA-69D9-11EA-BC55-0242AC130003`) : la version installée sur la montre a été construite
avec un autre identifiant. Leurs valeurs sont **toutes à zéro, 24/24** : le data field du
projet écrivait bien ses colonnes pendant l'essai, ce qui manquait c'était la donnée BLE. Donc
l'ANT+ ne *remplace* pas le data field : avec les deux, la même activité aurait les champs
natifs **et** les colonnes moteur/assistance/batterie alimentées par le BLE.

---

## 4. Ce qui est mesuré faux — ne pas refaire ces pistes

| impasse | preuve |
|---|---|
| Émettre sur `NETWORK_PUBLIC` avec la clé ANT+ demandée | `v0.0.14-BPTXEDGK.TXT` : 31+ trames parties, `f0`, pages 0x50/0x51 dans l'air, 0x46 *Set Network Key* acquitté (`k1`) → **la montre ne trouve rien** |
| Émettre sur `NETWORK_PLUS` comme maître | `v0.0.14-BPTXEDPK.TXT:72` : `tx 0 f91` = 0 trame, un refus par tick ; `sendBroadcast` lève `UnexpectedTypeException: … given null` à `AntBpTest.mc:664` ; `close()` lève aussi. Cause interne non établie, non bloquante |
| Croire `getDeviceConfig()` sur les clés | il renvoie `key64 null` **aussi sur la variante qui fonctionne** (`v0.0.14-BPTXEDPR.TXT:8`) : indicateur à jeter |
| Croire l'acquittement 0x46 | `k1` (acquitté) et non découvert d'un côté, `k0` (jamais envoyé) et appairé de l'autre : **ni nécessaire ni suffisant** |
| Compter sur `Sensor.SensorDelegate` / une API d'injection | `grep setPower|setCadence` dans le SDK 9.3.0 = 0 occurrence ; `Sensor`/`AntPlus` en lecture seule ; `SensorLogging` = accéléro/gyro/magnéto. Aucun essai nécessaire |
| Un *data field* qui serait périphérique / GATT server | non : c'est la contrainte initiale, elle tient |
| Chercher pendant que l'émetteur est en second plan | un Garmin ferme tous les canaux d'une app qui n'enregistre pas d'activité ; **une seule app à la fois** par appareil ; l'émetteur doit rester au premier plan. Nuance mesurée par `tx.df1` : pour un *data field*, la borne réelle est le passage « inactive » de l'app elle-même — un champ de données gardait ses deux canaux maîtres pendant toute l'activité qui l'hébergeait |
| L'Edge comme récepteur de capteurs de puissance | limite commerciale de la gamme : l'Edge ne voit pas les profils *Power*. C'est pourquoi l'Edge était l'émetteur et la montre la juge |

Deux points jamais élucidés, sans effet sur la suite : `tx.edgx` (v0.0.13) n'a jamais démarré
(`LOGS/BPTXEDGX.TXT` à 0 octet, aucune entrée `CIQ_LOG.YML`) ; la cause interne du `null` de
`sendBroadcast` sur PLUS.

---

## 5. Questions — fermées sur l'appareil par la sonde `tx.df1` (2026‑11‑26)

La sonde `tx.df1` (`ebike-sandbox/t1-bikepower/probe-datafield-ant/`, app `type="datafield"`,
v0.0.1→v0.0.5, **trois sorties sur l'Edge Explore**, trois `.FIT` de l'epix relus) a fermé ce qui
suit. Détail chronologique : README du banc ; règles consolidées : section 6 ci-dessous.

1. **Un *data field* obtient-il un canal maître, et le garde-t-il pendant un enregistrement ?**
   **Oui, mesuré, deux à la fois.** Sur l'Edge Explore, l'app de champ de données a obtenu
   252/type 11 **et** 253/type 20 en un seul essai chacun (`a=1`, `f=0` sur toute la sortie) et les
   a gardés `OPEN` de bout en bout des trois sorties, dont 8 min 17 s d'enregistrement actif sur
   l'Edge (`REC START`/`REC STOP` horodatés avec les deux canaux `OPEN`). La règle *Multitasking* de
   la doc ne s'applique qu'au passage « inactive » de l'app elle-même, pas à l'activité qui l'héberge.
   La sous-question « la montre émettrice se découvrirait-elle elle-même » ne se pose plus : décision
   D1, l'émetteur est l'Edge qui tient le BLE, le récepteur est l'epix en appairage natif sans champ
   de données — cas exactement rejoué par les sorties.
2. **La voie « data field » compile et s'exécute** : non seulement compilée, mais exécutée sur
   l'appareil, émission réelle (`n` croît d'une trame par tick pendant que l'écran est actif) et
   enregistrement complet côté récepteur : `device_info` **nommé** (`serial_number=252`,
   `manufacturer=1`, `product=21553`) et `record.power`/`cadence`/`enhanced_speed`/
   `ebike_battery_level`/`ebike_travel_range` aux valeurs posées par la sonde.
3. **Que faire quand le BLE Sigma tombe** : **décidé** — continuer d'émettre les valeurs invalides
   `0xFF` plutôt que de rendre l'antenne, pour ne pas casser l'appairage côté récepteur.
4. **Quel ANT-id publier** : **décidé** (D6) — 252 et 253, fixes. Reste à trancher à l'écriture, sans
   bloquer : la politique de collision si un capteur réel du réseau porte le même (id, device type).
5. **Le profil *LEV*** : conçu et payé — pages 1/2/3 construites et vérifiées octet par octet, et
   l'epix les enregistre (`ebike_battery_level`, `ebike_travel_range`, `enhanced_speed`). Les colonnes
   FIT attendues sont **`ebike_battery_level` (118) et `ebike_travel_range` (117)**, pas
   `motor_power`/`battery_soc` (absents du dictionnaire comme de l'enregistrement).
6. `minSdkVersion` : la sonde a tourné avec `minSdkVersion="3.1.0"` sur l'Edge Explore (CIQ 6.0.4) —
   la valeur du produit convient pour cette cible. Les autres produits restent à vérifier à
   l'export, comme d'habitude.

## 5bis. Deux acquis qui changent la forme du pont (mesurés, pas devinés)

- **Un récepteur fige au démarrage de son activité ce qu'il enregistre.** À la sortie n° 2, le canal
  était ouvert et émetteur et l'epix l'a déclaré — sans `serial_number` et sans `power` : les pages
  d'identification n'étaient pas encore parties. Donc : le pont ouvre ses canaux au démarrage de
  l'app, **avant** tout enregistrement, et la **première trame après chaque ouverture doit être la
  page fabricant 0x50, suivie de la page produit 0x51** (la sonde, en décalant sa phase d'une trame,
  a fait attendre l'identification 2 min 57 s — c'est le `.FIT` qui l'a montré, pas un test).
- **Le pompage par l'écran ne suffit pas.** Le dessin d'un champ de données s'arrête écran éteint :
  `PUMP GAP` mesurés jusqu'à 43 s, le canal reste ouvert mais **aucune trame ne part** pendant ce
  temps. `Toybox.Timer` n'est pas disponible dans une app de champ de données (mesuré : l'app meurt
  au premier `start()`). Le pont doit être pomé par l'arrivée des trames BLE — celles du produit
  continuent pendant l'écran éteint (le produit affiche des données à jour au réveil ; à confirmer
  par compteur sur la première sortie réelle avec le pont).

Deux corrections de mes propres notes, pour que rien ne se répète : `accumulated_power` 80 104 J
relevé dans un `.FIT` **n'était pas notre compteur** (nous n'avions émis que 59 850 J) — c'est le
total que le récepteur intègre depuis la puissance instantanée ; le champ cumulé u16 de la page 0x10
boucle à 65 535 et ce récepteur l'ignore. Et « MD_0015 » n'existe pas dans le profil *Bicycle
Power* : la source du « au moins 1 fois sur 121 » est la Table 7‑3 (`:1066-1141`, `:2493`).

---

## 6. La tâche concrète, dans l'ordre (le pont dans `ebike-df`)

**Étape 0 jouée** : la sonde a tourné sur l'appareil, les questions de conception sont fermées
(section 5). Les règles complètes à respecter sont celles de la section 5bis plus celles-ci,
détaillées dans le document de design `~/.opencode/plan/ant-bridge-design.md` §4 — si ce fichier
n'est pas sous la main, cette section suffit.

1. `iq:uses-permission id="Ant"` dans `manifest.xml` (le produit ne l'a pas).
2. Un module de pont dans `source/` : la **mise en page des pages** et la **machine à états du
   canal** se reprennent telles quelles de la sonde de banc v0.0.5
   (`t1-bikepower/probe-datafield-ant/source/Pages.mc`, `MasterChannel.mc` — décodage de
   `channelClosed` 0x40/7, phase `sinceOpen` avec 0x50 à la trame 0 et 0x51 à la 1, puis une fois
   par 121 ; deux canaux **indépendants**, périodes 8182/8192 non unifiées, RF 57, réseau privé +
   clé ANT+ 64 et 128). Les **valeurs** viennent du modèle existant (`Sigma.mc:15-25`,
   `EbikeData`), pas d'une rampe ; le pompage se fait **à l'arrivée des trames BLE**, jamais sur une
   horloge d'écran (section 5bis). Cadence = cadence de la donnée (D8, écart au 4 Hz du profil
   assumé et mesuré sans effet sur l'enregistrement) ; données périmées → `0xFF` sans fermer le
   canal ; champ cumulé u16 émis avec son wrap de 65 535, sans lui prêter de sens.
3. Toggle du pont dans `EbikeSettings`, **désactivé par défaut** (D5), chaînes dans les quatre
   langues (piège n° 19 du `HANDOFF-NOUVELLE-SESSION.md`) ; indicateur d'état (D7) : aucun canal /
   1 canal / 2 canaux + compteur de reprises.
4. Journal : transitions de canal et échecs nommés uniquement. **Jamais les rotations de pages** —
   une rotation n'est pas une transition ; le journal de l'appareil tourne à ~5 ko et perd sa tête.
5. **Jalon de taille avant d'aller plus loin** : build `enduro` avec `--build-stats 1` sur arbre
   propre (gen/mir/bin vidés) — le plafond qui compte est **32 768**, pas le « 131 072 available »
   (piège n° 22) ; marge actuelle du produit : **9 101 B**. Ordre de grandeur connu : la sonde
   complète (UI + Trace + tests embarqués) fait 10 549 B ; le pont, lui, doit rester sous la marge.
   Builds `-l 2` sans avertissement sur `edgeexplore` + les cibles du produit.
6. Sortie réelle avec le FD6D, puis **vérification par `.FIT`** (section 7) : `device_info` nommés
   aux deux ids, `record.power`/`cadence`, `ebike_battery_level`/`ebike_travel_range`. Toute
   variation validée sur le vélo avant `git push`, version incrémentée à chaque publication.

---

## 7. Protocole de vérification (le seul qui compte)

Le critère n'est pas « des watts s'affichent dans l'app ». C'est : une activité
**Cycling / e‑Bike / Indoor Bike** enregistrée par la montre contient `record.power` **et**
`record.cadence`, avec un `device_info` dont `source_type` = `antplus` et `serial_number` =
l'ANT-id choisi.

Outils — Python 3, sans dépendance, transférables tels quels :

```sh
python3 tools/fitpeek.py <activité.fit>                 # messages, capteurs déclarés, recoupements
python3 tools/fitpeek.py --records <activité.fit>       # tous les records, offsets @0x…
python3 tools/fitfields.py <activité.fit> <@offset>     # un enregistrement, champ par champ
python3 tools/fit-profile-export.py                     # régénère docs/fit/profile-21.171.json
```

`tools/` et `docs/fit/profile-21.171.json` sont dans `ebike-sandbox/t1-bikepower/`. Le
dictionnaire vient du **profil généré du SDK FIT 21.171** (redistribué par `fitdecode` 0.11.0) :
120 messages, 1 386 champs, 17 types de base, 143 champs avec énumération résolue par nom de
champ. **Règle absolue : aucun numéro de champ récité de mémoire.** Trois tables recopiées
étaient fausses (`record.power` cru champ 5, `record.timestamp` cru champ 0 — le champ 0 est
`position_lat`). Le décodeur est validé sur un fichier qui n'est pas à nous :
`docs/fit/validation-sdk-pitchcounter.txt` (l'exemple `pitch_counter_8_pitches.FIT` du SDK,
21 définitions / 123 messages, lu en entier).

Points de contrôle dans l'ordre : en-tête (le 1ᵉʳ octet **est** la longueur d'en-tête, 12 ou 14 ;
taille du corps aux octets 4‑8 ; magie `.FIT` en 8‑12 ; contrôle
`en-tête + corps + 2 == taille du fichier`, affiché `COHÉRENT`) ; tableau « capteurs déclarés » ;
`recoupement records ↔ session/lap` (les maxima doivent tomber juste) ; horodatages FIT =
secondes UTC depuis 1989‑12‑31.

### Le journal de l'appareil, format 0.1.1 (instrumentation temporaire)

Depuis 0.1.1, `MGUDASH.TXT` porte deux lignes de plus (la ligne `HB` et les transitions BLE), et
deux lignes de moins. C'est la monture qui doit fermer les deux questions ouvertes (§11) ; **elle
sera retirée après la campagne**, ce paragraphe avec elle.

- `HB t=<s> rx1=<n> age=<ms> w=<W> cad=<rpm> mot=<W> sent=<n> open=<0-2> bp n=<n> ack=<n> rf=<n>
  rd=<n> c=<8 compteurs> p=<8 octets> lv n=<n> ack=<n> rf=<n> rd=<n>`
  — toutes les 10 s depuis la campagne de réception (avant : 30 s, et sans les deux suffixes).
  `w=`/`cad=` sont exactement les valeurs posées dans la page 0x10 (`emitBpPower`), `mot=` la
  puissance moteur que l'Edge affiche dans sa cellule « Moteur » : c'est ce qui départage
  « les deux écrans ne montrent pas la même grandeur » de « le FD6D sous-déclare ». `rx1=` compte
  les notifications RX1 réellement reçues — le débit du vélo, à comparer à `sent=` et aux frames
  `.FIT` ; `age=` donne l'âge du modèle en ms (`2147483647` = jamais rien reçu).
  Les deux suffixes sont **par canal** (`bp` puis `lv`, convention relue par `hbparse.py`) : la
  source en est `AntChannel.tally`, et c'est ce que la pile radio répond à *nos* trames —
  `n=` trames émises (même vocabulaire que `stateLine`), `ack=` confirmées par un pair
  (événement RF `01 01`), `rf=` événements RF d'un autre code que la fermeture (dont le `01 03`
  que la sortie 3 portait 116 fois sur le BP et 61 sur le LEV), `rd=` **page reçue sur notre
  canal**, donc vient d'ailleurs que de nos `send()`. Ce que la sortie 3 y a réellement posé,
   octets en clair : `4e` (message ANT *Extended ID Broadcast*), `41` (*Extended ID Response*),
   `51` (*Extended ID Request*) et les messages de gestion `42`/`43`/`45`. **Ce ne sont pas des
   pages de données** — l'annotation « LEV Main » écrite ici au départ était fausse, corrigée le
   2026-11-27 — mais ils prouvent qu'un autre appareil participe au canal : l'événement RF code 3
   de la sortie 3 porte l'identifiant étendu d'un tiers émetteur, `0x02185190`, qui n'est pas le
   nôtre (ni le serial du FD6D, `3341517819`, lu dans son propre `.FIT`).
  Un canal jamais demandé (monture `LEV_DISABLED` de la phase B, ou jamais accordé) rend des
  zéros. Les compteurs sont absolus et monotones : les taux se calculent hors de l'appareil, sur
  le journal, jamais en empilant des lignes.
  `c=` est l'**histogramme des huit codes d'événement RF** (`AntChannel.rfCodeCounts`, table 4-2
  du profil ANT Network) : la campagne a mesuré 1458 émissions du canal BP sans un seul code 1 et
  1737 événements d'un code inconnu — les compteurs agrégés ne peuvent pas dire lequel. `p=` est
  **la dernière page remise à la pile, octet par octet** (`AntChannel.lastPage`, `pageHex`) : la
  montre enregistre 0-28 W pendant que notre modèle porte 40-190 W, alors que la cadance passe
  fidèlement ; la seule façon de savoir si l'octet est à nous est de le lire. Ces deux champs ne
  sont posés que sur le canal BP — les pages LEV, elles, arrivent (la batterie est lue à la
  montre), et chaque octet de la ligne est retiré au temps d'enregistrement de l'appareil.
- ~~`EVT mid=<id> <octets hex>`~~ — retiré pour la campagne : ces lignes disaient déjà tout des
  trois formes ci-dessus et consommaient l'essentiel des 5 ko du journal, qui tourne en `.BAK`.
  Les compteurs les remplacent exactement, en 60 octets par battement.
- **Budget, mesuré** : une ligne `HB` complète fait **130 octets sans page, 152 avec** (mesuré par
  le test `radioSuffixCarriesPerChannelCounters`, qui l'affiche). Un fichier de 5 ko tient donc
  ~33 lignes (**~5,5 min**), les deux ~11 min. **Coût payé et à ne pas refaire** : la campagne du
  2026-11-27 a fait tourner le journal en cours de route — le `.BAK` ne contient que le début de la
  phase A (t=0..104) et le `.TXT` que la fin de la phase C (t=380..433) ; le milieu est perdu.
  Le journal doit donc être copié **pendant** chaque phase (marquer une pause et brancher), pas
  seulement à la fin.
- `BLE UP` / `BLE DOWN` — les transitions du lien BLE, là où `_model.connected` bascule. La
  sortie 2 n'avait aucune de ces lignes : « le lien était-il encore ouvert à 10:36 ? » se lira.

Ne sont plus journalisés : `REC START/STOP/RESUME/PAUSE` et `APP STOP` (les récaps `logSummary`,
premier rognage autorisé par le plan — la ligne HB, tous les 10 s depuis la campagne, porte
`open=` en continu).
La cellule d'écran « ANT+ x/2 » (décision D7) est sortie du produit : l'indicateur visible est
devenu « -- » sur toute valeur périmée, et l'âge se lit dans `age=`. Les lignes `ANT BP TRY/OPEN/
FAIL/CLOSED BY STACK` restent inchangées.

---

## 8. Copier le banc sur Windows, et ce que le simulateur décide (ou pas)

Le banc `ebike-sandbox/` **est devenu un dépôt git** le 2026‑11‑26 (local, jamais poussé) :
`C:\Users\greg\git\ebike-sandbox`, base `55f3bca` → `ec2d5a1` et la suite. Son README est le
carnet chronologique complet. Contenu utile, chemins relatifs à `t1-bikepower/` :

```
probe-datafield-ant/source/          ← Pages.mc (pages vérifiées octet par octet) et
                                       MasterChannel.mc (machine à états du canal, v0.0.5) :
                                       le modèle à reprendre pour le pont
source/AntBpTest.mc                  ← la watch-app de banc, tx.edgpr = configuration connue bonne
tools/                               ← fitpeek.py, fitfields.py, fitprobe.py, fit-profile-export.py
docs/fit/profile-21.171.json         ← dictionnaire FIT (SDK 21.171) utilisé par les outils
docs/ant/                            ← profils ANT+ Bicycle Power 5.1 et LEV (PDF + texte)
logs/                                ← logs de tournées + les .FIT de preuve et leurs décodages
README.md                            ← le carnet complet (chronologique)
```

Chemins actuels (Windows) : `C:\Users\greg\git\ebike-df` (dépôt produit),
`C:\Users\greg\git\ebike-sandbox\t1-bikepower` (banc),
`C:\Users\greg\AppData\Roaming\Garmin\ConnectIQ\Sdks\connectiq-sdk-win-9.3.0-2026-10-20-95888f262`
(SDK ; `bin/monkeyc.bat`, `bin/monkeydo.bat`, `bin/simulator.exe` — le simulateur s'appuie sur le
port 1234, pas 1200). Les chemins Linux (`/media/greg/media/kDrive/...`) sont historiques.

**Sur le simulateur, sois explicite sur ce qu'il prouve.** Il décide, sans radio : est-ce que le
code compile pour la cible ; est-ce que les API ANT sont *autorisées* au type d'app (data field /
watch‑app) et ce qu'elles renvoient (`cfg true` / `open true` / `tx true` ou une exception) ;
est-ce que la construction des pages et l'intégrale de puissance sont justes ; est-ce qu'un
crash existe. **Il ne décide pas** : la découverte et l'appairage par la pile native (c'est une
histoire de réseau, de clé et de radio), ni le contenu réel d'un `.FIT` d'activité sur
l'appareil. Sur ce banc, le simulateur Linux était inutilisable (`libwebkit2gtk-4.0.so.37`
absent), donc **tout ce qui est écrit ici vient de l'appareil réel** — garde cette discipline :
le simulateur pour la logique, l'appareil pour la radio et le `.FIT`.

Transfert sur les appareils : l'Edge se monte en vfat (`/media/greg/GARMIN`, absent entre les
builds) ; **la montre ne expose pas de volume**, c'est du MTP, pris en main à la main par
l'utilisateur (`gvfsd-mtp`, `pkill -x gvfsd-mtp` si bloqué).

---

## 9. Pièges d'API Connect IQ (SDK 9.3.0) déjà payés

- `Ant.DeviceConfig` : `new Ant.DeviceConfig(dictionnaire)`. Le dictionnaire seul est refusé,
  qu'il soit à forme fixe ou `new Dictionary()`.
- Une clé « non demandée » = **ne pas mettre la clé** dans le sac : `networkKey64Bit` refuse
  `null` à la compilation.
- La trame ANT = **8** octets. `Ant.Message.DATA_PAYLOAD_LENGTH` n'est pas résoluble à la
  compilation ; déclare la constante toi-même.
- Un `catch` **ne voit pas** les variables déclarées dans son `try`, et le type d'une variable
  locale est toujours inféré (`var ch as Ant.GenericChannel?` → « Invalid explicit typing of a
  local variable »). D'où : le canal est pris par le constructeur, stocké dans un membre typé,
  et tout `close()`/`release()` est protégé — `close()` sur un canal acquis mais jamais
  configuré lève.
- Pas de mot-clé `foreach` : `for (var i = 0; i < list.size(); i += 1)`. `or`/`and` sont
  réservés. `[Number]` est un tableau **figé**.
- Alignement de texte : `Graphics.TEXT_JUSTIFY_LEFT` (pas `TEXT_ALIGNMENT_LEFT`).
- Un projet `type="datafield"` a une entrée `Application.AppBase` (cf. `source/EbikeField.mc:658`)
  ; une classe `WatchUi.DataField` *qui n'est pas l'entrée* garde `onUpdate(dc)` ;
  `setString`/`setReturnValue` ne sont pas résolus sur une classe prise comme entrée.
- Journal d'app : `System.println` + un fichier `.TXT` **du même nom que le `.PRG`** dans
  `Garmin/Apps/LOGS/`, **créé à l'avance** (`CIQ_LOG.YML` ne sert qu'aux crashs non gérés et
  est cumulatif). Le nom du `.PRG` fait **8 caractères maximum**. Le `.TXT` tourne vers ~5 ko
  en `.BAK`, et ce qui disparaît est **le début** — là où sont les lignes utiles. Écris une
  erreur **une fois** (`Speaker.failure()`), `printStackTrace()` une fois, et budgette
  (`TRACE_LIMIT = 60` lignes par canal) : une exception relancée par tick écrivait sa pile à
  chaque tick.
- Le `.PRG.debug.xml` annote les piles : garde-le à côté du `.PRG` quand tu joues une variante.
- **Identité par variante** : chaque variante du banc a son propre `iq:application id`, son
  `@Strings.AppName` et son nom de `.PRG`, écrits par `build.sh` (sinon l'appareil ne garde
  qu'une seule entrée). Les constantes de conformité, elles, ne varient pas.

---

## 10. Où reprendre, en trois lignes

1. **Écrire le pont dans `ebike-df`** en suivant la section 6 : plus aucune question ANT+ n'est
   ouverte. Modèles à reprendre : `Pages.mc` et `MasterChannel.mc` de la sonde v0.0.5 ; valeurs du
   modèle existant (`EbikeData`, `Sigma.mc`), pompage sur les trames BLE.
2. **Premier jalon avant toute sortie** : taille `enduro` sur arbre propre (plafond 32 768, marge
   9 101 B), builds `-l 2` sans avertissement, tests unitaires. Puis sortie réelle avec le FD6D et
   vérification par `.FIT` (section 7) : `device_info` nommés 252/253, `record.power`/`cadence`,
   `ebike_*`.
3. Toute question ANT+ neuve se juge au banc, pas dans le code produit : `tx.edgpr` reste la
   configuration connue bonne, `tx.df1` le modèle de cycle de vie (pas de cadence), `tx.edgk` /
   `tx.edgpk` / `tx.edgp` les négatifs documentés. Son README est le détail chronologique ; ce
   document est l'état.

---

## 11. Sorties du 2026‑11‑27 : ce que les quatre `.FIT` et le journal disent

Le produit 0.1.0 (pont par défaut activé) a été monté deux fois. Les fichiers sont copiés dans
`ebike-sandbox/t1-bikepower/logs/` : `25212883695` = epix sortie 1, `25213627839` = epix sortie 2,
`25213688396` / `25213688432` = Edge (mêmes tailles que `E:\Garmin\Activities\2026‑11‑27‑*.fit`).
Journal de l'appareil : 27 lignes, `E:\Garmin\Apps\LOGS\MGUDASH.TXT` (il tourne, la tête est perdue).

**Sortie 1 (08:31:26 → 08:45:24) — le pont tient 13 min 58 s sans une seule fermeture.**
790 points enregistrés par l'epix, `record.power` présent 552 fois, `record.cadence` 579 fois
(jusqu'à 111 rpm), et **`ebike_battery_level` + `ebike_travel_range` dans les points** : le canal
LEV est bien consommé par la montre. Journal : 4751 trames émises sur 825 s = **5,75/s**, soit le
débit des notifications RX1 ; `f=0`, jamais `CLOSED BY STACK`.

**Sortie 2 (10:28:25 → 10:40:52) — la coupure vient du vélo, pas de la radio.**

| heure | ce que l'epix a écrit | vitesse GPS de l'Edge |
|---|---|---|
| 10:36:20 | power 7 W, cadence 87 | 25,8 km/h |
| 10:36:25‑30 | **power 0, cadence 0** (des *zéros*, pas des champs absents) | 25‑26 km/h |
| dès 10:36:35 | power et cadence **absents** des 194 points suivants (303 s) | roule encore à 24 km/h, s'arrête à 10:37:06 |

Le compteur du journal dit 2878 trames sur 747 s (3,85/s de moyenne) alors qu'au débit de la sortie 1
il en faudrait ~4300 : **il manque ~1400 trames, c'est‑à‑dire les ~250 dernières secondes**. Le flux
BLE du FD6D s'est tari vers 10:36 et n'a jamais repris. Côté radio, tout est resté `OPEN`, `f=0` : la
pile n'a rien fermé, elle n'avait plus rien à émettre.

**La session « `n=3` \| `ANT LEV WAIT` » est la signature du pompage.** Sans trame BLE entrante, le
pont n'émet que sa salve de démarrage (3 trames) et **le canal LEV n'est jamais demandé** — il est
créé dans `onBleFrame`. Un récepteur en recherche a besoin des pages 0x50/0x51 en continu : c'est ce
que l'utilisateur a vu (« capteurs introuvables tant que l'Edge ne redémarre pas ») — redémarrer
re‑tire la salve, et l'epix l'a vue à cet instant.

**Échelle de la puissance — preuve négative, ne pas reprendre cette piste.** L'encodage est fidèle
1:1 sur matériel réel : le banc (v0.0.14) émettait une rampe 120→240 W / 60→100 rpm, le `.FIT` de
l'epix porte 140→236 W, régression **+3,95 W/s** contre +4,00 W/s émis, max 236 W identique
(`ebike-sandbox/t1-bikepower/README.md` §v0.0.14). Table 8‑1 de `bicycle-power-5.1.txt:1260` :
octets 6‑7 = puissance instantanée en 1 W, et `AntPages.bpPowerPage` est conforme, testée octet par
octet. Un facteur ~10 observé à l'œil entre l'écran de l'Edge et celui de l'epix ne peut donc pas
être une échelle dans le pont. Ce qui reste à départager **par la valeur émise journalisée** : soit
les deux écrans ne montrent pas la même grandeur (`powerW3s` moyenne 3 s vs `motorPowerW`, vu 10‑470 W
dans `docs/PROTOCOL.md`), soit le FD6D sous‑déclare son `TreadlePower` — les 7‑22 W à 76‑88 rpm
(couple 0,8‑2,8 N·m) ne suffisent pas à tenir 26 km/h (~170 W nécessaires), alors que la trame
témoin `docs/PROTOCOL.md:122` disait 120 W à 23,1 km/h.

**`.FIT` de l'Edge : pas de `record.power` ni `record.cadence`** (cols absentes sur les deux sorties)
— rappel de la limite : une app de champ de données latérale n'enregistre pas ses champs developer
tant qu'elle n'est pas publiée.

**Outils ajoutés au banc** (`t1-bikepower/tools/`), sans dépendance, réutilisables tels quels :

```sh
python3 tools/fitgap.py <a.fit> <b.fit>            # intervalles avec/sans données capteur, trous, distribution
python3 tools/fitrow.py <a.fit> 09:35:50 09:37:20 5  # point par point, « valeur 0 » vs « champ absent »
```

La seconde distinction est la clé de lecture : une valeur 0 veut dire que la source a dit 0, un champ
absent signifie que le récepteur n'avait plus de page. C'est ce qui a permis de dater la coupure au
flux BLE plutôt qu'à la radio.

### Sortie 3 (13:38:43 → 13:51:08) avec la monture instrumentée 0.1.1 — la question d'échelle est close

Journal complet retrouvé (`MGUDASH.BAK` + `MGUDASH.TXT`), `.FIT` copiés : `25215135653` = epix,
`25215441582` = Edge. Le premier démarrage est resté coincé trois minutes et plus (pitfall 28,
`rx1=0 age=2147483647` malgré `BLE UP`) ; après redémarrage de l'Edge, sortie normale.

**Les correctifs du plan tiennent sur le terrain.** Le pompage : `sent=` continue de monter à travers
chaque arrêt (2 623 → 2 785 avec `age=1220`) — « les pauses n'ont pas interrompu la transmission »,
confirmé par l'utilisateur et par le compteur. La reprise après extinction du vélo : le journal porte
`BLE DOWN`/`BLE UP`, puis la chaîne `ANT BP TRY → OPEN (a=1)` — le pont a rouvert seul un canal que
la pile avait fermé, sans trame BLE pour le pousser. L'affichage périmé : pendant le démarrage bloqué,
`w=- cad=- mot=-` à l'antenne et « En attente… » à l'écran, exactement le comportement voulu.

**Identité prouvée, encore.** `device_info` de l'epix : type ANT 11 et type 20 `serial_number=253`,
`product=21553`, `software_version=0.1` — c'est le pont, et pas le LEV natif du vélo (aucun autre
capteur `antplus` dans le fichier). Cadence fidèle : `session.max_cadence=102` = le `HB cad=102` de
t=105 ; `ebike_battery_level` et `ebike_travel_range` dans les records = nos pages LEV consommées.

**Le facteur ~10 n'est pas dans le pont : c'est la réception.** Points à l'appui, tous mesurés sur
`25215135653_ACTIVITY.fit` :

- `fitgap` : l'epix alterne segments avec et sans données capteur pendant TOUTE la sortie — trous de
  23, 67, 70, 46 s — alors que le journal donne `open=2` et `sent=` croissant en continu. Quand le
  lien est perdu, les champs `power`/`cadence` sont **absents** ou à 0/0 (décay de la montre), pas
  faux.
- Quand elle reçoit, la montre enregistre la puissance **filtrée/atténuée** : `HB w=50…80` (à
  cadence 58‑78) → `power` 2…22 ; `HB w=180` (t=588) → `power` 52…55, qui est le `session.max_power`
  de toute la sortie. Le rapport varie (0,13 à 0,35) : une erreur d'échelle serait constante, un taux
  de trames reçues varie — c'est le second cas.
- L'`accumulated_power` du record est calculé par la montre (2 378 → 2 635 J sur 6 s), pas notre
  cumul : la montre reconstruit sa propre intégrale à partir de ce qu'elle reçoit effectivement.
- Les lignes `EVT` des deux canaux portent un périphérique étranger : événement RF code 3
  (`01 03 00 00 90 51 18 02`, n° 0x02185190) et des pages LEV `0x4e` que nous n'émettons jamais.
  Le moyeu Bosch du vélo discute sur le même RF 57 que nos deux maîtres : la teneur de cette
  contention dans les trous de réception n'est **pas mesurée**, c'est la première piste de la
  prochaine campagne (avec la position montre/Edge).

Ce que la monture instrumentée a coûté : `EVT mid=…` inonde le budget du journal (5 Ko tournent en
~100 lignes) — au retrait de l'instrumentation, garder `BLE UP/DOWN` et `HB`, supprimer `EVT` ou le
limiter aux codes non vus. Le prochain banc qui compte est celui de la **réception** : compter les
trames réellement arrivées à la montre, pas les trames posées sur l'antenne.

### Campagne de réception du 2026-11-27 (phases A et C, monture 0.1.2 instrumentée)

Protocole tel que conçu (`ant-reception-design.md`) : **A** montre à ~30 cm de l'afficheur du vélo,
**C** montre au poignet, même build, mêmes canaux, `LEV_DISABLED=false`. Lancement montre + vélo à 2 s
près. Journal : `ebike-sandbox/t1-bikepower/logs/v0.1.2-camp-AC-MGUDASH.{TXT,BAK}` ; quatre `.FIT`
dont deux de l'epix (`25216231013` = A, 184 s ; `25216262072` = C, 127 s). **Coût payé** : le journal
a tourné en cours de route, le milieu (t≈104→380) est perdu — il faut le copier *pendant* chaque phase.

**Ce que la campagne ferme.**

- **A et C sont radio-identiques.** Mêmes compteurs, mêmes taux à 30 cm et au poignet : la distance
  ne change rien. La lecture « la puissance arrive atténuée parce que le signal est faible » est morte.
- **La montre nous voit, en ANT+ direct.** `device_info` de l'epix : type 11 `serial_number=252` et
  type 20 `serial_number=253`, `product=21553`, `fw=0.1`, source `antplus`, dans A **et** C ; et
  `ebike_battery_level`/`ebike_travel_range` dans ses records. « Le pont n'est jamais reçu » est exclu.
  (Note d'outillage : la montre ne remplit pas `ant_device_number` pour ces entrées, c'est
  `serial_number` qui porte notre id — `fitdevs.py` corrigé en conséquence.)
- **Les deux `.FIT` `product=3011` sont le FD6D**, pas un Edge : aucun `device_info` ANT dans ces
  fichiers. Seul l'epix (`product=4314`) a vu notre pont.
- **Le côté BLE se porte bien** : `age=` reste à quelques centaines de ms, `rx1=` suit le vélo.
- **`ack=0` partout, sur les deux canaux, sur toute la campagne.** L'événement RF `01 01` n'est
  jamais arrivé : sur un canal maître en émission simple (le type que le profil impose), il n'y a pas
  d'accusé de réception. `ack` n'est donc **pas** un signal utilisable ici — il ne faut plus
  l'interpréter comme « nos trames ne partent pas ».

**Ce que la campagne mesure, et qui explique la puissance.** Sur les deux canaux et sur toute la
durée : `rd ≈ n` et `rf ≈ n`, au débit de la période (4,05 trames/s — `8182`/`8192` ticks). Autrement
dit : **pour chaque page que nous posons sur l'antenne, une page d'un autre émetteur arrive sur le
même canal**. C'est la contention annoncée à la sortie 3 (le moyeu Bosch parle avec nos deux numéros
d'appareil) qui devient mesurée, et elle est à 100 % : le canal est occupé autant par nous que par
lui. À deux maîtres sur le même (device number, device type), l'ANT partage le temps : chacun perd
ses trames contre celles de l'autre, et le récepteur décode ce qui passe — ce qui rend exactement le
croisement observé, cadence fidèle (même grandeur des deux côtés) et puissance enregistrée
0‑28 W pour 40‑190 W émis, rapport qui varie (0,13 à 0,35 à la sortie 3, 0 à 0,88 ici).

**Ce qui reste à lire avant de trancher** (l'instrumentation est construite, pas encore montée) :
l'histogramme `c=` des huit codes d'événement RF — dire lequel de ces codes fait `rf` (attendu : 3,
« broadcast data ») — et `p=`, les huit octets réellement remis à la pile, pour fermer la question de
l'encodage. Ligne `HB` mesurée **130 octets sans page, 152 avec** (`HBLEN`/`HBLENPAGE` affichés par
les tests) : 5 ko tiennent ~33 lignes, soit ~5,5 min.

**La table de décision, telle qu'elle était convenue, est périmée sur un point** : elle opposait
« pression RF » et « codage ». Les mesures écartent la première et ne montrent pas le second. La
question est devenue : *nos numéros d'appareil 252/253 sont-ils ceux du moyeu ?* Le test qui tranche
coûte deux constantes et deux minutes — voir §12.

## 12. Phase D proposée : des numéros d'appareil qui ne sont pas ceux du vélo

Le profil Bicycle Power est explicite (spéc 5.1, § Device Number) : « *This is a two-byte field that
allows for a unique identification of a given bike power sensor. It is imperative that the
implementation allow for a unique device ID* ». Nous utilisons 252 (BP) et 253 (LEV) : ce sont les
numéros par défaut, et le moyeu les a pris aussi — preuve dans nos propres journaux, l'événement RF
code 3 porte l'identifiant étendu `0x02185190` d'un tiers émetteur, et les messages `4e`/`41`/`51`
(Extended ID) circulent sur nos canaux. Le FD6D n'est pas ce tiers : son serial (`.FIT`, `product=3011`)
est `3341517819`.

**Ce qui a été changé pour le test** (monté sur l'appareil, voir ci-dessous) : `NUMBER_BP`/`NUMBER_LEV`
(`source/AntPages.mc`) valent maintenant **4660/4661** — deux nombres libres, avec la mesure dans le
commentaire de la constante et les tests d'identité qui refusent les numéros par défaut du profil
(`profileIdentityTest` refuse 252/253, `productPageSerialTest` épingle l'octet de poids faible : deux
numéros voisins ne se distinguent que là). Décision **D6 révisée** : les anciens numéros étaient
justifiés par « deux appareils distincts », la mesure y ajoute « distincts aussi du réseau du vélo ».
Build `edgeexplore` monté : `E:\Garmin\Apps\MGUDASH.PRG`, md5 `92628CC3F3EE3B7886AB71B8222CA207`,
journal vidé. Deux minutes au poignet suffisent — A et C ont été radio-identiques.

**Sur la montre, avant de rouler** : les capteurs 252/253 sont connus de l'epix et ne correspondront
plus à rien. Les supprimer de la liste des capteurs (Réglages → Capteurs & accessoires) et laisser la
recherche automatique appairer les nouveaux (type 11 n° 4660, type 20 n° 4661) ; sinon « Ajouter un
capteur ». Noter l'heure de début de la phase au minuteur, et **copier le journal pendant la phase**
(5 ko = ~5,5 min de ligne `HB`).

**Ce que chaque résultat signifierait** :

| ce que le journal montrerait | ce que ce serait | ce qu'on ferait |
|---|---|---|
| `rd=0`, `rf≈0` sur les deux canaux, et la montre qui enregistre nos `w=` (40‑190 W) | la cause était le partage des numéros 252/253 avec le moyeu | garder des numéros uniques (les dériver d'un identifiant stable de l'appareil), et la question de la puissance est close |
| `rd=0`, `rf≈0`, mais la puissance enregistrée reste basse | le canular est réglé, la puissance est ailleurs — `p=` dira si l'octet est à nous | lire `p=` octet par octet contre la table 8‑1 ; puis la montre (appairage, type de capteur) |
| `rd` encore ≈ `n` avec les nouveaux numéros | ce n'est pas un tiers émetteur : c'est notre propre émission qui nous revient | arrêter la piste « contention » ; chercher du côté de la pile radio de la montre |

Effet de bord à prévenir chez l'utilisateur : changer les numéros **casse l'appairage** en place sur
l'epix (les capteurs 252/253 déjà connus). Il faudra re-appairer, et le dire dans la notice si le
changement est gardé.

**Corrigé par la mesure du même jour (§13)** : le paragraphes ci-dessus appelait « preuve » l'événement
RF code 3 portant l'identifiant étendu `0x02185190` et les messages `4e`/`41`/`51` sur nos canaux. Ce
n'en est pas une : avec des numéros uniques, ces compteurs suivent nos propres émissions à 1:1. Le
tableau des trois issues ci-dessus garde sa valeur (c'est le troisième cas qui s'est produit), mais
l'hypothèse « un tiers émetteur occupe nos canaux » est **morte**, et `rd`/`rf` ne sont plus à lire.

## 13. Phase D mesurée (17:10:34, 91 s au poignet) : la puissance arrive, atténuée

L'utilisateur a re-appairé l'epix (type 11 n° 4660, type 20 n° 4661) et roulé deux minutes. Journal
copié en cours de phase : `ebike-sandbox/t1-bikepower/logs/v0.1.2-phaseD-MGUDASH.TXT` (4 896 B, 28
lignes `HB`, un redémarrage de la ligne de données) ; `.FIT` de la montre `25216906881_ACTIVITY.fit`
et celui de l'Edge `2026-11-27-17-10-34-edge.fit`.

**1. Le troisième cas du tableau est celui mesuré.** `bp n=458` pour `rd=466` et `lv n=413` pour
`rd=421` : une page « reçue » par page émise, à 4,05 trames/s, sur les deux canaux, avec nos numéros
propres. Et `c=0,0,0,rf,0,0,0,0` : un seul code d'événement RF, jamais le 7 (canal fermé). Avec des
numéros uniques, le seul maître du canal est nous — donc ces compteurs sont la **recopie par la pile de
nos propres émissions** (la pile rend `RESPONSE_CODE_RX_ON`, demandé à l'ouverture du canal). Ils ne
disent plus rien de la réception : **arrêter de lire `rd` et `rf`**, ils sont saturés par construction.
C'est cohérent avec A/C : les trois phases étaient radio-identiques parce qu'elles mesuraient la même
chose, notre propre trafic.

**2. La montre ne voit que nous.** `fitdevs.py` sur le `.FIT` de l'epix : `type=11(BicyclePower)
id=4660 product=21553` et `type=20(LEV) id=4661 product=21553`, `source=1` (canal assigné). Aucun autre
émetteur de puissance dans la session. Le nombre d'appareil n'est pour rien dans la puissance.

**3. La réception est pleine, la cadence est juste, les watts sont atténués.** `fitgap.py` : 71 s
continues de données capteur, aucun trou. La cale est prise sur la cadence, et elle est exacte (±1
tr/min) :

| heure montre | ce que nos octets portaient (`p=`) | ce que la montre a enregistré |
|---|---|---|
| 16:10:40 | cad 0, 0 W | cad 0, 0 W |
| 16:10:50 | cad 79, **40 W** | cad 79, **16 W** |
| 16:11:00 | cad 85, **60 W** | cad 84, **19 W** |
| 16:11:10 | cad 77, **80 W** | cad 77, **18 W** |

`hbvsfit.py` sur la fenêtre : cadence rapport médian **1,04** (corr 0,995), puissance rapport médian
**0,24** (0,13 à 0,60), corr 0,86 ; la montre est à 13 W médiane / 50 W de crête là où la page va de
0 à 190 W. Les octets sont conformes à la table 8‑1, vérifiés octet par octet : page 0x10, compteur
d'événements qui avance bien au rythme de la radio (≈4/s, masqué 0x7F), `0xFF` au calibrage, cadence
à l'octet 3, cumul u16 petit boutien aux octets 4‑5, puissance instantanée aux 6‑7. Le compteur
cumulé, lui, est ignoré par le récepteur (déjà su, §4). **— Cette lecture de la cadence est annulée
par §14** : la montre tenait la cadence du vélo par son propre lien ANT, la ressemblance ne prouvait
pas que nos trames étaient lues.

**4. Ce qui est fermé, définitivement.** Encodage de la page (au-dessus) ; pression RF et distance
(A/C/D radio-identiques) ; partage des numéros avec le vélo (D) ; canal et profil de la montre (la
cadence passe par le même canal, à 1,04) ; trous de réception (`fitgap`, 71 s pleines) ; un facteur
d'échelle fixe (le rapport bouge, 0,13 à 0,60).

**5. La question qui reste, et ses deux seuls candidats.** Soit nos pages portent beaucoup de zéros et
la montre les moyenne (le `gate` rend `null` → 0 W quand la trame BLE a plus de `STALE_MS`, et le
profil n'a pas de marqueur invalide pour la puissance : c'est un choix assumé, `bpPowerPageInvalidTest`) ;
soit la montre ne garde qu'une fraction de nos pages et remplit le reste à zéro — ce que ferait attendre
un rapport voisin de 1/4, la fraction que la montre laisserait passer sur une émission à 4,05/s. Le
rapport 0,24 est exactement cette valeur, et c'est la raison pour laquelle la phase précédente ne peut
pas trancher : nos watts varient et tombent à 0 en même temps.

### Ce qui a été ajouté pour répondre (monté, md5 `4144EB4B21D6B4B121F65DDF6CBF9126`)

- **`W=` par fenêtre, sur le canal BP seulement** (`AntChannel.rememberPage`/`watts*`/
  `resetWattsStats`) : somme, crête, nombre de pages à 0 W et nombre de pages 0x10 réellement posées,
  sur les 10 s qui viennent de s'écouler — la même fenêtre que les 10 points du `.FIT`. Un échantillon
  à 10 s ne répond pas à « la montre enregistre-t-elle la moyenne que l'antenne porte » ; une moyenne
  par intervalle, si. Le battement remet la fenêtre à zéro après lecture ; les compteurs radio restent
  absolus. `hbparse.py` a une colonne « antenne: moyenne crête zéros nfr ». Ligne mesurée par les
  tests : `HBLEN 140` sans page, `HBLENPAGE 166` avec (5 ko ≈ 30 lignes ≈ 5 min).
- **`$.TEST_WATTS` (banc, phase E)** : un wattage fixe posé sur la page 0x10 à la place de ce que dit
  le vélo (`AntBridge.benchWatts`, `TEST_WATTS = 100` dans la monture, `-1` = éteint). Le 0 est une
  constante qui compte ; seul `-1` éteint. Le cumul en joules s'intègre sur la valeur posée, la page
  reste cohérente d'elle-même.

### Phase E — la même page, avec une valeur que nous connaissons

Rien de neuf à faire sur la montre (l'appairage 4660/4661 est en place) : monter, rouler deux minutes
au poignet, noter l'heure, **copier le journal pendant la phase**. La page portée sera 100 W à chaque
trame, quel que soit le vélo ; l'edge affichera de son côté les watts réels du vélo — c'est voulu, la
seule grandeur qui compte est le nombre sur la montre.

| ce que la montre afficherait/enregistrerait | ce que ce serait | ce qu'on ferait |
|---|---|---|
| ~100 W | le radio et la montre savent lire notre page ; l'atténuation vient de **nos** zéros | regarder `W=` (fraction de pages à 0 W) et le `gate` : rendre l'absence invalide plutôt que 0 W, ou tenir la dernière valeur |
| ~25 W (≈100/4) | la montre ne garde qu'une fraction de nos trames et remplit le reste à zéro | allonger `PERIOD_BP` (1 Hz) à volume de données égal : si le rapport monte vers 1, c'est le devoir de cycle d'émission, et le produit doit émettre moins, pas plus vite |
| 0 W, ou rien | la page n'est pas lue du tout pour la puissance (contredit la corr 0,86, mais le test est là) | chercher du côté de la pile radio de la montre : pages communes manquantes (0x06 Identifiant de canal de diffusion), type de capteur |

Budget mesuré de cette monture : enduro **35 937 octets** pour 32 768 (les compteurs `W=` et le banc
coûtent 636 octets). Le commit de dépouillement doit donc rendre **3 169 octets**, et remettre
`TEST_WATTS = -1` et `HB_MS` à sa valeur de produit.

## 14. Phase E mesurée (18:04:53, 80 s) : nos watts ne sont pas dans l'enregistrement

Monture md5 `4144EB4B21D6B4B121F65DDF6CBF9126` (`TEST_WATTS = 100`), appairage 4660/4661 en place.
Journal `v0.1.2-phaseE-MGUDASH.TXT` (17 lignes `HB`, un redémarrage), `.FIT` de l'epix
`25217430753_ACTIVITY.fit`, `.FIT` de l'Edge `25217514753_ACTIVITY.fit` (le fichier de l'Edge ne
contient aucun `device_info` de notre pont : l'Edge enregistre l'activité, pas ce qu'il émet).

**1. Ce que l'antenne a réellement porté — les compteurs ne laissent aucune place au doute.**
`W=5100,100,0/51`, `W=2300,100,0/23`, `W=1400,100,0/14`, `W=2400,100,0/24` : 100 W sur **chaque**
page 0x10, jamais un zéro, crête 100. Les octets le confirment, `p=10.51.ff.00.e1.2a.64.00` :
octets 6-7 = `0x0064` = 100 W, octets 4-5 = le cumul qui avance de 94 J/s (100 W intégrés, cohérent).
Et **l'octet 3, la cadence, vaut `0x00`** sur toute la phase : le modèle de l'Edge disait
`w=0 cad=0` avec `age=2-5 ms` (les trames BLE arrivaient, et disaient zéro).

**2. Ce que la montre a enregistré — aucune trace de 100.** 80 points à 1 Hz : `power` minimum 8,
médiane 19, moyenne 23, maximum 84 ; `cadence` de 0 à 91 tr/min. Deux mesures croisées, par
`tools/powerwho.py` : le champ `accumulated_power` du `.FIT` avance de **exactement la valeur du champ
`power` de ce point** (48 → 96 → 147 → 200, soit +48, +51, +53, +53 J) — c'est l'intégrale que la
montre fait d'elle-même, pas notre cumul, qui avançait à 94 J/s. Et la cadence enregistrée est
non nulle alors que notre page portait 0.

**3. Attribution — c'est le point qui manquait.** Les enregistrements 1 Hz ne portent **aucun** index
de capteur (0 sur 80 vérifié), donc « qui a fourni ce champ » ne se lit pas dans le fichier :
l'attribution se fait par la structure des valeurs, et elle est nette. Le `.FIT` déclare un second
capteur, `type=10(RearDrive)` (`source=5`, déjà appairé à la montre) : c'est le système eBike du vélo
lui-même, qui diffuse sa propre cadence et sa propre puissance. Nos `device_info` sont bien là
(`product=21553`, `id=4660` et `4661`, dont un `type=11` sans numéro d'appareil renseigné) — **le pont
est vu, ses valeurs ne sont pas utilisées**.

**4. Ce que j'avais affirmé à tort, et qui est annulé.** « La cadence passe fidèlement, rapport 1,04 »
ne prouvait rien : en phase D la cadence de notre modèle venait du vélo, et la montre lisait la
cadence du même vélo par son propre lien ANT. Les deux correspondre était attendu. Le « rapport 0,24
sur la puissance » comparait donc **deux grandeurs différentes du même vélo** (ce que le FD6D nous dit
par BLE, affiché sur l'Edge, contre ce que le système eBike diffuse lui-même, enregistré par la
montre) — pas notre émission. La phase A à C, la phase D et la phase E convergent : l'émission est
juste, conforme à la table 8-1, sans trou ; c'est l'usage que la montre en fait qui est en cause.

**5. Les deux tests qui restent, dans l'ordre de coût.** (a) sans toucher au code : sur l'epix,
supprimer/désassigner le capteur du vélo (`type=10`, « Rear Drive »/système eBike) en gardant le nôtre,
2 min avec `TEST_WATTS = 100` — si l'enregistrement devient plat à 100 W, la chaîne est prouvée de
bout en bout et l'écart edge/montre est un conflit de sources, pas une perte radio. (b) si (a) n'est
pas faisable, la suggestion de l'utilisateur : mode démo, vélo hors tension (plus de BLE et plus de
diffusion eBike, un seul émetteur). Ce (b) demande deux changements de code : le pont est
**exclu** en mode démo par conception (`EbikeField._ensureMode`, « le démo pose lastUpdate à chaque
tick, donc un pont laissé vivant rediffuserait à l'antenne des valeurs fabriquées comme si c'étaient
celles du vélo »), et `isFresh()` exige `_model.connected`, faux en démo — donc les pages de démo
partiraient à 0 W. À traiter comme banc, avec tests.

**6. Ce que la phase E ouvre pour le produit** (à mesurer après, pas avant) : la valeur que nous
affichons et diffusons (`Sigma.parseDrive`, octets 6-7 de RX1) n'est pas la même grandeur que celle
que le système eBike enregistre comme puissance. Phase D, à instants appariés : nous 40-80 W, la
montre 16-19 W. Quand la chaîne sera retenue par la montre, il faudra décider laquelle des deux le
champ `power` de notre page doit porter.

## 15. Attribution : le .FIT ne contient aucun capteur du vélo, et un paramètre jamais varié

Reprise après coup d'ordre, parce que j'ai attribué à tort. `fitdevs.py` affichait
`type=10(RearDrive)` pour une entrée de `device_info` dont le `source_type` vaut **5**, que le profil
21.171 nomme **`local`** : c'est un capteur **interne à la montre**, et sur une telle entrée
`device_type` n'est pas un type ANT+. L'étiquette « capteur du vélo » venait de là. L'outil est corrigé
(énumérations `source_type`/`ant_network`/`sport`/`sub_sport` résolues depuis le profil, entrées
`local` comptées et non détaillées) : l'erreur est payée, la règle est dans l'outil.

**1. Les seules sources radio de ce `.FIT` sont les nôtres.** `type=11(BicyclePower) id=4660` et
`type=20(LEV) id=4661`, `product=21553`, `source=antplus`, `réseau=antplus` ; et 12 entrées `local`
(internes : GPS 3865, cardio 4314, etc.). Aucun émetteur du vélo dans le fichier. L'utilisateur
confirme depuis la montre : aucun capteur « Rear Drive »/système eBike appairé, seulement notre capteur
de puissance et notre capteur LEV (nommé « Vélo élec »).

**2. Notre canal LEV est bien enregistré — c'est la première chaîne complète que nous prouvons.** Sur
les 80 points : `ebike_battery_level = 88` (constant, valeur réelle du vélo) et
`ebike_travel_range = 4095` = `0xFFF`, le marqueur invalide que nos pages posent quand `rangeKm` est
absent. Donc appairage, clé de réseau, pages et décodage côté montre fonctionnent — pour le profil que
l'activité consomme.

**3. Notre canal Bicycle Power n'est jamais utilisé.** `0` point sur 80 à ±2 W des 100 W posés
(`tools/powerwho.py`) ; la cadence de nos pages valait 0 et celle du fichier va de 0 à 91 ;
`accumulated_power` avance de exactement la valeur du champ `power` de ce point (l'intégrale que la
montre fait d'elle-même).

**4. Le paramètre que nous n'avons jamais fait varier : le type d'activité.** Toutes les sorties du
2026-11-27 (A, C, D, E) sont `sport = cycling`, `sub_sport = e_bike_mountain` (47). Or le profil
eBike System (LEV) ne contient **ni puissance ni cadence numériques** — seulement « *% Assist = Motor
power / (Motor Power + User Power)* » (`docs/ant/lev.txt`, lignes 1126-1130). Si une activité e-bike
l'activité e-bike ne lit pas le capteur de puissance, il n'y a aucun chemin ANT+ pour nos watts dans cette activité.

**5. Ce que ces watts enregistrés ne sont pas.** `tools/powersource.py` : corrélation de `power` avec
la vitesse 0,05, avec v² 0,06, avec v³ 0,05 — la montre ne déduit pas ça de sa propre vitesse ; et ce
n'est pas notre 100 W constant. **Origine non identifiée, et je ne l'invente pas.**

### Test suivant : le type d'activité, sans toucher au code

Même sortie, deux activités de 2 min sur l'epix avec la monture actuelle (`TEST_WATTS = 100`) : une en
**VTT/cyclisme** (pas e-bike), une en **e-bike**. Noter les deux heures de début, copier le journal
pendant la phase.

| ce que les deux `.FIT` montreraient | ce que ce serait | ce qu'on ferait |
|---|---|---|
| l'activité cyclisme enregistre 100 W, l'e-bike non | le type d'activité est la cause : une activité e-bike ne lit pas le capteur de puissance | c'est un choix produit : dire sur quelle activité le pont sert, et porter dans le canal LEV ce que l'activité e-bike consomme (assist %, batterie, autonomie) |
| ni l'un ni l'autre à 100 W | le capteur de puissance est refusé quelle que soit l'activité | le mode démo vélo hors tension (un seul émetteur) avec les deux changements de code de §14 point 5 |
| les deux à 100 W | la chaîne marche ; les lectures A/D étaient faussées par l'attribution | la différence edge/montre vient de la grandeur affichée (ce que dit RX1), pas du radio — et c'est §14 point 6 qui devient la question |

## 16. Comparaison avec un e-bike natif : le type d'activité n'est pas la cause (§15 annulé)

`logs/19169341580_ACTIVITY.fit` (fichier de référence fourni par l'utilisateur, hors campagne) : une
sortie de 7 756 points sur le **même** type d'activité, `sport=cycling`, `sub_sport=e_bike_mountain`,
avec un système e-bike natif. `tools/fitfields.py` (outil ajouté pour cette comparaison) le déclare :

```
device_type=11 (Bicycle Power) et device_type=20 (LEV), tous deux source_type=1 (antplus),
ant_network=1 (antplus), manufacturer=63 (specialized), product=2, hardware_version=1,
software_version=240, serial_number=19847 sur les DEUX canaux.
session : avg_power=60 max_power=483 avg_cadence=61 max_cadence=142
```

**1. Réponse à « ANT+ ou BLE ? » — le `.FIT` le dit, champ par champ.** `device_info.source_type` est
nommé par le profil : 0 ant, 1 **antplus**, 2 bluetooth, 3 **ble**, 4 wifi, 5 local ; `ant_network` :
0 public, 1 antplus, 2 antfs, 3 private. Ce fichier : `source_type=1`, `ant_network=1` sur les deux
canaux — **ANT+**, pas BLE. Un capteur BLE serait apparu en `source_type=3`.

**2. Mon hypothèse §15 est fausse, l'utilisateur avait raison.** Une activité e-bike enregistre bien
la puissance et la cadence d'un capteur de puissance ANT+ : 7 715 points avec `power`, 7 710 avec
`cadence`, dans `e_bike_mountain`. Le type d'activité n'est pas un filtre. §15 reste comme méthode
(mesurer avant d'affirmer), sa conclusion est annulée.

**3. Les deux `.FIT` ont la même forme d'enregistrement.** Champ par champ (§16.3 de `fitfields.py`),
la seule différence est : `ebike_assist_mode` présent chez eux, `ebike_travel_range` présent chez nous —
deux champs du profil LEV. Partout ailleurs, même inventaire : `power`, `cadence`,
`fractional_cadence`, `cycle_length16`, `accumulated_power`, `ebike_battery_level`. Donc la montre sait
écrire ces champs dans cette activité : ce n'est pas un manque de place dans le format.

**4. Les différences qui subsistent sont toutes du côté de l'émetteur.**
- **Une seule identité pour les deux profils chez eux** : même `serial_number`/numéro 19847, même
  `product`, sur les canaux type 11 et type 20. Nous : deux identités (4660 pour la puissance, 4661
  pour le LEV) — et nous n'avons **jamais** fait varier ce paramètre (252/253 en A–C, 4660/4661 en D–E).
- **Nos pages de puissance déclarent bien la marque, et la montre le reçoit.** Les entrées
  `device_info` *suivantes* de notre canal type 11 portent `manufacturer=1 (garmin)`,
  `hardware_version=1`, `serial_number=4660`, `product=21553` : nos pages 0x50 (fabricant, modèle
  0x5431) et 0x51 (n° de série = numéro de canal) passent. Le premier `device_info` de chaque type est
  lacunaire **dans les deux fichiers** (chez eux aussi), ce n'est pas un écart.
- Ils diffusent le mode d'assistance (`ebike_assist_mode`, 7 697 points), nous ne l'avons jamais émis :
  un manque côté LEV, à traiter pour le produit, sans rapport avec la puissance.
- Les entrées `source_type=local` (`device_type` 4, 8, 10) apparaissent dans **les deux** fichiers : ce
  sont des périphériques internes à la montre, pas ce qui nous distingue. L'origine des 8-84 W de notre
  phase E reste **non identifiée**.

### Phase F : une seule identité, sans autre changement

`$.NUMBER_BP = $.NUMBER_LEV` (4661), tout le reste de la monture de la phase E conservé
(`TEST_WATTS = 100`), 2 min au poignet, toujours en e-bike. Aucun réappairage attendu : notre propre
campagne est passée de 252/253 à 4660/4661 sans toucher à la montre, et elle a continué d'enregistrer.

**Le journal de cette phase répond aussi à une question que ce changement pose** : deux canaux
émetteurs avec le même numéro et des types d'appareil différents sont-ils acceptés par la pile ? Le
pont trace chaque ouverture (`ANT BP TRY dn=… dt=11` puis `ANT LEV TRY dn=… dt=20`) et chaque ligne
`HB` porte les compteurs `bp n` / `lv n`. Les deux canaux ouverts et les deux compteurs qui avancent
⇒ accepté (c'est ce que fait le système de référence). Un `UnableToAcquireChannel` sur le second, ou
un compteur figé ⇒ le runtime refuse deux maîtres au même numéro : c'est un **résultat**, pas un bug à
poursuivre, et il vaudrait mieux revenir à deux identités et chercher ailleurs.

### Déjà répondu sur le banc simulateur (20:2x, monture 4661/4661)

L'utilisateur a lancé l'activité dans le simulateur et le champ a démarré, avec la monture courante —
c'est donc le code courant qui tourne (`dn=4661` n'existe que dans celui-là), et la première question
ci-dessus est réglée :

```
ANT BP TRY dn=4661 dt=11 per=8182 tt=5 rf=57   → ANT BP OPEN n=0 f=0 a=1
ANT LEV TRY dn=4661 dt=20 per=8192 tt=5 rf=57  → ANT LEV OPEN n=0 f=0 a=1
HB t=20 … sent=17 open=2 bp n=8  p=10.16.ff.ff.89.07.64.00 W=800,100,0/8  lv n=9
HB t=30 … sent=37 open=2 bp n=18 p=10.20.ff.ff.71.0b.64.00 W=1000,100,0/10 lv n=19
```

- **Deux maîtres au même numéro sont acceptés** dès que le type d'appareil diffère : `open=2`, et les
  deux compteurs avancent (`bp n` 8 → 18, `lv n` 9 → 19). Le risque introduit par la phase F tombe.
- Les octets sont exactement la table 8-1 : `10` = page 0x10, `16`/`20` = compteur d'événements,
  `ff` = calibrage inconnu, `ff` = **cadence invalide** (`rx1=0`, `age=2147483647` : aucun lien BLE,
  la bicyclette est hors tension), `89.07` = cumul 1929, puis `71.0b` = 2929 — soit **+1000 J pour
  10 trames**, exactement 100 J par trame — et `64.00` = 100 W. Les compteurs `W=` le confirment
  (`W=1000,100,0/10` : somme 1000, crête 100, aucun zéro, 10 trames).
- Ce que le simulateur ne peut pas dire : `ack=0 rf=0 rd=0` sur toutes les lignes. Sa couche ANT ne
  confirme aucune émission et ne rapporte aucun événement de réception ; **rien ici ne parle de ce
  qu'un récepteur entend**. Le banc valide la fabrique des trames, pas la radio.
- Effet de bord utile, à garder en tête pour la phase F sur l'appareil : avec `TEST_WATTS = 100`, le
  banc écrase la fraîcheur du modèle — le pont diffuse 100 W même avec `rx1=0` et un âge maximum. C'est
  voulu pour la mesure, et c'est pour cela que la cadence part en `0xFF` (invalide) plutôt qu'en zéro.

### Une monture pour le mauvais appareil (ce qui a fait « le DF ne démarre pas » sur l'Edge)

La première monture de la phase F avait été construite avec `-d epix2pro51mm` : un `.prg` ne démarre
que sur l'appareil pour lequel il est bâti, et c'est l'**Edge** qui porte le champ (l'epix ne fait que
recevoir et enregistrer). Rien d'anormal n'apparaissait, le journal affiché était celui de la phase E.
Règle écrite dans `docs/BUILD.md`. La monture courante est `-d edgeexplore`, 166 076 octets, md5
`19690928FE02FAF626CCCC3709EC2F66`, journal vidé sur l'appareil.

| ce que le `.FIT` montrerait | ce que ce serait | ce qu'on ferait |
|---|---|---|
| `power` plat à 100 W, `cadence` à 0 | l'identité commune est ce qui débloque le canal de puissance : une activité e-bike ne prend la puissance que sur le canal du système e-bike | garder l'identité unique (produit), retirer le banc ; la question de la grandeur (§14.6) vient ensuite |
| toujours pas nos 100 W, mais `power`/`cadence` enregistrés avec une autre valeur | la montre suit un autre chemin que nos pages | lire page à page avec un enregistreur ANT+ indépendant (le téléphone ou l'Edge en mode capteur), plus une sortie en mode démo vélo hors tension (§14.5) pour un émetteur unique |
| rien de changé, comme en E | l'identité n'est pas la cause ; il ne reste que le contenu de nos pages 0x10/0x01/0x06 | comparer nos octets avec ceux d'un capteur de puissance réel, page par page (le fichier de référence le permet), et porter la puissance sur le canal LEV si c'est ce que l'activité e-bike consomme |

## 17. Outil de banc : le `PASSED (passed=36)` de cette après-midi ne validait pas le code courant

Mesuré en cherchant pourquoi une assertion fausse passait. La chaîne de banc est
`monkeyc -t` → `monkeydo <fichier> enduro /t` → `simulator.exe`. Ce qui a été observé, dans cet ordre :

1. `profileIdentityTest` comparait `4661` à `$.NUMBER_BP` qui valait 4660 (le journal du simulateur
   imprimait bien `dn=4660`) : annoncé **PASS**. Le message de l'assertion était pourtant présent dans
   le binaire compilé.
2. Une division par zéro en **première ligne** de ce même test : toujours PASS, et un
   `System.println("SONDE_ATTEINTE")` en première ligne : **aucune sortie**, alors que les
   `System.println` d'`AntChannel` sont, eux, visibles.
3. Le test exécuté contenait 36 tests. Un test ajouté au source n'était pas dans la liste exécutée, et
   `monkeydo … /t <ce nom>` répond `ASSERTION FAILED: Could not find '<nom>'` (pile dans
   `CIQ_LOG.YML`, `UnitTests.runTest`) — le programme exécuté ne contient donc pas le test ajouté.
4. **Preuve définitive** : `levAllowedTest` renommé `levAllowedQQTest`, recompilé et poussé → le
   simulateur a continué d'exécuter `levAllowedTest`, et `levAllowedQQTest` n'apparaissait nulle part.

Le simulateur gardait installée la copie poussée à **17:38** (`…\com.garmin.connectiq\GARMIN\APPS\MEDIA\
EBIKE-T1.PRG`) et n'installait pas les fichiers poussés ensuite. Ce qui n'a **pas** suffi à le faire
changer : redémarrer `simulator.exe`, vider le répertoire d'échange `GARMIN\APPS\*.iq`, pousser sous le
même nom de fichier (`EBIKE-T1.iq`), changer la version de l'application dans `manifest.xml`
(0.1.1 → 0.1.9). La raison a été trouvée ensuite : **le simulateur n'accepte un champ de données que
s'il y a déjà une session d'activité en cours** — sans elle, la poussée bloque plus de 600 s sans aucune
sortie ; avec elle, le même build s'exécute immédiatement (le journal de §16 ci-dessus porte
`dn=4661`, valeur qui n'existe que dans le code courant). Règle reportée dans `docs/BUILD.md`.

**Règle pour la suite.** Deux vérifications avant de croire un `PASSED` : (a) pousser un build où un
test a été **renommé** et vérifier que c'est le nouveau nom qui s'exécute ; (b) la sémantique réelle des
assertions (`Test.assertEqual*` lèvent-ils ? un `return false` est-il compté ?) n'a jamais été observée
sur ce banc — le seul cas vu est `Could not find`, donc **rien ne prouve ici qu'une assertion fausse
serait signalée**. Les « 36/36 » de la campagne (phases A à E) sont donc à relire comme : *le programme
de 17:38 s'exécute sans exception*, pas comme *les tests du code courant passent*. Les phases A–E ont
été jugées sur les mesures de l'appareil, pas sur cette suite ; les conclusions du dossier ne changent
pas, mais la suite doit être relancée sur un banc qui installe le nouveau build avant d'en tirer quoi
que ce soit.


## 18. Phase F mesurée (09:14:14, 118 s au poignet) : l'identité commune est accordée, et ne change rien

Le banc F posait les deux canaux au même numéro, 4661, le produit et le numéro de série
communs (`AntPages.NUMBER_BP = NUMBER_LEV = 4661`). L'appareil a émis 650 trames BP sur
210 s (3,1 Hz, `W=…,100,…` fenêtre par fenêtre, moyenne 100 W crête 100 W, **0 trame à 0 W**)
et 652 trames LEV ; `open=2` tout du long. L'edge a donc bel et bien porté 100 W sur les
deux canaux, sans la moindre trame vide.

Ce que le `.FIT` de la montre (25222122275, 119 points à 1 Hz) dit, lui :

| ce qu'on demandait | ce qui est mesuré |
|---|---|
| la montre déclare-t-elle notre canal comme émetteur ? | **oui, pour les deux.** `device_info` type 20 (LEV) **et** type 11 (BicyclePower) portent `serial_number=4661`, `product=21553`, `manufacturer=garmin`, `source_type=antplus`, `ant_network=antplus` : trois entrées « NOTRE PONT », une par canal apparié |
| y a-t-il un autre capteur de puissance dans la session ? | non. Le seul type 11 est le nôtre ; les 12 entrées `source_type=local` sont les capteurs internes de la montre (déjà vues dans le fichier de référence, §16) |
| la puissance enregistrée vient-elle de nos trames ? | **non.** `power` : min 1, **médiane 24**, max 62 ; `powerwho.py 100` : **0 point sur 119 à ±2 W des 100 W posés**, écart médian 76 W |
| et la cadence ? | `cadence` médiane 76, max 97 : c'est bien la nôtre (le journal porte les mêmes octets cadence). Le lien radio fonctionne, le champ cadence traverse |

Autrement dit : la montre nous apparie, nous enregistre comme capteur de puissance,
lit notre cadence — et n'utilise pas nos watts. L'hypothèse de l'identité commune
(tableau §16, ligne « power plat à 100 W ») est **réfutée par le haut** : ce n'est pas
le numéro qui bloquait l'appariement, l'appariement était déjà pris.

### 18.1 Le rapport n'est pas un facteur d'échelle : c'est une autre grandeur

`hbvsfit.py` (calage des horloges par la cadence, −85 s de décalage montre/edge, corr 0,991 —
l'horloge de la montre est en UTC) :

```
-- cadence  : rapport médian .FIT/journal 1,00 (min 0,89, max 1,07)
-- puissance: corr −0,550, rapport médian 0,32 (min 0,08, max 0,95)
```

La cadence passe à 1,00, la puissance non : il ne reste aucune explication par l'octet
que nous posons — ni l'encodage Table 8-1, vérifié octet par octet dans le journal
(`p=10.<evt>.ff.<cad>.<cum>.<W>` = `10.13.ff.4c.07.40.64.00` : cadence 0x4c=76, cumul
0x4007=16391 J, puissance 0x0064=100 W), ni un facteur 10, ni l'usure du cumul.

`powersource.py` sur nos deux fichiers : corr(power, vitesse) = **−0,252**, corr(power, v³) =
−0,240. Ce n'est pas non plus une puissance recalculée par la montre depuis sa vitesse.

La forme des nombres accuse autre chose : `power` est **non nul quand `cadence` est à 0**
(ligne du haut du classement, `08:14:14 power=61 cad=0`) — ce que ne produit aucun capteur
au pédalier, mais exactement ce qu'on attend d'une **puissance moteur**, qui tourne à l'arrêt.
La moyenne 25 W au poignet pendant que l'edge affichait 100 W constants, et le rapport 0,32
déjà mesuré en phase D (0,24), pointent vers une soustraction : la montre enregistrerait la
puissance **résiduelle** après une grandeur qu'elle connaît déjà, pas la nôtre.

### 18.2 Ce qui reste ouvert, et le banc qui le ferme

Trois grandeurs jamais variées portent la puissance entre le vélo et la montre : l'activité
`e_bike_mountain` (annulée §16), le pourcentage d'assistance, et le pourcentage de puissance
moteur. Les deux dernières sortent de notre BLE FD6D et ne sont **jamais** émises sur nos pages :
`AntPages.levSpeedSystem1Page` écrit un `travelMode` (Table 5-4) et `levBatteryStatePage` un
pourcentage d'assistance — **mais aucun octet ne porte une puissance moteur, et le fichier de
référence §16, lui, enregistre `ebike_assist_mode` à chaque point (vues 7 et 4), ce que le nôtre ne fait pas.**

Le banc G ferme cette question sans toucher à la puissance posée : le journal porte désormais
`A=<% assistance>` (`AntBridge.hbLine`, test `hbLineCarriesEmittedValues`) et `hbvsfit.py`
ajoute une section « puissance PREVUE w × (1 − A/100) ». Un seul ride, le même banc que F
(100 W constants), et la réponse est directe :

| ce que rend le banc G | conclusion |
|---|---|
| rapport `.FIT / (w × (1 − A/100))` ≈ 1,00 | la montre enregistre la puissance du cycliste, pas celle de l'antenne : la sienne est calculée, notre canal BP n'est qu'un cadencier. Le pont doit porter la puissance moteur, pas la puissance pédale |
| rapport ≈ 0,32, comme avec `w` seul | l'assistance n'explique pas non plus : la montre ne consomme pas le champ de puissance d'un appareil qu'elle apparie pourtant. Prochaine étape : comparer nos octets BP avec un enregistreur ANT+ indépendant |
| rien de lisible (corr ~0) | la corrélation puissance/vitesse négative de nos deux fichiers est un artefact d'échantillonnage, il faut reprendre l'attribution avant toute nouvelle idée |

Monte du banc G : `-d edgeexplore` 162 972 octets, md5 `AB02FBC95E4A7C79CCB7A45DB7235396`,
journal zéro à la monte. Le build de banc est instrumenté et dépasse le plafond `enduro`
(35 978 octets) ; la porte de sortie reste le commit qui retire l'instrumentation.


## 19. Phase G mesurée (10:43 et 10:44, deux sorties) : couper le LEV ne change rien ; le banc H est en place

Deux sorties de 53 et 42 points avec le banc F (100 W constants), plus un réglage neuf côté
montre : à la seconde sortie, l'utilisateur a **désactivé le capteur LEV sur l'epix**.

| | test 1, LEV actif (09:43:05) | test 2, LEV coupé (09:44:35) |
|---|---|---|
| `device_info` de notre pont | 5 entrées : type 11 **et** type 20, `serial_number=4661`, `product=21553` | 2 entrées : type 11 seulement |
| `power` | min 1, médiane 29, max **122** — 0 point sur 53 à ±2 W des 100 W | min 10, médiane 24, max **108** — 3 points sur 42 à ±2 W |
| `cadence` | médiane 64, max 99 | médiane 79, max 95 |
| `ebike_battery_level` / `ebike_travel_range` | présents (notre canal LEV, conclusion §16 confirmée) | **absents** — donc ces champs venaient bien de notre LEV |
| `ebike_assist_mode` | **jamais** (la référence §16 le met à chaque point) | jamais (pas de LEV) |

Trois choses sont fermées par ces nombres :

1. **Un `power` max de 122 et 108 avec 100 W posés** : la puissance enregistrée ne peut pas
   sortir de notre champ puissance, même déformé. Les 3 points à 100 ±2 du test 2, isolés dans
   une distribution qui dépasse 100, ne sont pas un signal.
2. **Le canal LEV est consommé (les champs e-bike du record viennent de nous) mais n'est pas
   la porte de la puissance** : le couper ne déplace pas `power` d'un point.
3. **Nos pages ne produisent pas `ebike_assist_mode`** : le `travelMode` (bits 5-3 de la page 1)
   et le % d'assistance (page 3) que nous émettons ne remplissent pas ce champ, là où le vélo
   de référence le remplit (7, 4). La version « % » de l'hypothèse G ne peut donc pas non plus
   expliquer nos 0,24-0,32.

Le test prévu `fitpower = w × (1 − A/100)` n'a pas pu être jugé : `E:` n'était plus monté à
l'analyse — et surtout (correction du 2026-11-28, §19.2) le fichier de journal n'est jamais
recréé automatiquement : soit le « journal zéro » de la monte de 10:20 l'a **supprimé** et rien
n'a jamais été écrit, soit les journaux G ont survécu jusqu'à la monte H du soir, dont le
`Remove-Item` les a détruits (la commande exacte de 10:20 n'a pas été consignée — le doute
reste, la perte est la même). Le test `w × (1 − A)` est donc perdu à la source ; le banc H le
remplace avec une discriminante bien plus forte (le démo émet A ≈ 100 %, la prédiction
`w × (1 − A)` y vaut ~0 W contre un sinus 100-260 W attendu sinon).

### 19.1 Banc H : le mode démo avec le pont, un seul émetteur à l'antenne

Changements de code (ceux annoncés au plan révisé de §16) :

- `EbikeField` : le démo ne stoppe plus le pont ; si le réglage « pont » est actif, le pont
  démarre même en démo (`_ensureMode` et `getInitialView` à l'identique). Le pompage vient du
  cycle de dessin (`onIdleBeat`), qui fonctionne sans BLE.
- La fraîcheur n'a rien demandé : `DemoManager.onTick` pose `connected=true` et `lastUpdate` à
  chaque tick, donc `AntBridge.isFresh()` est vrai tel quel — vérifié en lisant le code, à
  confirmer par le journal du banc.
- `TEST_WATTS = -1` : le banc H n'a plus besoin de constante, le démo émet une série connue
  **et variant** — bien meilleure signature.

Séries du démo (`DemoManager`, par tick de 1 s, bruit ±bornes) : vitesse 16 + 6·sin(t/7) ;
**puissance 80 + 6,5·vitesse (±25)** ≈ 100-260 W, période ≈ 44 s ; cadence 82 ± 5 (période
~28 s) ; **assistance ≈ 94-100 %** ; mode d'assistance 1..4 cyclique (jamais émis par nos pages).

Le banc se jugera sans ambiguïté, la cadence du démo (bande 77-87, aucune autre source sur la
montre) calant les horloges :

| ce que le `.FIT` de l'epix enregistre | conclusion |
|---|---|
| le sinus 100-260 W (corr élevée avec la courbe du démo) | la montre sait consommer notre champ puissance quand rien d'autre ne parle : tout ce qui a été mesuré en vélo réel est une **concurrence de sources** côté montre, pas un défaut de nos pages |
| ≈ 0 W (la montre calcule `w × (1 − A)` et le démo dit A ≈ 100 %) | l'atténuation vient bien d'une conversion par l'assistance ; la valeur à poser sur nos pages est la puissance **résiduelle**, ou il faut rendre A inoffensif |
| ni l'un ni l'autre (corr ≈ 0) | la montre ne consomme le champ puissance d'aucun appareil BicyclePower dans cette activité — le port du pont vers la valeur utile passe alors par l'app |

Monte du banc H : `-d edgeexplore` 163 100 octets, md5 `8598A053D8992B44FE227114CFD4E523`,
journal zéro à la monte. Taille enduro hors tests **36 078 octets** (instrumentée, acceptée ;
le budget du commit de dépouillement monte à 3 310). Le protocole de mesure est dans
`docs/BUILD.md` côté réglages : activer « Mode démo » dans les réglages du champ de données,
garder le pont activé, sortir ~3 min edge+montre vélo hors tension, **rebrancher l'edge aussitôt**.

### 19.2 Réglages hors écran : la passe Garmin Connect Mobile (2026-11-28)

Sur l'edge, le menu d'options d'un champ de données ne s'ouvre jamais — mesuré déjà à la
décision D5, reconfirmé par l'utilisateur au banc H : impossible d'activer « Mode démo » sur
l'appareil. La passe officielle est celle des **app settings** du SDK (doc Core Topics
« Properties and Settings ») : `<properties>` + `<settings>` dans les resources, éditables
depuis Garmin Connect Mobile / Garmin Express, lues à l'exécution par
`Application.Properties.getValue()`.

Ajouté : `resources/settings.xml` déclare les neuf réglages (démo, pont, étiquettes, cinq
métriques, FTP 0-400) avec **les mêmes ids que les clés de `EbikeConfig`** (ids sans points :
la référence ressource `@Properties.<id>` doit rester parsable). `EbikeConfig._any` lit dans
l'ordre **stockage local (menu appareil) → propriété application (téléphone) → défaut**, donc
le choix fait sur un appareil à menu gagne localement, et sur l'edge seule la passe téléphone
existe. Les défauts `settings.xml` sont égaux aux défauts du code ; le test
`configPropertyNamesResolve` (nécessite `import Toybox.Test` dans le fichier — pic du 2026-11-28 :
sans import, `Cannot resolve type 'Test.Logger'`) ne détecte pas la dérive silencieuse id/constante,
mais la compile échoue déjà si une `propertyKey` est inconnue. Les anciennes clés `cfg.*` à points
sont abandonnées : rien n'avait jamais été stocké sous ces clés sur l'edge.

Conséquence pour le banc H : « Mode démo » s'active depuis les réglages de l'application dans
Garmin Connect Mobile, pas sur l'edge. Le fichier `E:\GARMIN\Apps\LOGS\MGUDASH.TXT` absent à la
monte n'était **pas** normal — correction du 2026-11-28, à la lecture de la doc SDK que
l'utilisateur demandait de relire (« Testing and Debugging » : « These log files are not
automatically created, so they must be manually created on the device and named to match the
name of the app's corresponding PRG file ») : il faut le créer **vide** après chaque monte, du
même nom que le `.PRG`, sinon tout le flux `System.println` est perdu sans bruit. Zéro de
journal = tronquer (`Clear-Content`), jamais supprimer. Et ce n'est pas un défaut du runtime :
c'est le mécanisme voulu — sans fichier, aucune sortie `System.println` n'est écrite, donc une
installation de production ne laisse aucun fichier de log qui traîne (remarque de l'utilisateur,
à garder pour le commit de dépouillement : ne rien prévoir côté app). Pour les deux tests G,
impossible de trancher entre « jamais écrit » (si le « journal zéro » de la monte de 10:20 avait
supprimé le fichier — commande non consignée) et « détruit par ma monte H du soir en
`Remove-Item` » ; dans les deux cas le `.TXT` recherché n'existera plus et le test
`w × (1 − A)` est perdu à la source. Les journaux F, eux, existaient parce que la monte F
avait **vidé à 0 octet**, pas supprimé. Monte H avec réglages : 167 132 octets,
md5 `E9FBCF0878F516D9617069F435A822F4` (build SDK 9.3.0 explicitement — les montes du matin
étaient parties sur le SDK 9.1.0 par un `-First 1` du script, sans effet visible à l'appareil).
Taille enduro hors tests 36 223 octets ; budget de dépouillement 3 455.

### 19.3 Mode démo par défaut : l'éditeur de réglages n'apparaît pas en sideload (2026-11-28)

Mesure de l'utilisateur après la monte avec réglages : les app settings « MGU Dashboard »
n'apparaissent **pas** dans Garmin Connect Mobile pour une application chargée par sideload —
l'édition des réglages accompagne une installation depuis le store. Avec le menu du champ
absent de l'edge (D5), aucun chemin ne permettait d'activer le mode démo. Le banc H est donc
monté avec **démo par défaut** : défaut `isDemo()` à `true` et défaut `cfgDemo` de
`settings.xml` à `true` (les deux passes restent cohérentes), test `configPropertyNamesResolve`
mis à jour avec la mention du retour à `false` au commit de dépouillement. C'est le même
statut que `TEST_WATTS` et `HB_MS` : instrumentation de banc, à défaire avant publication.

Vérification du journal pré-écrit, avant la monte démo (la preuve attendait depuis §19.2) :
le `MGUDASH.TXT` créé vide à 20:37 a bien reçu 5 lignes du montage précédent — `ANT BP TRY →
OPEN` et `ANT LEV TRY → OPEN` (`dn=4661`), puis la première ligne HB `age=2147483647 w=-
cad=- mot=- A=-` avec la page `10.01.ff.ff.00.00.00.00` : portes fermées rendues par les
marqueurs invalides du profil, jamais par une fermeture de canal — exactement le comportement
attendu d'un démarrage sans vélo. Sauvé dans le sandbox (`v0.benchH-precheck-MGUDASH.TXT`) puis
journal tronqué à 0 (jamais supprimé, règle §19.2).

Monte H2 (démo par défaut) : `-d edgeexplore` 167 132 octets, md5
`074FD107F9CA40CC8C3DC39F145164BF` ; taille enduro hors tests inchangée, 36 223.
Compil `-t -l 2` propres sur les quatre appareils. Protocole du banc simplifié : plus aucun
réglage à toucher — activité sur l'edge + activité VTT électrique sur l'epix, vélo hors
tension, ~3 min, rebrancher l'edge sur `E:` aussitôt.

### 19.4 Banc H2 jugé négatif : le mode démo ne s'active pas par défaut en sideload (2026-11-28, soir)

Sortie au bord de la route avec la monte H2 (démo « par défaut » code+XML) : l'écran reste à
« recherche… ». Le journal (sauvé `v0.benchH2-sansDemo-MGUDASH.TXT`) dit la même chose en
mieux : deux sessions, `ANT BP TRY→OPEN` et `ANT LEV TRY→OPEN`, puis **toutes les lignes HB
`age=2147483647 w=- cad=- mot=- A=-`** avec les pages à marqueurs invalides — le pont tourne,
le pompage aussi, mais le modèle n'a jamais été alimenté : `isDemo()` valait faux sur l'appareil
malgré le défaut `true` du code et de `settings.xml`.

Mécanisme plausible, le seul qui colle à l'observation : le magasin de propriétés de l'appareil
matérialise les défauts **au premier install** qui déclare les propriétés (la monte E9FBCF08,
`cfgDemo=false`) et une mise à jour `.PRG` ne réinitialise pas cette valeur ; la lecture
`Application.Properties` renvoie donc un `false` booléen, non null, qui masque le défaut du
code. Non prouvé directement (on ne peut pas lire le magasin de l'edge), mais la parade ne
dépend pas de la preuve.

Correctif de banc, façon `TEST_WATTS` : **`const FORCE_DEMO = true`** dans `EbikeConfig`,
utilisé avant toute lecture de réglage dans `isDemo()`. À passer à `false` (ou supprimer) au
commit de dépouillement. Ajout d'une **marque de construction dans le journal** : la ligne
`APP h3 demo=… bridge=…` imprimée à l'initialisation du champ — témoin à la fois de
l'identité du build (règle §17) et de la config réellement résolue sur l'appareil, ce qui a
justement manqué ce soir.

Monte H3 : `-d edgeexplore` 167 276 octets, md5 `4286C4A12D45FA8DAE22B60455AF41B7`, journal
tronqué (fichier conservé). Enduro hors tests 36 325 (budget de dépouillement 3 557).
Compil `-t -l 2` propres sur les quatre appareils. Le protocole du banc ne change pas — mais
le premier témoin attendu au prochain essai est la ligne `APP h3 demo=true`.

## 20. Banc H3, verdict : la montre consomme nos pages watt pour watt (2026-11-28, 19:59-20:04)

Sortie de 126 points en mode démo, vélo hors tension. Journal sauvé
`v0.benchH3-MGUDASH.TXT` (avec la marque `APP h3 demo=true bridge=true`), `.FIT`
`25229025484` (l'activité epix) ; `25229026466` est l'activité hôte de l'edge, sans capteur.

Cales d'horloge par la cadence (décalage −150 s, comme d'habitude l'horloge du `.FIT` en
retrait), puis comparaison point à point (`hbvsfit.py`) :

| grandeur | journal (antenne) | `.FIT` (montre) | rapport médian |
|---|---|---|---|
| cadence | moy 80,8 | moy 81,4 | **1,01** (0,94-1,05, n=13, corr 0,91) |
| puissance | moy 175,0 W | moy **172,5 W** | **1,03** (0,77-1,24, corr 0,82) |
| puissance prévue `w × (1 − A/100)` | ~7 W (A≈100) | 172,5 W | 22,7, corr 0,13 — **hypothèse G morte** |

Les écarts point à point (0,77-1,24) s'expliquent par l'échantillonnage : le démo régénère son
bruit ±25 W à chaque tick, le journal échantillonne à 10 s, le `.FIT` à 1 s — la médiane à
1,03 sur la moyenne 175 W est le signal. Preuves de concurrence : `ebike_battery_level=84` et
`ebike_travel_range=77` dans les records (le SOC du démo ≈ 85), 5 `device_info` de notre pont
(4661/21553) sur les deux types.

### Ce que ce banc ferme

1. **Nos pages sont consommables et fidèles** : quand nous sommes le seul émetteur, la montre
   enregistre notre champ puissance **tel quel**, watt pour watt, et notre cadence telle quelle.
   codage, transport, appairage : rien à reprendre.
2. **L'hypothèse G (la montre retranche l'assistance) est morte** : avec A≈100 % émis, la
   prédiction `w × (1 − A)` valait ~7 W et la montre a enregistré 172 W.
3. La panne H2 (démo non activé par les défauts) est fermée opérationnellement par
   `FORCE_DEMO` ; le mécanisme magasin-de-propriétés reste une hypothèse non lisible directement.

### Ce que ça ouvre : le mystère réel est resserré, pas résolu

Sur les sorties vélo réel, la puissance enregistrée restait 0,16-0,32× notre champ — et le
re-examen des trois `.FIT` (real rides + banc) au `fitdevs.py` complet ne trouve **aucun autre
émetteur à distance appairé** : pas de FD6D ANT+ caché. La différence entre banc réussi et
sortie réelle n'est donc ni le transport ni un appareil concurrent appairé, mais ce qui change
dans nos pages quand le vélo parle : **l'assistance émise (70-90 au lieu de ~100)**, la vitesse
réelle, les valeurs moteur. Observation qui colle : le facteur observé en vélo réel (0,16-0,32)
est proche de `1 − A/100` avec le A réel — mais le banc A≈100 a donné rapport 1,03, pas 0.
Reste à cartographier la fonction de transfert de la montre : un banc démo faisant **balayer
l'assistance de 20 à 100 %** (banc H4) la mesurerait directement, point par point.

## 21. Banc H4 préparé : balayage d'assistance 20→100→20 (2026-11-28, soir)

H3 a prouvé la fidélité du canal (rapport 1,03) avec A≈94-100 ; les sorties vélo réel
enregistraient 0,16-0,32× avec A 70-90. La seule variable qui reste à isoler est **l'assistance
émise elle-même**. Le démo la fait maintenant balayer en triangulaire **20→100→20 sur 240 s**,
sans bruit (le H3 a montré que son bruit ±25 W brouille la comparaison point à point entre
l'échantillonnage du journal à 10 s et celui du `.FIT` à 1 s). La puissance moteur simulée suit
le niveau d'assistance (50 % = moteur ≈ cycliste) pour la cohérence d'affichage ; le couple
w/cadence/vitesse du H3 est inchangé. Marque de build portée à `APP h4`.

Monte H4 : `-d edgeexplore` 167 372 octets, md5 `41AC4E874AE62D03F79203588CF95CF9`, journal
tronqué (fichier conservé). Compil `-t -l 2` propres sur les quatre appareils.

Protocole : activité edge + VTT électrique epix, vélo hors tension, **≈ 4 min 30** (le balayage
monte de 20 à 100 dans les 240 premières secondes ; rester sous la rotation du journal ~4-5 min).
Rebrancher l'edge aussitôt. La puissance émise reste la sinus 100-260 W du H3 — elle sert de
repère, c'est son **rapport à la sortie de la montre en fonction de A** qui est la mesure.

| ce que le rapport `.FIT`/journal montre le long du balayage | conclusion |
|---|---|
| plat à ~1,0 quel que soit A | la montre ne dépend pas de l'assistance ; chercher la next variable (vitesse réelle ? puissance moteur ?) ailleurs que dans la page 3 |
| ≈ 1 − A/100 sous ~100, et ~1,0 près de 100 | l'atténuation est bien l'assistance ; près de 100 le codage de la page 3 rend A inopérant (à vérifier octet par octet) ; la valeur utile à émettre est `w / (1 − A/100)` ou A doit rester hors jeu |
| toute autre courbe | elle est mesurée point par point : la formule de la montre est à en déduire, pas à deviner |

## 22. Banc H4 jugé : l'assistance est innocente ; et trois enseignements de protocole (2026-11-28, 20:18-20:22)

Sortie avec balayage d'assistance 20→100→20. Journal : BAK complet (33 lignes dès t=12,
marque `APP h4 demo=true`) + TXT 1 ligne (t=296) — fusion `v0.benchH4-MGUDASH-complet.TXT`.
`.FIT` epix : `25229142044` (258 points) ; `25229142972` : l'activité hôte de l'edge.

### Le jugement : premier row de la table §21 — rapport plat vs A

Alignement par la cadence (décalage −185 s, corr 0,91, rapport médian 1,00), puis rapport
`.FIT`/journal par palier d'assistance émise (`tools/hbh4.py`, nouveau) :

| A émis | rapport médian `.FIT`/journal |
|---|---|
| 20-40 | 1,17 (n=6) |
| 40-60 | 1,20 (n=6) |
| 60-100 | pas de points (voir protocole ci-dessous) — mais H3 avait A≈94-100 → 1,03 |

**La montre ne retranche rien selon l'assistance** : le rapport ne dépend pas de A. L'atténuation
observée sur les sorties vélo réel (0,16-0,32×) n'est donc pas une fonction de l'assistance
émise. Les écarts point à point (0,61-1,39) s'expliquent par le sinus de puissance (±40 W par
fenêtre de 10 s) contre l'échantillon du journal ; les médianes par palier sont la mesure.
(Noté : la médiane 1,17-1,20 est un peu au-dessus du 1,03 de H3, même cause d'échantillonnage,
n=12 — rien d'exploitable là-dedans.)

### Les trois observations de l'utilisateur, vérifiées dans les fichiers

1. **« L'edge démarre le DF dès l'allumage »** — confirmé, et c'est ce qui explique tout le
   reste : le champ tourne dès t=0 à ~20:15:01, l'activité epix ne démarre qu'à 20:18:06.
   Le balayage d'assistance (qui part du démarrage du champ) était déjà redescendu à ~58 %
   quand la montre a commencé à enregistrer — d'où la couverture A 20-58 seulement.
   Leçon de banc : allumer l'edge et démarrer l'activité qui héberge le champ dans la minute,
   puis démarrer la montre.
2. **« L'epix ne s'est connectée que tardivement »** — en réalité la montre s'appaire dès sa
   propre trame +2 s : la puissance est non nulle au 3e record (20:18:08). Ce qui était tardif,
   c'est le démarrage de la montre par rapport au champ (point 1). Le mauvais alignement des
   démarrages est le seul coupable.
3. **« Pics de puissance aberrants »** — deux salves dans le `.FIT` : 516 W ×3 s (20:19:28-30)
   et 441 W ×4 s (20:21:26-33), cadence intacte autour, alors que l'émission max du banc était
   246 W. Un point qui intrigue : le compteur de joules de notre page 0x10 valait ~51 600 J à
   l'instant du premier pic — 516 = compteur/100, champ 16 bits lu à la place du champ puissance
   ? Le second pic ne colle pas à cette explication. Artefact de la montre, 7 points sur 258
   (0,5 %), non bloquant pour le jugement (médian), à garder en mémoire.

### Deux pièges de banc notés

- **Après rotation, le journal peut s'arrêter alors que le champ tourne** : le TXT neuf a reçu
  une ligne (t=296) puis plus rien, alors que le `.FIT` prouve que le pont a émis jusqu'à
  ~20:22. La rotation ne déplace pas seulement la tête, elle peut tarir le flux. Rester sous
  le budget (~4 min à `HB_MS=10000`) et copier immédiatement.
- **Trous de 2-3 s dans le flux enregistré** (20:21:22-24 : `power=0 cadence=0` puis reprise) :
  le pont ne pompe en démo que par le dessin ; si l'écran de l'edge change de page, la source
  de pompage disparaît (jamais testé explicitement, à vérifier si le phénomène se reproduit).

### Prochaine étape que ces résultats imposent : banc H5, la vitesse réelle

Il ne reste plus qu'une variable qui distingue les bancs fidèles des sorties réelles : **la
montre a une vitesse GPS dans les sorties réelles, pas dans les bancs** (speed absent du
`.FIT` de banc). Hypothèse H : quand elle a une vitesse, la montre retranche de la puissance
reçue son propre modèle physique (~k·v³) — ce qui rendrait compte aussi des puissances non
nulles à cadence 0 (§18). Testable sans vélo sous tension : sortie réelle, **vélo éteint**
(FD6D hors tension), mode démo actif (monte H4 en place) — la démo émet w connu, la montre a
la vitesse vraie. Rapport plat → la vitesse est innocente aussi et le mystère est ailleurs ;
retranchement corrélé à v³ → c'est la montre, et la valeur à poser sur nos pages devrait être
compensée.

## 23. Banc H5 jugé : la vitesse aussi est innocente ; reste la source réelle — banc H6 (2026-11-29, 10:28-10:31)

Sortie réelle vélo éteint, démo forcé, les deux appareils démarrés presque ensemble (décalage
d'horloge réduit à −30 s, contre −150/−185 avant — la leçon de §22 a servi). Journal fusionné
`v0.benchH5-MGUDASH-complet.TXT` (37 lignes HB, 2 redémarrages), `.FIT` epix
`25233540422` (80 points ; `25233526467` = l'activité hôte de l'edge).

Outil nouveau : `tools/hbh5.py` (rapports par palier de vitesse + reliquat `w − .FIT` contre
`v³` ; attention, `enhanced_speed` du .FIT est en mm/s).

| mesure | résultat |
|---|---|
| rapport `.FIT`/journal | **médian 0,94** (0,85-1,16 hors le trou du redémarrage, n=16) |
| vitesse GPS de la montre | présente toute la sortie, 14-22 km/h (`enhanced_speed`) |
| reliquat `w − .FIT` vs `v³` | corr 0,11, reliquat ±25 W = bruit du démo — **aucun retranchement physique** |

**La vitesse réelle ne change rien** : la montre enregistre notre puissance, en plein air, avec
sa vitesse GPS. Avec H3 (fidèle, salle) et H4 (plat vs assistance), toutes les différences
contrôlables entre bancs fidèles et sorties réelles 0,16-0,32× sont éliminées une par une :
codage, transport, appairage, activité, assistance, vitesse. La seule qui reste est **la source
des données du modèle ce jour-là : le FD6D réel** — et le fait que nos pages portaient alors
`TEST_WATTS=100` posé sur un modèle réel, configuration jamais re-jugée en propre.

### Observations de ce matin, à garder

- Deux instances du champ ont vécu en même temps avant la sortie : l'instance de la vieille
  monte (écran d'accueil de l'edge, `open=2`, pompage du démo actif) et celle créée par le
  démarrage de l'activité. Deux canaux `dn=4661` simultanés ont existé brièvement. Les
  appariements du `.FIT` et les rapports n'en sont pas troublés, mais leçon de banc :
  **redémarrer l'edge avant un banc**, et vérifier dans le journal qu'une seule séquence
  `TRY/OPEN/APP` précède la sortie.
- Le vieux fichier TXT d'hier a tourné une deuxième fois ; le `BAK` du matin contenait la
  dernière ligne de la sortie de la veille en tête —fusionner BAK+TXT et vérifier la
  continuité des `t` avant de juger (fait ici).
- Le trou `power=0 cadence=0` à t=112 correspond au second redémarrage du champ (le journal
  porte `TRY/OPEN/APP h4` juste après) — la montre passe à zéro quand l'émetteur meurt, ce
  qui explique en partie les puissances bizarres de fin de sortie vues au §22.

### Banc H6 préparé : la sortie réelle propre, comportement produit

`FORCE_DEMO=false`, défauts `cfgDemo` code et XML remis à `false` (le magasin de l'edge tient
déjà false de son premier install ; la ligne `APP h6 demo=false` du journal en sera le contrôle),
`TEST_WATTS=-1` inchangé — le champ passe‑through du modèle FD6D, exactement le produit. Monte
H6 : `-d edgeexplore` 167 372 octets, md5 `45FB2D69FF291ADC3EA2F314B9114F6A`, journal tronqué.
Taille enduro hors tests 36 357 (budget de dépouillement 3 589). Compil `-t -l 2` propres sur
les quatre appareils.

Protocole : redémarrer l'edge d'abord ; vélo sous tension (FD6D connecté), activité edge +
VTT électrique epix, **4 min maximum**, les deux démarrages à moins d'une minute d'écart ;
rebrancher l'edge aussitôt. Table de jugement :

| ce que le `.FIT` enregistre | conclusion |
|---|---|
| la puissance réelle du modèle (rapport ~1) | le 0,16-0,32× des campagnes D-G était un artefact de leur instrumentation (TEST_WATTS posé sur un modèle réel) — le pont fonctionne en sortie réelle, on peut débrancher l'instrumentation |
| encore ~0,25× de ce que la page porte | la source réelle est en cause : ce que le FD6D envoie au modèle déforme quelque chose que la montre voit via nos pages LEV/BP — le journal complet (w/mot/A/vitesse) dira quelle quantité |

## 24. Banc H6 jugé : le problème est reproduit en configuration produit — et le journal dit pourquoi il est cherchable (2026-11-29, 12:49-12:50 UTC)

Sortie réelle vélo sous tension, démo éteint, `TEST_WATTS=-1` : comportement produit pur.
Observation de l'utilisateur : la puissance affichée sur l'edge est bien plus élevée que sur
l'epix. Le `.FIT` `25235368453` (81 points) confirme : la montre enregistre **10-32 W** là où
nos pages portaient **40-80 W** — rapport ≈ 0,25, le facteur des campagnes D-G est de retour,
configuration propre. La cadence enregistrée suit la nôtre (73-95), les deux canaux sont
appairés (`NOTRE PONT` ×4), les champs LEV sont là. Le fichier de l'edge : `25235368453` est
l'activité epix, `25235489087` l'hôte edge.

**Contexte donné par l'utilisateur après coup :** le vélo a 5 niveaux d'assistance (0 à 4) et la
sortie H6 a été faite **au niveau 0** — vélo sous tension, moteur non engagé ; c'est ce mode qui
permet au FD6D de mesurer et transmettre la puissance au pédalier. Donc « assistance 0 %,
moteur 0 W » sur nos pages était **exact et correct** pour cette sortie. Cela reformule
l'hypothèse : le 0 émis n'est pas une erreur d'encodage à corriger par un marqueur invalide,
c'est la description fidèle de l'état du vélo. La question devient : **la montre réagit-elle aux
pages LEV (assistance 0 / moteur 0) dans la façon dont elle consomme la puissance BP ?**
(Note produit distincte : `assistPercent` n'est jamais posée par `BleManager`, donc aux niveaux
1-4 nos pages affirmeraient un faux 0 — à traiter quand le protocole FD6D sera vérifié.)

### Le fait nouveau, et c'est le plus important de la campagne

Le journal de la sortie réelle montre l'**état réel du modèle nourri par le FD6D** :

    HB t=47 … w=60 cad=88 mot=0  A=-
    HB t=57 … w=80 cad=79 mot=0  A=-
    HB t=88 … w=70 cad=74 mot=40 A=-

- `A=-` : `assistPercent` **n'est jamais posée** — `BleManager` ne décode pas ce champ (le seul
  injecteur de moteur dans le code est `Sigma.mc`, un autre protocole). Sur le FD6D,
  `assistPercent` reste null et `motorPowerW` à 0.
- Et nos constructeurs de pages écrivent le champ absent en **0 valide** (`AntPages` page 3,
  commentaire « Un champ absent s'écrit 0 ») — pas en marqueur invalide. **Précision de
  l'utilisateur : la sortie H6 a été faite au niveau d'assistance 0 du vélo** (5 niveaux, 0 à 4 ;
  à 0 le vélo est sous tension sans assistance moteur, et c'est ce mode qui permet au FD6D de
  mesurer et transmettre la puissance au pédalier). Donc l'état « assistance 0 %, moteur 0 W »
  était **normal et correct** : nos pages disaient vrai. L'hypothèse n'est pas un bug
  d'encodage — c'est que **la montre réagit à ce que déclarent les pages LEV** dans sa façon de
  consommer la puissance BP.

Le contraste avec les bancs fidèles est donc exactement là, plus nulle part ailleurs :
H3/H4/H5 émettaient une assistance **valide non nulle** (20-100 %) et un moteur **valide**, la
montre enregistrait watt pour watt ; la sortie réelle émet **assistance 0 et moteur 0** — ce qui,
au niveau 0, est vrai — et la montre enregistre 0,25×. La chaîne d'élimination (transport,
encodage, appairage, type d'activité, valeur d'assistance valide, vitesse) laisse cette seule
différence restante.

(Noté aussi au passage : un `ANT LEV FAIL open refused` suivi d'un OPEN au deuxième essai —
le réessai fonctionne ; et l'activité de l'edge a redémarré en cours de route — trois
instances dans le journal, isoler la session avant d'aligner.)

### Banc H7 monté : le banc qui désigne le coupable

Le démo rejoue la série sinus de H5 (fidèle) mais **pose le modèle dans l'état production** :
`assistPercent = null` (donc page 3 à 0) et `motorPowerW = 0`, marque `APP h7`. Si la montre
retombe à ~0,25× en intérieur vélo éteint, le déclencheur est formellement établi : la montre
traite différemment la puissance BP quand les pages LEV déclarent **assistance 0 / moteur 0** —
le niveau 0 du vélo, précisément le mode où l'utilisateur roule pour mesurer la puissance au
pédalier, donc LE cas produit à corriger. Le correctif n'est PAS un marqueur invalide à la place
du 0 : au niveau 0 le 0 est vrai. Il faudra chercher du côté de ce que la montre attend (pages
d'état LEV moins bavardes ? autre présentation du même état ?) — H7 d'abord, correctif ensuite.

Monte H7 : `-d edgeexplore` 167 100 octets, md5 `FAE1AE5EE612C04D1EC6030C9C926015`, journal
tronqué. Compil `-t -l 2` propres sur les quatre appareils. Protocole : identique à H5
(intérieur, vélo hors tension, ~3-4 min, appareils démarrés à moins d'une minute d'écart).

| résultat du `.FIT` | conclusion |
|---|---|
| rapport ~1 comme H5 | les valeurs LEV nulles ne sont pas en cause : il resterait la magnitude des valeurs (40-80 vs 100-260) — banc suivant : sinus descendant à 40-80 |
| rapport ~0,25 | coupable désigné : la déclaration LEV « assistance 0 / moteur 0 » (état niveau 0 du vélo, émise telle quelle). Chercher le correctif côté émission — et vérifier ce que le FD6D envoie aux niveaux 1-4, car nos pages affirmeraient alors un faux 0 |

### Point produit vérifié dans le code le 29/11 : le % d'assistance LEV n'est pas calculé

Question de l'utilisateur : le rapport (%) d'assistance requis par LEV est-il calculé ? **Non** —
et justement le spec ne le demande pas : LEV 1.1 §5.6 (Table 5-10), page 3, « all fields in this
message are required, **with the exception of % assist** », valeur spéciale 0xFF = inconnu. État
du code :
- le niveau 0-4 est décodé (RX7 `parseAssist` → `assistMode`, affiché + FIT) et la puissance
  moteur aussi (RX2 [0:2] → `motorPowerW`, affichée) — ce sont bien les fonctions vues à l'écran ;
- mais `assistPercent`, le champ qui alimente la page 3 (`AntBridge._levTick`), **n'est jamais
  posé par le chemin FD6D** — d'où A=- et 0 écrit en page 3 sur toutes les sorties réelles, et
  travel mode figé à 000 « assist coupée » même quand le moteur aide ;
- le % est pourtant **déjà sur le fil** : RX2 byte [9] « MotorAssistance u8 % » (observé
  0..76 %, documenté dans le commentaire de `parseMotor`, loggé raw sans injection). Correctif
  produit candidat pour les niveaux 1-4 : `model.assistPercent = d[9]` + travel mode dérivé.
  Au niveau 0 ce champ vaut 0 — la sortie H6 restait donc vraie et conforme ; ne change rien au
  banc H7.

### Hypothese d architecture testee et ecartee le 29/11 : pilotage onCharacteristicChanged vs onUpdate

Question de l utilisateur : la difference demo/FD6D n est-elle pas la cadence (modeles nourris par
onCharacteristicChanged d un cote, onUpdate de l autre) ? L architecture est bien cela (BleManager.mc
276-298 + AntBridge.onBleFrame ~5,75/s vs DemoManager pilote par onUpdate, pont pompet par onIdleBeat
~1/s) - mais elle est EN AMONT du point de rupture, et le journal H6 l innocente : les octets p=
(pageHex(ch.lastPage()), ce qui est remis a la pile radio) portaient W=40-80 et cadence 73-87 sur la
session active, et l epix a enregistre 10-32 avec cette meme cadence. L attenuation est donc dans la
consommation par la montre, pas dans l alimentation du modele. Residuels lies au timing a garder si H7
sort a ~1 : debit de pompage 3-5/s vs ~1/s (fraicheur, pas echelle), et serie reelle bruitee (0 en roue
libre) vs sinus doux - un filtre de la montre traitant differemment bruit et sinus resterait une
hypothese de secours.

### Correlation cadence de pompage / attenuation mesuree le 29/11 - banc H8 decide

Comptees sur les compteurs sent= des journaux : H3 2,07/s, H5 2,12/s (un segment a 1,02/s) -
tous fideles ; H6 en sortie reelle 11,6/s - rapport 0,25. Ratio de cadence ~5,5 vs facteur ~4 :
correlation reelle. Mecanisme plausible : a 11,6/s le pont pousse chaque valeur INSTANTANEE du
FD6D (creux de coup de pédale inclus) ; la montre voit ce flux complet alors que le journal HB n'en
voit qu'un echantillon par 10 s - les pages 40-80 W de p= sont des instantanes, pas le profil du
flux. A 2/s le demo emet des valeurs continues douces, toujours enregistrees fidelement. Un vrai
capteur BP emet une valeur stable rafraichie lentement, jamais une valeur neuve a chaque trame.

Architecture decidee pour H8 (d'accord avec l'utilisateur, variante B amelioree) :
onCharacteristicChanged alimente un accumulateur {somme, compteur} sans array alloue ; le battement
radio reste double source (les robustesses PUMP GAP/salves/re-essais sont preservees) mais la page
de puissance ne consomme l'accumulateur qu'au-dela d'une fenetre de 1 s - entre les deux elle
rediffuse la derniere moyenne. Sortie reelle niveau 0 attendue : rapport ~1 si le probleme etait le
flux instantane (et le correctif de production est la), ~0,25 sinon. Ordre arrete : H7 (monte, teste
l'etat 0/0) puis H8.

## 25. Banc H7 jugé : l'état « assistance 0 / moteur 0 » est innocente — restent cadence, nature du flux et magnitude (2026-11-29, 14:23-14:25 UTC)

Monte H7 (md5 `FAE1AE5E…`, contrôle au journal `APP h7 demo=true bridge=true` unique, aucune
redémarrage pendant l'essai). Le démo rejouait le sinus connu avec le modèle à l'état production :
`mot=0 A=-` sur les 11 lignes HB (t=154 à 258 s de l'activité ; pompage mesuré 2,08/s).

`.FIT` `25236375963` (65 points cadencés, épix ; `25236380757` = hôte edge). Alignement par
cadence : décalage −190 s, **rapport cadence 0,99** (moyennes 81,6 vs 80,4), **rapport puissance
médian 1,08** (min 0,82 max 1,20, n=7 ; moyennes 185,6 vs 195,1 W). Les pages du journal
portaient la même chose (p= décodés : W=149-227, cohérents avec w=).

**Verdict** : la montre enregistre watt pour watt même quand les pages LEV déclarent assistance 0 /
moteur 0. L'hypothèse « état zéro » (§24) est écartée par son propre banc. Les différences
restantes entre bancs fidèles (2/s) et sorties atténuées (11,6/s) sont au nombre de trois,
désormais seules en lice :

1. la **cadence de pompage** : 11,6/s en réel (chaque notification BLE pousse une page) vs ~2/s en démo ;
2. la **nature du flux** : en réel nous poussons des instantanés bruités du pédalier (creux,
   0 éventuels en fin de course) ; en démo un sinus doux. Le journal ne voit qu'un échantillon
   par 10 s — le profil complet du flux, la montre le voit ;
3. la **magnitude** : 40-80 W réels vs 133-252 W de démo.

### Banc H8 : l'émission tenue à 1 s (d'accord utilisateur, section 24) — test des points 1 et 2, et correctif de production candidat

Architecture implémentée : la page de puissance n'émet plus l'instantané du modèle mais la moyenne
glissante déjà calculée par `EbikeData.setPower` (`powerW3s`, alimentée par RX1 comme par la démo),
** rafraîchie au plus une fois par seconde** (`EMIT_AVG_MS = 1000`) et tenue entre les rafraîchissements
— exactement ce que fait un vrai capteur BP : une valeur stable rafraîchie lentement, rediffusée
telle quelle. Le battement radio garde ses DEUX sources (robustesses PUMP GAP/salves/ré-essais
intactes) ; le compteur d'événements continue de progresser, seule la VALEUR est tenue. Le
marqueur périmé (gate) est préservé : fresh=false ⇒ plus de valeur tenue, page invalide.

Test : **sortie réelle au niveau 0**, comportement produit (`FORCE_DEMO=false`), même protocole
qu'H6. Si le problème venait du flux (points 1 et 2), le rapport remonte à ~1 et le lissage
devient le correctif de production. S'il reste ~0,25, il ne reste que la magnitude (point 3) —
banc indoor suivant : sinus descendant 40-80 W pour l'isoler sans le vélo.

Monte H8 : `167 644` octets, md5 `5BA89BF9C28DBF13D551C4416CE6FD68`, journal tronqué. Compil `-t -l 2` propres sur les
quatre appareils. Marque de contrôle attendue : `APP h8 demo=false bridge=true`.

## 26. Banc H8 jugé : l'émission tenue à 1 s ne change rien — et la loi qui unifie toute la campagne apparaît (2026-11-29, 14:45-14:48 UTC)

Monte H8 (md5 `5BA89BF9…`, contrôle `APP h8 demo=false bridge=true` propre). Sortie réelle niveau 0,
la page de puissance émet la moyenne glissante tenue 1 s.

### Trois faits nouveaux

1. **L'émission tenue est jugée sur ses propres valeurs** (journal rejoué avec w= recopié des octets
   p=, fichier v0.benchH8-emis.TXT) : corr **0,970**, rapport médian **0,22**, moyennes 61,3 W émis
   vs 11,7 W enregistrés. La montre reproduit la FORME de notre signal et l'atténue ~1/4,5. La
   cadence de pompage et la nature instantanée/bruitée du flux sont donc écartées à leur tour —
   la version tenue du même flux donne le même facteur que la version crue (H6 : 0,25).
2. **Le FD6D lui-même est un flux pulsé** : le journal montre `w=0 cad=0` avec `age=4` (la trame
   la plus fraîche dit zéro) alternant avec `w=300 cad=91`, rx1 ≈ 2/s. C'est une découverte sur le
   vélo : la puissance pédalier arrive par rafales. Notre affichage edge clignote donc 0-300 ; le
   moyenneur du modèle (§powerW3s) est le bon comportement pour l'écran.
3. **La loi unifiée** : en relisant tout le dossier contre cette lecture — H2 et campagnes D-G
   (constante TEST_WATTS=100 sur sorties réelles : médianes 24-29, jamais un point à ±2 W),
   H6 (0,25), H8 (0,22) : **tout essai vélo sous tension / BLE connecté a enregistré ~0,2-0,32×**.
   Tous les bancs où le BLE était absent (H3, H4, H5, H7 — démo, vélo hors tension, y compris en
   émettant des valeurs constantes connues) ont enregistré ~1,0×. La constante de 100 W élimine
   magnitude, contenu et cadence d'émission : le facteur ~1/4 ne dépend que d'une chose — **la
   connexion BLE du FD6D est active sur l'edge**. (Le coexistence ANT+/BLE sur la radio unique
   2,4 GHz de l'edge est le mécanisme physique candidat ; la perte de paques expliquerait une
   valeur tenue plus vieille, pas un facteur — il reste à comprendre, mais le déclencheur est désigné.)

### Banc H9 : confirmer le déclencheur BLE sans quitter l'intérieur

TEST_WATTS=200 (constante connue), comportement produit (démo off, BLE connecté), **vélo sur
pied d'atelier, pédalier tourné à la main ~2 min** cadence ~70-90). Pages = 200 W constants,
BLE actif par la traction du pédalier — seul H7 diffère par le vélo éteint.

| résultat | conclusion |
|---|---|
| ~40-60 W | déclencheur confirmé : la seule connexion BLE active divise par ~4. Correctifs candidats côté émission : réduire le nombre de caractéristiques souscrites (8 RX souscrites, 11,6 notifications/s mesurées), espacer/désactiver les pages inutiles, ou émettre le BP sur un canal/une période moins exposés — puis re-test |
| ~200 W | le BLE présent ne suffit pas ; il faudrait le cycle de pédalage réel (flux RX1 ~2/s) — banc suivant : pareil en pédalant fort 2 min |

Monte H9 : `-d edgeexplore` 167 644 octets, md5 `9C9C450A8A2A1774E7300B5A42203F0D`, journal tronqué. Marque de contrôle :
`APP h9 demo=false bridge=true`.

## 27. Banc H9 jugé : quand le vélo est sous tension, la montre n'enregistre PAS nos octets — un autre émetteur parle (2026-11-29, 16:49-16:53 UTC, intérieur)

Monte H9 (md5 `9C9C450A…`, contrôle `APP h9 demo=false bridge=true` propre, deux instances de
jurnal sans perte de session). Protocole : vélo sous tension sur pied d'atelier, appairé,
TEST_WATTS=200 — nos pages portaient **200 W constants dans les trois phases** (vérifié octet par
octet : `c8.00` sur chaque `p=`), cadence réelle émise (0, puis 38/55/54).

L'epix, lui :

- pédalier arrêté : puissance **incohérente** — 69, 0, 156, 1, 72, 169, 39, 1, 180, 199, 258…
  (jamais 200, jamais plat) ;
- pédalier tourné (~47 rpm) : puissance **stabilisée 30-58 W** — qui est la puissance RÉELLE de
  l'utilisateur sur le banc d'atelier, pas nos 200 W ;
- cadence : la nôtre (rapport 1,10, corr 0,98) — le canal vit, c'est la puissance qui ment.

**Aucune valeur enregistrée ne vient de nos pages.** La loi « BLE actif → 0,2× » se relit donc
autrement : ce n'est pas notre signal atténué, c'est **une autre source que la nôtre** que la
montre enregistre quand le vélo est sous tension. Et la campagne avait déjà vu cette trace sans la
nommer : avec les numéros par défaut 252/253, un « troisième émetteur » tenait rd = rf à 4,05/s
(§16, note de fabrique du choix 4661) ; H9 montre que sur 4661 aussi, `rd` s'envole dès que le
vélo est sous tension (405 pages BP, 625 LEV) — la borne `rd` mélange les ack de la montre et les
pages d'autrui, elle ne tranche pas. L'hypothèse qui explique TOUT (le 0,16-0,32 des sorties, le
0,22 de H8, le ~35 W honnête de l'atelier, le bruit de l'arrêt, et la fidélité parfaite de tous
les bancs vélo éteint) : **le système ANT+ propre du FD6D occupe la même identité (numéro 4661,
types 11 et 20) que la nôtre** ; la montre, qui voit deux maîtres sur le même triplet, enregistre
celui du vélo. Les 0,2-0,3× étaient la puissance réelle (pulsée, moyenne basse) mesurée par le
vélo lui-même, jamais nos watts.

### Banc H10 : juger la collision d'identité

Même monte, même TEST_WATTS=200, mais **numéro d'appareil 5101** (BP et LEV, identité commune
conservée — cf. le système natif 19847 de §16). Protocole identique à H9 : pied d'atelier, arrêt
~1 min, pédalier tourné ~2 min.

| résultat de l'epix | conclusion |
|---|---|
| ~200 W stables | collision prouvée : l'ANT+ du vélo tient 4661 comme nous. Le correctif de production est le numéro unique — et le problème de transmission n'en est plus un |
| toujours bruit/35 W | la collision d'identité est morte ; retour à la coexistence radio BLE/ANT comme coupable, attacke suivante : réduire les souscriptions BLE (8 caractéristiques notifiées, 4 utilisées) |

Monte H10 : `-d edgeexplore` 167 644 octets, md5 `9D846BFEDECB91AA2C683DC63202F217`, journal tronqué. Marque de contrôle :
`APP h10 demo=false bridge=true`. Sur l'epix, deux appareils e-bike peuvent apparaître (le nôtre
5101, celui du vélo) — le noter si l'écran de jauge le montre.

## 28. Banc H10 jugé : le vélo émet son PROPRE ANT+ Bicycle Power — la montre enregistre le vélo depuis le début (2026-11-29, 17:16-17:19 UTC, intérieur)

Monte H10 (md5 `9D846BFE…`, numéro 5101, TEST_WATTS=200, contrôle `APP h10 demo=false bridge=true`).
Protocole : pied d'atelier, vélo sous tension, epix d'abord seul (recherche : RIEN de visible), puis
edge allumé, recherche epix : « 2 capteurs visibles et appairés ». L'utilisateur note le même
comportement qu'H9.

### La preuve, dans l'ordre des horloges

Le .FIT de l'epix (`25238224730`) commence à 17:16:15 (heure montre). Notre champ ne démarre que vers
17:17:2x (journal, 1 redémarrage ; premier `HB t=8` aligné +~70 s). Pourtant :

- **dès 17:16:15** — avant même que notre canal BP existe — les enregistrements portent déjà
  `power` + `cadence=0` + `ebike_battery_level` : 216, 233, 71, 337, 1, 149, 101, 90, 207, 186… ;
- la table `device_info` de l'activité ouvre une entrée BicyclePower **sans produit ni numéro de
  série**, `source=antplus`, `ant_device_number=2` (@0x0ae7, device_index 3, créée à 17:16:15) ;
- notre 5101 n'apparaît dans cette table qu'à 17:16:21 (canal ouvert) — et nos pages portaient
  `c8.00` (200 W constants) vérifiés octet par octet pendant tout l'essai.

Donc **les watts enregistrés pendant qu'aucune de nos pages n'était dans les ondes viennent d'un
second émetteur Bicycle Power : le vélo lui-même**. La recherche capteurs avant l'activité n'avait
rien trouvé : l'ANT+ du FD6D ne s'allume que quand le vélo est sous tension ET déjà appairé en BLE
(le bord l'a ré-accaparé à l'allumage, ~17:16:1x). Sigma/maxon le documente : le système est
« BLE **et** ANT+ LEV » — l'ANT+ Bicycle Power (numéro 2) est émis en plus du BLE FD6D.

Le fichier H9, lui, ne déclarait qu'un seul émetteur type 11 — une ambiguïté assumée ici : soit la
montre a fusionné les deux flux type 11 dans une seule entrée (nous en numéro 4661, le vélo sous le
sien), soit le vélo était muet en ANT+ ce jour-là. Cette zone grise ne touche pas la preuve de H10 :
des watts enregistrés avant notre première page, c'est mécanique.

### Ce que cela relit — toute la campagne

| observation ancienne | relecture |
|---|---|
| D–G, H2, H6, H8 : 0,16-0,32× sur sorties réelles, même avec TEST_WATTS=100 constant | la montre enregistrait la puissance MESURÉE PAR LE VÉLO (pulsée, moyenne basse), jamais nos octets |
| H9 : ~35 W stables en pédalant, bruit (1-337) à l'arrêt | idem : le bruit à l'arrêt, ce sont les pages du vélo telles que la montre les parseme ; les 35 W, votre puissance réelle au pied d'atelier |
| H3-H5, H7 : fidélité ~1,0 en démo vélo éteint | le seul moment où le seul émetteur type 11 était NOUS — notre encodage est donc bon, validé |
| « 2 capteurs appairés » aux recherches | au moins l'un des deux est le vélo (type 11 et type 20 lui aussi), pas nous |

La « loi BLE » du §26 était un artifact de corrélation : ce n'est pas la présence BLE qui atténuait,
c'est la présence de l'émission ANT+ du vélo, qui n'existe que quand le vélo est sous tension/appairé.
La collision d'identité (4661) est MORTE — le vélo tient le numéro 2, pas le nôtre. La coexistence
radio BLE/ANT n'est plus coupable de rien : le flux de nos pages est intégralement reçu (le .FIT
déclare nos 4 entrées, la cadence enregistrée colle à la nôtre, corr 0,995 — mais la cadence du
vélo est la même source FD6D, ce n'est pas une preuve d'enregistrement de nos octets).

### Ce qui reste à décider (produit)

Le pont n'a jamais été jugé EN USAGE sur un vélo sous tension : la montre a toujours préféré
l'émetteur du vélo. Deux questions ouvertes, une seule jugée par banc :
1. la montre choisit-elle le premier découvert, l'appairé, ou tout premier émetteur type 11 reçu ?
2. notre LEV 5101 a-t-il déjà été utilisé (le `ebike_battery_level` des sessions où nous étions seuls
   à l'émettre, vendredi 17:1x, venait-il de nous ?) — secondaire.

### Banc H11 : rendre le vélo muet en ANT+, sans rien re-monter

Monte inchangée (5101, TEST_WATTS=200). Protocole, sur l'epix EN COURS d'activité :
1. démarrer l'activité e-bike, pédalier tourné ~1 min (comportement attendu : encore ~35 W = le vélo) ;
2. pendant l'activité, Settings → Capteurs : supprimer l'entrée Bicycle Power qui n'est PAS le nôtre
   (le doublon — après H10 il y a forcément deux « puissance vélo » appairés, noter leurs noms) ;
3. pédaler encore ~2 min.

| résultat | conclusion |
|---|---|
| ~200 W après suppression | le pont fonctionne, l'unique défaut était l'émetteur du vélo qui court-circuite. Correctif produit = guidance (désactiver/oublier le capteur du vélo) + possiblement documenter le numéro 2 du FD6D |
| toujours ~35 W/bruit | la montre n'enregistre toujours pas, même quand nous sommes le seul capteur appairé — retour à la coexistence radio, attaque souscriptions BLE |

Journal de la monte en place : md5 `9D846BFEDECB91AA2C683DC63202F217`, marque `APP h10` (inchangée,
aucun portage nécessaire).

### §28 RECTIFIÉ le jour même — conclusion retirée sur correction de l'utilisateur

Trois faits que j'aurais dû connaître et que le fichier confirme rétrospectivement :

1. le champ MGU Dash tourne dès l'allumage de l'edge, sans lien avec une activité — l'enregistrement
   .FIT de l'edge et le journal décalent pour cette raison ;
2. l'epix cherche et connecte les capteurs en permanence ; à 17:16:15 notre canal était ouvert et
   émettait ses 200 W depuis déjà ~1 min (le `TRY dn=5101` l'atteste) ;
3. **l'entrée « anonyme » de la table device_info, c'est NOUS** : elle porte `device_index=3`, le même
   index que l'entrée 5101 qui la remplace 6 s plus tard. La montre déclare le canal dès qu'elle le
   reconnaît, puis le complète à réception de notre page produit — nos pages 0x50/0x51 ne tournent que
   tous les 121 trames (~1 min), d'où le trou. Le fichier H9 montre le même motif (produit connu à
   16:49:25, série 4661 complétée à 16:50:38). Aucun second émetteur nulle part.

Retirées donc : l'émission ANT+ propre du FD6D, la preuve des watts « avant nos pages », la relecture
de toute la campagne. Rétablie : la loi du §26 (avec BLE actif → la puissance enregistrée n'est pas
la nôtre ; sans BLE → fidélité ~1,0), qui reste le fait central.

## 29. H10, lecture correcte : la montre reçoit nos pages mais n'y prend pas la puissance

H10 reste acquis tel quel : identité unique (5101), comportement inchangé → collision d'identité morte,
définitivement.

Ce que le couple journal + .FIT montre, sans hypothèse :

- nos pages étaient reçues INTACTES pendant tout l'essai : la cadence enregistrée colle à la nôtre
  (corr 0,995, jusque dans le flux pulsé), notre LEV est déclaré et son `ebike_battery_level` coule
  dans les enregistrements — une perte radio (coexistence) ne peut pas expliquer la puissance, elle
  aurait abîmé la cadence aussi ;
- et pourtant le champ `power` de la montre n'est jamais nos octets : à l'arrêt, du bruit (1, 98,
  149, 200, 337…) là où chaque page portait `c8.00` ; en pédalant, ~35 W là où chaque page portait
  200 ;
- dans les bancs vélo éteint, le même champ `power` reproduisait nos octets au point près.

Donc, sur un vélo sous tension, la montre LIT nos pages et ne prend pas notre puissance : le champ
`power` d'une activité e-bike vient d'ailleurs. Ce qui distingue les deux contextes du point de vue de
la montre n'est pas la radio, c'est la richesse de l'état e-bike : avec le vélo vivant, nos pages LEV
portent batterie, vitesse et odomètre réels ; dans les bancs, notre LEV était statique et vide — et
c'est exactement là que la montre retombait sur notre 0x10. Une activité « vélo » ordinaire, elle,
devrait lire le profil Bicycle Power sans modèle e-bike.

### Banc H11 : juger la chaîne de puissance de la montre, sans rien re-monter

Monte inchangée (5101, TEST_WATTS=200). Un seul passage, deux activités sur l'epix, même banc :

1. activité **cyclisme classique** (pas e-bike), capteurs comme actuellement : ~1 min sans toucher le
   pédalier, ~2 min en le tournant ;
2. STOP, puis activité **e-bike** en oubliant au préalable notre capteur **LEV** de l'epix (ne garder
   que le capteur de puissance 5101) : mêmes 3 min.

| observation | conclusion |
|---|---|
| ~200 W dans l'activité ordinaire | la réception et notre page 0x10 sont sains en usage vélo ; c'est le modèle e-bike de la montre qui dérive le `power` d'autre chose. Piste produit : ne pas émettre de LEV (ou l'appairage à éviter), ou documenter l'activité ordinaire comme mode d'emploi |
| bruit/35 W aussi en ordinaire | la chaîne Bicycle Power elle-même n'est lue que quand le vélo est éteint — hypothèse à reprendre de zéro, attaques : pages LEV réduites au strict minimum, souscriptions BLE à 4 |
| e-bike sans LEV : ~200 W | la richesse LEV est bien le déclencheur du recalcul ; correctif produit = émettre un LEV minimal ou guider l'appairage |

Rien à changer au code pour ce banc ; la monte en place (md5 `9D846BFE…`, marque `APP h10`) suffit.

## 30. L'objection de l'utilisateur ferme la boucle : la démo n'a jamais été discriminante (2026-11-29)

« Ça n'explique pas pourquoi l'epix enregistre correctement quand l'edge est en démo. » Vérifié, et
l'objection est juste sur deux terrains :

1. le .FIT de H7 (fidèle) porte `ebike_battery_level` et `ebike_travel_range` comme celui de H10 :
   la montre était en contexte e-bike dans les deux cas — la présence du LEV n'est donc pas ce qui
   distingue les bancs (l'hypothèse « LEV riche » du §29 est morte) ;
2. `DemoManager.mc:34` : `power = 80 + vitesse × 6,5 ± 25` — le mode démo FABRIQUE ses watts depuis
   sa vitesse simulée. Une montre qui dériverait la puissance depuis l'état e-bike reproduirait donc
   exactement la courbe émise : la fidélité ~1,0 des bancs démo n'a jamais prouvé la lecture de notre
   champ de puissance. Elle était une coïncidence de construction.

Relue ainsi, la campagne est cohérente SANS capteur fantôme : H8 corr 0,97 car en sortie réelle la
vitesse suit la puissance (dérivée depuis la vitesse, même forme, facteur du modèle interne 0,2) ;
les 100 W constants de D-G n'apparaissent jamais car le champ 0x10 n'entre pas dans ce calcul ; H10
~35 W en pédalant = l'estimation depuis la vitesse de la roue sur le pied d'atelier ; le bruit à
l'arrêt = entrées nulles au démarrage d'activité. Ce qui RESTRE la loi « BLE présent → 0,2× » sans
la contredire : dans les bancs démo, la dérive interne de la montre suivait notre vitesse simulée
et imitait nos watts.

### Banc H11 (monté) : démo remontée + 200 W constants — trancher intérieur, sans vélo

FORCE_DEMO=true + TEST_WATTS=200 : pages BP à 200 W CONSTANTS qui contredisent la vitesse simulée
de la démo (3-45 km/h), LEV et cadence de la démo. -d edgeexplore 167 644 octets,
md5 `02D7994D47C980DE5F467AD0D7EBAD38`, marque `APP h11 demo=true bridge=true`, journal tronqué.
Edge seul suffit (vélo éteint bienvenu), activité e-bike sur l'epix ~3 min.

| enregistre | conclusion |
|---|---|
| courbe 100-370 W qui suit la vitesse simulée, jamais 200 | l'activité e-bike de la montre DERIVE la puissance et ne lit jamais le champ instantané : la chaîne de réception n'a jamais été en cause, le produit se conçoit autour de ce fait (profil classique + notre capteur de puissance, ou émettre ce que le profil e-bike sait lire) |
| 200 W constants | elle lit bien notre champ ; retour total à la loi BLE, attaque : souscriptions BLE réduites |

## 31. Banc H11 jugé : la montre LIT notre champ de puissance. Le seul facteur restant est le BLE actif (2026-11-29, 18:03-19:04 UTC)

Monte H11 (md5 `02D7994D…`, marque `APP h11 demo=true bridge=true`). Démo + TEST_WATTS=200 : pages
BP à 200 W constants contredisant la vitesse simulée de la démo. Résultat .FIT (`25238604572`,
contrôlé) : `power` = **200 plat** (une trame transitoire à 231 au démarrage), cadence = celle de la
démo, odomètre de la démo. Donc l'activité e-bike de l'epix LIT bien le champ instantané de notre
0x10 — la « dérivation » est morte, et avec elle ma relecture du §30 : la fidélité des démo n'était
pas un artefact, c'était une vraie lecture.

Deux facteurs suspects vérifiés et écartés au passage :

- **mode de marche (travel mode)** : la démo cycling `assistMode = 1..4` ne sort jamais sur l'air —
  `AntBridge.mc:417` calcule le mode des pages LEV depuis `assistPercent` (jamais calculé), donc
  TOUS nos bancs, démo comme réels, déclarent « assist off ». Le mode ne distingue rien. A corriger
  un jour pour la véracité du LEV (le candidat RX2[9] du §24), pas pour la réception ;
- **contenu des valeurs** : il reste suspect, mais indissociable du BLE dans les bancs posés.

Le fait unifiant exact est donc : **mêmes canaux, même profil, mêmes pages structurales, valeurs
lues fidèlement SANS flux BLE (H11), ignorées AVEC (H2, D-G, H6, H8, H9, H10)**. La réception
antenne est prouvue bonne (cadence exacte même avec BLE, §29) ; c'est la charge radio BLE du bord
qui doit être jugée seule.

### Banc H12 (monté) : H11 + charge BLE seule

DÉMO ON (modèle = simulation, pages identiques à H11 octet pour octet) MAIS connexion BLE FD6D
active et notifications souscrites : le flux arrivant est ÉCARTÉ du modèle (garde dans
`BleManager.onCharacteristicChanged`), seule la charge radio change par rapport à H11. Marque de
contrôle : `APP h12 demo=true bridge=true` dans le journal + lignes `BLEK n=` (une toutes les 64
notifications vues et écartées) prouvant que le flux circule sans toucher les pages. -d edgeexplore
168 588 octets, md5 `1762565C545BBC56BE2AD8F77CF35495`, journal tronqué.

Protocole : vélo SUR TENSION et appairé (pour que le BLE se connecte et notifie), pied d'atelier,
pédalier non tourné suffit ; edge seul ; activité e-bike epix ~3 min.

| résultat | conclusion |
|---|---|
| 200 W constants malgré le flux BLE qui défile | la charge radio est innocente — la cause est dans les VALEURS émises quand le vélo est vivant (dérive du contenu de nos pages, ou effet FD6D sur l'émission). Banc suivant : bissection champ par champ depuis la démo vers le contenu réel |
| bruit/absence comme H10 | le flux BLE actif est la cause — correctif attaqué : réduire les souscriptions (8 caractéristiques notifiées, 4 utilisées) et mesurer |

## 32. Banc H12 jugé INVALIDE mais suggestif ; banc H12b repensé pour être vérifiable (2026-11-30, 07:50-07:52 heure montre)

Monte H12 (md5 `1762565C…`). Résultat brut : l'epix enregistre une puissance aléatoire
(`25242420888`, 154 points, p=57-255 sans rapport avec nos 200 constants) — mais la CADENCE et
l'odomètre enregistrés sont bien les nôtres (73-90 simulés, distance qui débite), donc le pont
émettait et le lien vivait.

Le banc échoue pourtant à prouver sa propre condition : le journal ne pesait plus que 459 o (le
device fait tourner son .TXT à ~5 ko), AUCUNE ligne `BLEK` ne subsiste (le flux de notifications
que la garde écarte n'a pas été observé pendant la fenêtre survivante), et les compteurs du pont
étaient figés sur les deux derniers HB (`sent=793`, `rf=983` constants sur 28 s) — signe du
screen-off de l'edge (le pompage dessin ne tourne écran allumé, cf. en-tête AntBridge §19) après
l'activité. Impossible d'affirmer que le FD6D était connecté et notifiant : « BLE UP » a pu être
emporté par la rotation. La seule certitude radio du banc : le SCAN BLE était actif dès le
démarrage du champ — ce qui suffit à soupçonner le scan seul d'être en cause. Le banc refait.

Ce que H12a laisse malgré tout : avec du BLE en activité (au moins le scan) et nos pages pourtant
reçues (cadence live exacte), la puissance enregistrée redevient du bruit — la signature H10
revient sans le vélo. Le banc refait.

### Banc H12b (monté) : la même chose, avec la chaîne de contrôle complète dans le journal

Correctifs de jugement, pas d'hypothèse : HB portés à 20 s (`HB_MS=20000`) pour que 2,5 min tiennent
dans les 5 ko ; marque `BLE SCAN on` au départ du scan ; `BLEK n=` tous les 32 paquets vus-écartés
(un toutes les ~3 s si le flux vit) — la séquence `BLE SCAN on` → `BLE UP` → `BLEK` rend le banc
vérifiable même après rotation. -d edgeexplore 168 700 octets, md5 `00646838DC5056972D9FE2922DF5956E`,
journal tronqué, marque attendue `APP h12 demo=true bridge=true`.

Protocole plus strict :
1. vélo sous tension et appairé, POSÉ, pédalier non tourné (le flux FD6D doit notifier quand même) ;
2. edge : écran allumé et VEILLE COUPÉE (réglage veille au max, ou appui sur le bouton à mi-test) —
   le pompage dessin s'arrête écran éteint et le banc se juge invalide à nouveau ;
3. activité e-bike epix : 2 minutes chrono, pas plus (le journal doit survivre intact).

| le journal montre | l'epix enregistre | conclusion |
|---|---|---|
| `BLE UP` + `BLEK` qui défile | 200 W constants | le BLE connecté+notifiant est INNOCENT — H12a était un artefact (scan sans connexion ? sommeil de l'edge ?) et la piste BLE se referme |
| `BLE UP` + `BLEK` qui défile | bruit comme H10 | la charge BLE (connexion+notifications) est ÉTABLIE avec contrôle — correctif attaqué en production : souscrire moins (4 caractéristiques utiles sur 8), espacer, ou négocier l'intervalle de connexion BLE |
| pas de `BLE UP` | (recommencer) | le vélo ne s'est pas connecté — invalide |

## 33. Banc H13 (monté) : souscription réduite à 4 caractéristiques sur 8, chemin produit (2026-11-30)

Décision de l'utilisateur : H12a a beau avoir son journal perdu, SON .FIT epix est une donnée valide —
bruit de puissance pendant que nos pages arrivaient (cadence/odomètre enregistrés en direct) et que le
scan BLE tournait. On attaque donc directement le correctif candidat plutôt que de re-confirmer le
déclencheur.

Modification : `_enableFd6dNotifications` ne souscrit plus que RX1 (Live Ride), RX2 (Motor), RX3
(Battery), RX7 (Assist) — les quatre que le décodeur lit. Le profil déclare toujours 1..8 + 0B/0E
(GATT local, sans coût radio) ; ce qui change est le nombre de CCCD écrits et le flux notifié
(mesuré ~11,6/s en campagne, réparti sur 8 caractéristiques). Marqueurs de scan conservés
(« BLE SCAN on ») ; en chemin produit le flux est appliqué au modèle normalement.

H13 = produit (FORCE_DEMO=false, vélo réel niveau 0) + TEST_WATTS=200 + numéro 5101.
-d edgeexplore 168 860 octets, md5 `A9E4E64892B164F4CF3103EFB409B23D`, marque `APP h13
demo=false bridge=true`, journal tronqué, HB à 20 s pour que 3 minutes tiennent intactes dans les 5 ko.

Protocole comme H9/H10 : pied d'atelier, vélo sous tension appairé ; ~1 min sans toucher, ~2 min
pédalier tourné ; edge éveillé (veille coupée ou appui à mi-test) ; activité e-bike epix ≤ 3 min.

| résultat | conclusion |
|---|---|
| ~200 W stables pendant le pédalage | la charge des notifications était le déclencheur — la réduction à 4 part en production, puis re-étalonnage complet en sortie réelle (le 0,2× doit disparaître) |
| toujours bruit/35 W | la souscription est innocente. Prochaines attaques, par coût radio croissant : négociation de l'intervalle de connexion BLE, puis période de nos canaux ANT, puis le scan (H12a montre qu'un scan seul coïncide déjà avec le bruit) |

## 34. Banc H13 jugé NÉGATIF : le nombre de souscriptions est innocent ; le déclencheur se resserre sur la CONNEXION ouverte (2026-11-30, 13:01:54-13:03:24 heure montre)

Monté H13 (md5 `A9E4E648…`) : produit, souscription réduite à 4 caractéristiques (RX1/2/3/7).
Journal intact (1 838 o, 8 HB à 20 s), .FIT `25244963215` (91 points à 1 Hz).

Le banc est propre de bout en bout : `APP h13 demo=false bridge=true`, `BLE UP`, flux réel
(rx1 1→30→62→75, `age=2` en fin de course), pages `c8.00`=200 constants sur les 8 HB, cumJ
cohérent, débit d'émission normal (3,2-4 Hz, aucun échec d'envoi), et le .FIT ne contient
**qu'un seul BP et un seul LEV — les nôtres** (fitidx complet : idx=3/4 produit 21553 ; rien d'autre,
pas de relais Edge). La cadence enregistrée est bien la nôtre relayée du FD6D : deux paliers
54-76 et 59-71 à 13:02:41-51 et 13:03:07-14, exactement les deux passages de pédalier annoncés.

Verdict : **la puissance enregistrée est encore du bruit** (2-246, moyenne 105 ; ~40-100 pendant les
paliers de cadence). 4 ou 8 souscriptions : même résultat. **Le nombre de notifications n'est pas
le déclencheur.**

### Ce que H13 apporte de neuf — l'alignement journal↔.FIT est cette fois possible

En calant les horloges sur les deux paliers de cadence (.FIT 13:02:41 ↔ journal t≈95-113, d'où
.FIT 13:01:54 ↔ journal t≈8) :

- **13:01:54-56 : `p=200,200,200` exactement** — les trois premières secondes, avant que la connexion
  s'établisse (`BLE UP` précède le premier HB t=11, l'appairage aboutit à t≈0-10) : en chemin produit,
  sans lien BLE ouvert, nos octets sont lus à la virgule. C'est la loi H11 reproduite hors démo.
- **13:01:57 : le bruit démarre**, à la seconde près de l'ouverture du lien.
- **Le bruit persiste lien inactif** : de t=11 à t=92 le compteur rx1 reste à 1 et `age` monte à
  9 387 ms — aucune notification ne traverse pendant ~80 s — et le .FIT enregistre 53-246 pendant
  cette fenêtre. Une période 13:02:15-24 retompe près de nos 200 (192-222 six fois) sans trafic
  : le brouillage n'est pas du traffic, il fluctue.

Loi empirique mise à jour : **tant que le champ n'a aucun lien BLE ouvert, ses pages sont lues
fidèlement (H11 démo, H13 produit) ; dès qu'un lien BLE est ouvert sur l'edge — même inactif, même
zéro notification — le champ puissance du profil e-bike n'est plus nos octets, tandis que la
cadence traverse intacte.** Ce n'est plus la charge du flux : c'est l'état « connexion BLE ouverte »
lui-même (ou ce que l'edge fait de sa radio quand il tient un lien).

Défaut de contrôle relevé : la marque `BLE SCAN on` n'apparaît pas — `_ensureMode` a jugé le manager
partagé déjà actif (singleton survivant aux rechargements du champ, 3 lignes `APP`) et n'a pas appelé
`startScan()`. Sans conséquence sur le verdict (`BLE UP` + rx1 prouvent la chaîne), à corriger si
d'autres bancs doivent se juger par le scan.

### Ce qui reste à distinguer (deux tests, un variable chacun)

Le décor est le même pour la montre entre H11/H12a/H13 du côté de ce qu'elle reçoit ; la seule
différence est l'état radio de l'edge. Deux hypothèques survivent, séparables sans deviner :

- **A. Le profil e-bike de la montre** ne consomme pas le champ instantané 0x10 de la même façon
  quand quelque chose d'autre bouge (fusion avec le LEV ? rejet de cohérence ?). Test promis par
  l'utilisateur, sans recompiler : **même montage H13, activité en profil « cyclisme » classique**
  (qui lit le même message Bicycle Power). ~200 W en classique + bruit en e-bike ⇒ le coupable est
  le logiciel du profil e-bike, pas la radio — attaquer par les pages (0x0A/0x12 standard complets,
  LEV cohérent). Bruit dans les deux ⇒ radio/edge ; et comme le scan est éteint sitôt l'appairage
  réussi (BleManager:249), il ne reste que l'entretien du lien lui-même — hors de notre contrôle
  API, d'où le test B pour vérifier si un lien sans aucun trafic suffit vraiment.
- **B. Compléter l'échelle 8→4→0** : `FD6D_SUBSCRIBE=[]` (lien ouvert, zéro CCCD, zéro notification
  possible). Le H13 lien inactif le suggère déjà fortement ; à ne monter que si A n'a pas tranché.

## 35. Découverte majeure : la radio est innocente — le bruit dépend du PROFIL d'activité de la montre (2026-11-30, 15:32-15:35 heure montre)

Montage inchangé (H13, md5 `A9E4E648…`, 4 souscriptions), deux activités dans la même fenêtre,
champ edge continu (une seule session `APP…t=190`, journal intact 3 862 o). Le FD6D était connecté
(`BLE UP`, puis `age` 25→78 s : lien ouvert, zéro notification — vélo non pédalé), pages `c8.00`=200
sur tous les HB dont t=137/157/190 qui tombent dans la fenêtre du second test.

- **Test bis, profil « Cyclisme » classique** — .FIT `25246394924`, sport=2/0 (cycling/generic) :
  33 points, 11/33 dans 195-205, min 74 max 560, retour à 200/199 exact par intermittence. Bruit.
- **Test ter, profil « Vélo électrique »** — .FIT `25246395282`, sport=2/28 (**cycling/e_bike_fitness**) :
  51 points, **43/51 dans 195-205, 40 secondes consécutives à 200/199 exacts** ; seuls les 7
  premières secondes transitoires (356, 87, 1) puis plus rien. Cet enregistrement a lieu PENDANT le
  lien BLE ouvert, les mêmes pages, la même minute que le bruit du test bis.

L'utilisateur n'a pas créé ce profil « Vélo électrique » : il est apparu sur l'epix (vraisemblablement
ajouté par le firmware quand nos LEV/BP 5101 ont été vus — les device_info des .FIT montrent l'IDENTITÉ
5101 résolue dès 15:33:55, alors qu'elle était `id=None` aux sessions précédentes).

### Ce que ça établit — rétractation de la loi §34

À air, pages, canaux, profil ANT+ et état BLE identiques, seul le sous-type d'activité change le
résultat : `e_bike_fitness` (28) lit notre champ instantané 0x10 à la virgule ; `generic` (0) et
`e_bike_mountain` (47, tous les bancs jusque-là) le corrompent. **La radio/edge/BLE est hors de
cause — c'est le pipeline « puissance » du profil, côté montre, qui diffère.** La loi « lien BLE
ouvert ⇒ bruit » du §34 était une confusion : ce qui distinguait H11 (propre) de H10/H13 (bruit)
dans le même profil e_bike_mountain n'est pas le BLE — reste à comprendre (hypothèses : fusion
avec un estimateur quand la page LEV de vitesse n'est pas cohérente avec l'air — la démo H11 était
auto-cohérente, le chemin produit non ; les 560 W du test générique sentent bon un modèle de
puissance estimée). Ces mécanismes ne concernent plus le produit.

### Ce que ça change au produit

Le profil cible est **« Vélo électrique » (e_bike_fitness)** — pas celui des sorties réelles
jusqu'ici (e_bike_mountain). Le pont fait son travail : en e_bike_fitness, nos octets passent.
Le facteur 0,2× des sorties réelles doit être re-jugé avec ce profil. Prochain banc sans recompiler
(même montage H13) : **e_bike_fitness + pédalier tourné** — attendu : 200 W constants ET la cadence
réelle enregistrée (elle validait déjà le relais en e_bike_mountain/H10 ; la revalider sur le profil
cible). Si attendu : le dépouillement (TEST_WATTS=-1, etc.) part en sortie réelle avec ce profil.

### Addendum au §35 — le fichier de référence de l'utilisateur (19169341580) change la portée du résultat

.FIT d'une sortie réelle où « le capteur de puissance d'un ancien vélo s'enregistrait correctement » :
session **sport=2/47 (e_bike_mountain) — le même profil que TOUS nos bancs**. Le capteur qui marchait :
paire BicyclePower + LEV **partageant le numéro 19847**, product=2 (étiquette générique FIT
« garmin_fr405_antfs » — appareil qui ne publie pas son produit), fw=240 ; power moyen 60 W, max 483,
cadence 61/142 — données vraies plausibles. (Un device_type 121 « kinetic », home trainer, sans rapport.)

Donc e_bike_mountain n'est PAS cassé en soi : il enregistre parfaitement la charge d'un vrai émetteur
ANT+ — et cet émetteur de référence avait exactement notre architecture (même numéro partagé BP+LEV,
comme notre 5101 ; vraisemblable donc qu'il s'agissait d'un hub e-bike type FD6D émettant en ANT+
direct vers la montre). La variable qui départage n'est pas le profil seul, c'est **profil × contenu
émis** : e_bike_mountain accepte le jeu de pages complet d'un vrai compteur de puissance (0x01 config,
0x0A couple étendu/vitesse, 0x12 efficacité de couple, compteurs d'événements au coup de pédale, LEV
de vitesse cohérent) et rejette notre jeu minimal 0x10+0x51 ; e_bike_fitness accepte notre jeu minimal
à la virgule. Le §34 rétracté le reste (radio innocente : bis/ter à la même minute le prouve), mais
la correction du produit a désormais deux branches : cibler e_bike_fitness (documenté), OU compléter
les pages du pont pour imiter un compteur de puissance standard et réparer aussi e_bike_mountain.

## 36. Banc H14 jugé : e_bike_fitness + FLUX = bruit aussi. La variable qui reste est le flux FD6D lui-même, pas le profil (2026-11-30, 16:44-16:46 heure montre)

Même montage (H13, md5 `A9E4E648…`). Le .FIT unique `25247009804` porte plusieurs sessions
(7 re-enregistrations de nos canaux) sous **sport=2/28 e_bike_fitness** : cadence réelle enregistrée
(moy 66, max 92 — relais parfait), puissance bruit (moy 97 ; 41-80 pendant les paliers de pédalier,
jusqu'à 232 aux arrêts). Journal rollové, ne subsiste que la fin (rx1 31→134, flux actif, pages
`c8.00`). Le test est donc CONCLUANT : **le bon profil ne sauve pas la puissance quand le flux FD6D
circule.**

Le propre du « ter » d'hier s'explique rétrospectivement : c'était le seul test 28 SANS AUCUNE
notification (le lien était ouvert, `age` montait de 1,3 s à 78 s — zéro trame ; les pages portaient
le marqueur invalide `ff` dès que le modèle était périmé). Les 200 intermittents d'H14 (16:45:04-24,
16:45:39 — exactement 200) tombent eux aussi dans les fenêtres SANS FLUX. Le octet cadence des pages
du journal le confirme : `00` = modèle frais (flux vivant, zéros récents) ⇒ bruit ; `ff` = périmé ⇒
propre.

### La loi, sous sa forme la plus simple — toutes les données, un seul contradicteur

| Flux de notifications FD6D→edge | Profil 47 | Profil 28 | Profil 0 |
|---|---|---|---|
| aucun (pas de BLE du tout, H11 ; lien ouvert inactif, ter) | **propre** | **propre** | — |
| présent (pédalage, ou modèles frais quelconques) | bruit | **bruit (H14)** | bruit |

Le nombre de souscriptions (H13), le contenu des pages (H12), l'état du lien sans trafic (ter) sont
tous innocentés tour à tour ; ce qui reste est le trafic lui-même. L'unique contradicteur est H12a
(pages démo riches + scan certain, connexion non prouvée au moment où le bruit démarre — mais dont le
.FIT est valable) : si le lien n'était pas ouvert chez H12a, la ligne « bruit sans flux » existe et
le scan retombe dans le lot ; s'il l'était, il faudra l'admettre comme exception.

### Ce que les deux lectures restantes ont de différent — et c'est la sortie réelle qui tranche

1. **Interférence radio du flux** (coexistence BLE/ANT sur l'edge, indifférente à la cohérence) :
   alors en sortie réelle — où le flux est continu — la puissance restera fausse, et le 0,2× des
   sorties est ce même effet. Attaques possibles ensuite : réduire le flux à sa plus simple expression
   (souscrire RX1 seul), espacer, ou changer d'architecture de réception.
2. **Contrôle de plausibilité de la montre** (elle ne croit pas 200 W à l'arrêt, 0 km/h, et remplace
   par son estimateur GPS — les 40-180 W bruités sont l'allure d'un estimateur à l'arrêt ; H11 propre
   car les pages démo étaient cohérentes vitesse+puissance ; Kenevo propre car tout était vrai) :
   alors en sortie réelle — données réelles cohérentes — la puissance sera ENFIN juste, et le produit
   fonctionne tel quel.

Le banc ne peut plus départager à bon marché : les deux lectures prédisent des résultats opposés
seulement dans un cas, la sortie réelle. **Test décisif, sans recompiler, montage actuel en place :**
sortie réelle 5-10 minutes, profil « Vélo électrique », avec TEST_WATTS=200 toujours actif. Si le
.FIT enregistre du 200 constant pendant le roulage → lecture 2, produit conforme, dépouillement et
publication. Si c'est du bruit mêlé → lecture 1, et l'attaque devient la réduction du flux ( banc H15
: souscrire RX1 seul, 4→1).

## 37. « Longue sortie » jugée : la plausibilité est morte, le flux tue nos watts même en sortie réelle — et la découverte du MGU Dash de production sur l'epix change le coupable probable (2026-12-01, 10:06-10:18 heure montre)

Montage H13 inchangé (md5 `A9E4E648…`, TEST_WATTS=200), profil « Vélo électrique » (2/28),
.FIT `25254396861` (695 points, une seule paire d'émetteurs : la nôtre). L'utilisateur a dû
éteindre/rallumer le FD6D pendant la sortie (instabilité de connexion — voir la découverte plus bas).
Segments (détection automatique des paliers 195-205) :

- 10:06:35-10:07:01, FD6D allumé : bruit (méd 47).
- **10:07:02-10:08:43, FD6D ÉTEINT : 199/200 exacts** pendant ~100 s (modèle edge périmé, pages au
  marqueur invalide — la montre lit nos octets à la virgule quand rien ne circule en BLE).
- **10:08:44-10:18:05, FD6D RALLUMÉ, vraie sortie : puissance bruit (méd 31, max 286) pendant que
  la cadence réelle est enregistrée (méd 79, max 116)** — 562 points.
- 10:18:06-09 : 200 exacts (flux arrêté).

### Verdict 1 — la lecture « contrôle de plausibilité » (§36) est morte

En sortie réelle, avec données réellement cohérentes (vélo qui roule, cadence 79 rpm, nos pages
200 W), le profil e_bike_fitness rejette quand même nos watts et enregistre un estimateur (31 W
médian — allure d'estimation GPS). Le §36 avait prédit l'inverse pour cette lecture ; elle ne survit
pas. La lecture « radio » (l'activité BLE autour du flux corrompt le champ puissance côté montre)
reste seule debout. Le Kenevo continue de montrer la voie : mêmes canaux, même profil, pas de BLE
partout ailleurs → puissance exacte.

### Découverte de l'utilisateur — et son poids

En fin de sortie, l'utilisateur a trouvé que **le profil « Vélo électrique » de l'epix contenait un
champ MGU Dash de PRODUCTION activé**. Conséquences :

1. La montre, via ce champ, se connecte elle-même au FD6D en BLE. **Pendant toute la campagne, deux
   maîtres (edge et epix) se sont disputés le FD6D** — ça explique l'instabilité de connexion
   rapportée, et ça rétro-active sur les bancs : « ter » propre = l'edge n'avait PAS la connexion
   (c'est l'epix qui l'avait ; d'où age immense sur le journal edge et pages invalides). Les
   fenêtres « lien ouvert sans traffic » que nous jugions innocentes étaient peut-être des fenêtres
   « edge déconnecté, montre connectée ».
2. Le coupable radio se déplace : ce n'est plus forcément le BLE de l'edge (le flux FD6D→edge),
   c'est peut-être **le BLE de la MONTRE (flux FD6D→epix, invisible comme capteur car c'est
   l'application de champ, pas un appairage capteur)**. Un flux BLE reçu par la montre elle-même
   pendant qu'elle consomme nos octets ANT+ — l'interférence serait locale à la montre, ce qui
   collerait mieux avec l'intégrité de la cadence (nos trames ANT+ arrivent intactes, c'est le
   pipeline de la montre qui serait dérangé par sa propre activité BLE).

### Prochain test, un variable, décisif (H16)

1. Retirer le champ MGU Dash des dispositions de TOUS les profils testés (l'utilisateur doit dire
   dans lesquels il était : « Vélo électrique », et « e-bike » anglais ? « Cyclisme » ? — cela
   rétro-active sur toute la validité des bancs passés) ; vérifier qu'aucun appareil FD6D n'est
   appairé côté montre.
2. Refaire la même mini-sortie (5-10 min) avec le montage actuel (TEST 200) :

| Résultat | Conclusion |
|---|---|
| 200 constants pendant le roulage, FD6D allumé connecté à l'edge | **tout le bruit de la campagne venait du BLE montre↔FD6D**. Règle d'architecture produit : un seul maître — l'edge. Dépouillement, sortie réelle, publication. |
| toujours bruit | le flux FD6D→edge suffit à corrompre (interférence dans l'air de la montre ou coexistence edge). Attaque : H15 (souscrire RX1 seul), puis périodes/débits. |

## 38. Retour d'inventaire : ce que la loi « flux » a de commun avec tous les cas, et ce que les specs disent de nos octets (2026-12-01)

Correction d'abord : le champ MGU Dash de production a été retiré des profils de test dès le début de
la campagne ; il n'était PAS actif sur les bancs 47/0. La suspicion « BLE côté montre » du §37 ne
tient pas (les benchs les plus bruités n'avaient aucun BLE montre). Elle est rétractée. Ce que la
découverte explique vraiment : le profil NEUF « Vélo électrique » créé par le firmware a hérité d'une
disposition avec le champ de prod — d'où le conflit de maître sur ce seul profil, le « ter » propre
(edge déconnecté sans qu'on le sache) et l'instabilité de la longue sortie.

### Rétractation de la plausibilité, loi unifiée candidate

La longue sortie tue la lecture « contrôle de plausibilité » (§36, lecture 2) : en vraie sortie,
données réelles cohérentes, nos 200 W ont été rejetés. En réécrivant tous les cas selon DEUX
variables — le débit d'émission du pont est-il RÉGULIER, et le flux BLE edge est-il actif — on obtient
une table sans exception :

| Débit d'émission de nos pages | Flux BLE edge | Cas | Verdict montre |
|---|---|---|---|
| régulier (pompage dessin seul) | non | H11, FD6D éteint de la longue sortie | **propre** |
| régulier | oui, lien ouvert SANS trames | ter (en fait edge déconnecté — sans importance) | **propre** |
| **irrégulier (le flux pompe le pont en rafales)** | oui | H12, H13, H14, longue sortie FD6D allumé, 0,2× des sorties D-G | **bruit** |

Le déclencheur candidat n'est plus « le BLE » en général mais **l'irrégularité du débit de nos pages,
toujours induite par le pompage à l'arrivée des trames BLE**. H12 en était l'indice décisif que la
plausibilité ne pouvait pas expliquer : pages démo riches, flux non appliqué au modèle — mais rafales
d'émission, et bruit.

### Ce que les textes apportent (vérifié dans le profil ANT+ Bicycle Power 5.1 et le forum développeur)

1. Un capteur à couple émet un **différentiel de couple cumulé** (unités 1/32 N·m·rad) et un
   **compteur d'événements de rotation** (par tour de pédalier) ; les formules 5-8 du profil calculent
   la puissance moyenne à partir de ces deux champs et de la période, pas du champ instantané.
2. La validation de ces champs cumulés se déclare par la page 18 (Advanced Capabilities) — que le pont
   n'émet pas ; le profil recommande aussi cette page pour la négociation de période de canal 4/8 Hz.
3. Nos octets : [1] = compteur incrémenté PAR PAGE (masqué 0x7F), [4-5] = « joules » intégrés en
   temps réel, [6-7] = watts bruts (l'adaptation power-only que la montre lit quand elle veut bien).
   Cette adaptation n'est auto-cohérente QUE si le débit de pages est constant : à débit irrégulier,
   l'énergie par événement et les événements par seconde vus par la montre divergent du champ
   instantané — et si la montre calcule (corrige/filtre) à partir du cumul, le résultat est exactement
   le bruit observé, pendant que la cadence (champ propre) passe intacte.

### Pistes concrètes, dans l'ordre de coût

- **P1 (une ligne, banc H17)** : sémantique conforme au lieu du hack — [1] incrémenté par TOUR DE
  PÉDALIER (intégrer la cadence réelle du modèle), [4-5] = couple cumulé en unités 1/32 N·m·rad
  (intégrer W/(2π)·dt), sur le banc de pédalage habituel. Si la puissance enregistrée redevient
  propre pendant le flux : cause établie (la montre dérive du cumul), correctif produit immédiat.
- **P2 (un garde, banc H18)** : débit rigulier forcé — émettre à pas fixe (le pompage dessin seul),
  le flux ne pompe plus l'émission, files d'attente ignorées. Si propre : la cause est l'irrégularité,
  le correctif est le cadrage du débit (et P1 devient cosmétique).
- **P3 (hygiène spec)** : ajouter la page 18 Advanced Capabilities (déclaration power-only, 4 Hz) et
  la page de configuration 0x01 — attendu faible sur le bruit, mais nécessaire pour la négociation et
  l'acceptation large (le Kenevo les émettait probablement).
- **P4 (evidence gratuite à demander)** : si l'utilisateur enregistre aussi des activités sur l'edge
  pendant ces tests, lire le .FIT de l'edge : si LUI voit des watts corrects, l'air est innocenté et
  tout converge vers le pipeline de la montre dérivant du cumul.

## 39. Banc H17 jugé : le bruit était un verdict de rejet — la cohérence interne de la page ouvre l'acceptation, et la montre lit [6-7] comme des watts (2026-12-01, 17:37-17:41 heure montre)

Profil « Vélo électrique » SANS champ MGU Dash de production (première épreuve propre de ce profil),
montage h17 (CUM_SPEC=true : événement par tour de pédalier, cumul en 1/32 N.m, couple instantané
aux octets 6-7), TEST_WATTS=200. .FIT `25258956452` (171 points, émetteurs = les nôtres seuls),
journal `v0.benchH17-MGUDASH.TXT` (3 674 octets, intact).

### Déroulé (journaux couplés, alignement ±40 s par corrélation de cadence)

- Journal t=162-304 : pas de flux (rx1≤3) — le FD6D ne start à envoyer qu'à t≈330-340 (rx1 30→313,
  émission pompet à ~6,5/s). Le conflit de maître du §37 est bien éteint : l'edge a son flux.
- Le pédalage réel (fit cad 64-100, p 488-2008) couvre tout le .FIT, donc **tout l'échantillonnage
  utile tombe dans la fenêtre de flux** (alignement 302-340 selon les corrélations).

### Résultat — deux faits nouveaux, tous deux solides

1. **La montre suit nos octets pendant le flux.** À l'arrêt : 0 enregistré (nos octets : couple 0 sans
   cadence). En pédalant : 500-2000. Plus aucun estimateur erratique : le comportement « bruit 31-286 »
   des bancs H12-H14 a DISPARU quand la page est devenue interne-cohérente (compteur par tour +
   cumul en unités du profil). Le bruit était donc bien un **verdict de rejet** de la page, pas une
   corruption radio des trames.
2. **Elle lit les octets 6-7 COMME DES WATTS, sans appliquer les formules 5-8.** Preuve
   quantitative : sur les 120 points pédalés, médiane de puissance×cadence = **61 285** pour
   **61 120** attendus (32·60·200/2π : la valeur de notre octet couple multipliée par la cadence —
   à 0,3 %). Si la montre calculait la puissance depuis le cumulé (formules 7-8), elle aurait écrit
   ~200 ; si elle lisait le couple et le multipliait par ω, ~200 encore. Elle recopie 6-7 en watts.

### Verdict P1

La lecture « la montre dérive la puissance du cumul » est **réfutée**. Mais P1 a livré bien plus :
la **cohérence interne de la page est la porte d'acceptation**. C'est l'explication unifiée de toute
la campagne : fenêtre propre, hack incohérent accepté quand même (pas de vérification sans activité
BLE) ; flux actif + hack incohérent ⇒ rejet ⇒ estimateur ; flux actif + page cohérente ⇒ accepté,
lecture power-only des octets 6-7. Le Kenevo de référence avait cette cohérence — c'est probablement
tout ce qui le distinguait.

### Banc H18 — la forme produit probable (monté, sideloadé md5 `2C7B9EFC…`, marqueur `APP h18`)

Une ligne de plus : `BP_WATTS_FIELD=true` — cumul et événement restent conformes, mais les octets 6-7
portent les **watts**. Si la montre lit 6-7 comme des watts (fait 2) et accepte la page (fait 1), elle
doit enregistrer **~200 constants pendant le flux**.

| .FIT H18 | Conclusion | Suite |
|---|---|---|
| ~200 pendant le flux | loi confirmée, correctif produit trouvé | dépouillement, sortie réelle, publication |
| bruit 31-286 | l'acceptation ne suffisait pas | P2 (débit, coexistence) |
| 0/trous | rejet redevenu refus | réexamen (cad de la page, capacités) |

Protocole : comme H17, mais attention — le FD6D a mis ~2,5 min à starter ses trames après l'allumage ;
pédaler ~3 min APRÈS ce délai, s'arrêter avant 4 min (rotation du journal). Dans le journal, [6-7] est
revenu à l'échelle watts (`c8.00`=200) et [1] avance d'environ 1 par tour — attendu.

## 40. Banc H18 jugé : la montre ne lit PAS les octets 6-7 pendant le flux — elle calcule « cumulé ÷ événements » ; le facteur 0,2 historique tombe du même coup (2026-12-01, 18:42-18:45 heure montre)

Montage h18 (CUM_SPEC=true, BP_WATTS_FIELD=true : cumul et événements conformes, **watts aux octets
6-7**), TEST_WATTS=200, profil « Vélo électrique » propre. .FIT `25259792826` (131 points), journal
`v0.benchH18-MGUDASH.TXT` (2 403 octets, intact, marqueur `APP h18`, flux rx1 jusqu'à 214).

### Les deux faits du banc

1. **Le journal prouve l'émission** : la page brute portait `p=10.[evt].ff.[cad].[cum].c8.00` — les
   octets 6-7 = 200 W en permanence (le `W=…,200` du canal le confirme), y compris à l'arrêt.
2. **Le .FIT ignore ces octets** : à l'arrêt, puissance 0 enregistrée — alors que [6-7]=200 était
   émis. En pédalant, 0/662/1459, et la médiane de puissance×cadence = **65 024** pour **61 120**
   attendus du rapport Δcumulée/Δévénements en LSB bruts (même valeur qu'H17, à la dérive près du
   pédalage à la main).

### Ce que §39 avait mal conclu — et pourquoi

H17 avait rendu [6-7] égal, par construction, à Δcumulée/Δévénements (le couple instantané d'une page
interne-cohérente EST ce rapport) : les deux lectures étaient indiscernables, la « preuve de recopie »
était un artefait de notre propre construction. H18 les sépare et décide : pendant le flux, la montre
**dérive** la puissance du rapport cumulé/événements — et ne recopie pas 6-7. Le fait 1 de §39
(acceptation par cohérence interne) tient toujours : c'est lui qui a fait disparaître l'estimateur.

### Loi unifiée v2 (couvre enfin TOUT, y compris les sorties D-G)

- Sans activité BLE de l'edge : pas de vérification ni de calcul — recopie brute de [6-7] (les 199/200
  exacts des fenêtres propres, avec n'importe quelle encoding).
- Avec flux, page incohérente (événement par page) : rejet → estimateur GPS (le « bruit » H12-H14).
- Avec flux, page cohérente : acceptée, et puissance = **Δcumulée ÷ Δévénements en LSB bruts**.
- Bonus décisif : le facteur **0,24 mesuré des sorties D-G réelles** s'explique par cette loi avec
  l'encoding d'alors — cumulé en joules, événements par page : rapport = W × secondes-par-page ≈
  W × 0,24 à ~4 pages/s. La dernière constante inexpliquée de la campagne tombe.

### Banc H19 — la forme produit en devenir (montée, sideloadée md5 `13118A0A…`, marqueur `APP h19`)

`CUM_WATTREV=true` : le pas de cumul est **watts × milli-tours exacts / 60 000**, calculé sur les
milli-tours qui ont produit les événements (Δ identiques, rapport exact) : tout récepteur qui divise
Δcumulée par Δévénements retrouve **directement les watts**, quelle que soit l'échelle LSB qu'il croit
lire. Événements par tour et [6-7]=watts inchangés.

| .FIT H19 | Conclusion | Suite |
|---|---|---|
| ~200 en pédalant, 0 à l'arrêt | loi v2 confirmée, forme produit trouvée | dépouillement, sortie réelle, publication |
| encore ~61 000/cadence | l'échelle du rapport n'est pas libre | relecture du LSB attendu (1/32 figé ?) puis pages 0x0B/0x18 |
| estimateur revenu | régression d'acceptation | réexamen page à page |

Protocole inchangé : flux d'abord (le FD6D met ~2,5 min à starteer), ~3 min de pédalage, finir avant
4 min. Dans le journal, les octets 4-5 (cumul) avancent d'environ 200 par tour — attendu.

## 41. Banc H19 jugé : 200/200/200 — la réception est fermée ; dépouillement fait, gate enduro ouvert pour la publication (2026-12-01, 19:38-19:39 heure montre)

Montage h19 (cumul « watts-tour » sur les milli-tours exacts des événements, événements par tour,
watts en [6-7]), TEST_WATTS=200, profil « Vélo électrique » propre. .FIT `25260496423` (84 points),
journal `v0.benchH19-MGUDASH.TXT` (1 661 octets intact, marqueur `APP h19`, flux rx1 jusqu'à 143).

### Résultat — net, sans ambiguïté

Segments de puissance enregistrée par l'epix : **200/200/200 (min/médiane/max) sur deux paliers de
pédalage** (16 et 28 points, cadence 70-108 réelle), **0 exact à chaque arrêt**, pendant tout le banc
sous flux BLE actif. Le journal confirme la cohérence émise : cumul 200×tours, événements 12 pour
2400 de cumul à t=73. La loi §40 est confirmée ; **la question de la réception ANT+ du pont est
CLOSED** : encodez la page interne-cohérente (événement par tour de manivelle, cumulée ÷ événements =
watts) et l'epix enregistre nos watts exactement, flux BLE inclus.

### Dépouillement (ce commit)

- `TEST_WATTS=-1` (éteint), `BENCH_DEMO_BLE=false`, `HB_MS=30000` (valeur produit).
- Les constants de banc `CUM_SPEC`/`BP_WATTS_FIELD`/`CUM_WATTREV` sont fondues dans la sémantique
  produit unique : événement par tour, cumul watts-tour, watts en [6-7] (doc de `bpPowerPage` : sens
  MESURÉ, pas celui de la Table 8-1, loi §40).
- Supprimés avec leurs tests : `advanceCum` (hack joules), `advanceCumTorque`, `torqueSteps`,
  `advanceCumTest`, `advanceCumTorqueTest`, `torqueStepsTest` ; `advanceCumOddTest` réécrite pour le
  cumul watts-tour (même leçon de troncature entière).
- Marqueur `APP s1` (monture de sortie réelle).
- Le journal porte toujours `p=` (page brute) et `W=` : nécessaires pour juger la sortie réelle contre
  le .FIT de l'epix.

### Gate enduro — ouvert, énoncé pour la publication

La compile `enduro` dépasse le budget datafield : **37 337 / 32 768 octets** (+4,5 ko). Le host de la
sortie réelle (`edgeexplore`) compile sans erreur. Les 4,5 ko à retirer sont l'instrumentation de
campagne toujours présente dans le binaire (compteurs radio par canal, histogramme des codes RF,
statistiques W=, pageHex) : le retrait se fait AU STRIP DE PUBLICATION, après la sortie réelle — ces
lignes sont précisément ce qui permettra de la juger. La gate est re-mesurée à ce moment-là, sur arbre
propre, SDK 9.3.0.

### Prochaine étape — sortie réelle avec watts réels

Montage `APP s1` sideloadé (md5 `347F7D77…`), journal zéro. Le test qui solde : vélo au réel, plus
aucune constante de banc — si les watts du .FIT de l'epix suivent la puissance réelle du vélo (à
relire contre `w=` du journal), le pont est correct et la publication s'ouvre (au strip de publication
: retrait de l'instrumentation, re-gate enduro, décision numéro d'appareil 5101 vs 4661, version
manifest, et la question Beta/enregistreur P4 tranchée avec l'utilisateur).

## 42. Sorties réelles s1 jugées : puissance cohérente Edge↔epix sur DEUX profils, dont le profil eMTB qui donnait le facteur 0,2 — la réception est close en conditions réelles (2026-12-02, 07:32 et 09:23 heure montre)

Montage `APP s1` dépouillé (watts réels du vélo, aucune constante de banc). Deux sorties du même jour,
mêmes capteurs, même vélo :

- `.FIT 25264843384` — profil « Vélo électrique » (2/28) : 732 points, moyenne 57 W, max 230 W,
  cadence réelle 71 médiane / 99 max, zéros aux arrêts. Émetteurs : notre pont uniquement.
- `.FIT 25265611900` — profil **eMTB (2/47)** — le profil exact des sorties D-G au facteur médian 0,24 :
  745 points, moyenne 50 W, max 262 W, même structure réelle. Émetteurs : notre pont uniquement.

L'utilisateur a observé en direct la puissance affichée sur l'edge (notre champ, valeur du modèle FD6D)
et sur l'epix **cohérentes** pendant les deux sorties.

### Contrôles chiffrés sur les .FIT

- Empreinte « échelle couple » (le défaut H17/H18, puissance×cadence ≈ 61 120) : **0/388 et 0/353
  points** dans la bande — l'artefact a disparu des deux enregistrements.
- Puissance×cadence varie de 1 311 à 20 698 (médiane ~6 000-7 000, soit ~85 W en pédalant) : variété
  physique réelle, suivant le terrain, pas un estimateur lissé ni un rapport figé.
- Les deux sessions sont mutuellement cohérentes (57 vs 50 W de moyenne, 230 vs 262 W de max, même
  profil de cadence) — ce que deux mesures du même vélo doivent produire.
- Queue de journal (sortie 1, t=738-832 après rotation) alignée : les points communs concordent
  (0/0 aux arrêts, reprise w=50/cad=71 juste après la fin de l'enregistrement montre).

### Verdict

**La campagne de réception est close en conditions réelles.** La loi §40 tient sur deux profils
différents, en vraie sortie, sans constante de banc. Le seul défaut historique survivant (facteur 0,24
du profil 47) est éteint par l'encodage : événement par tour + cumul watts-tour + watts en [6-7].

### Ce qui reste avant publication (le strip de publication)

1. Retrait de l'instrumentation de campagne dans le binaire (histogramme des codes RF, pageHex,
   statistiques W=, compteurs détaillés) → re-mesure de la gate enduro (32 768 ; dernier mesuré
   37 337 avec instrumentation).
2. Décision numéro d'appareil : rester à 5101 (prouvé sur tout le matériel) — recommandé.
3. Version du manifest à la publication ; la question Beta/enregistreur (P4) est sans objet pour le
   diagnostic — ne resterait pertinente que pour du support futur.
4. Une sortie sur le build de publication (après retrait de l'instrumentation) avant mise en ligne.


## 43. Gate enduro jugée : le champ ne tient pas sur 22 produits, le bloc ANT+ est exclu de leur compilation — deux binaires, une seule source (2026-12-02)

### Ce qui était mesuré et ce qui a été fait

§41 ouvrait la gate, §42 la laissait à 34 868 o pour 32 768. Le chiffre n'est pas une
opinion : un champ de données doit tenir dans la mémoire réservée au type d'app
`datafield` de chaque produit déclaré par `manifest.xml`. Cette réserve vient de la table
du SDK (`com/garmin/monkeybrains/devices/devices.xml` dans `monkeybrains.jar`) : 48
produits sont à 32 768 o ou moins, le reste va de 65 536 o à 262 144 o — le « 1 Mo »
noté ici d'abord pour l'Edge était la limite du type *widget*, pas *datafield* (corrigé
au §44, mesure de la table ; les chiffres mesurés de cette section viennent des erreurs du
compilateur et ne changent pas). L'audit des 139
produits du manifest (`tools/memory-audit.py`, ~15 min, 139 compilations) a rendu le
constat exact sur `702b1f2` : **22 produits dépassent, 117 passent**. Les 22 : d2air,
enduro, fenix6, fenix6s, fenixchronos, fr245, fr55, instinct2, instinct2s, instinct2x,
instinctcrossover, legacyherocaptainmarvel, legacyherofirstavenger, legacysagadarthvader,
legacysagarey, venud, venusq, venusqm, vivoactive3m, vivoactive3mlte, vivoactive4,
vivoactive4s — tous entre 34 867 et 34 874 o, donc à ~2 100 o près hors jeu. Aucune
économie de quelques octets n'y change rien ; les candidates mesurées
rejetées étaient FitContributor (−3 369 o, mais les champs développeur `.FIT` sont ce que
P4 vient chercher), l'écran de recherche animé, le logo MGU, le journal.

Decision du partenaire, gardée telle quelle : **ces 22 produits restent au manifest**, ils
compilent un binaire **sans le bloc ANT+**. Le pont est la seule fonctionnalité dont le
débit dépend (il émet 8 trames/s sur deux canaux ANT+) et la seule qui se coupe sans
tocoucher au reste.

### Le mécanisme, et la liste générée

`AntBridge.mc`, `AntChannel.mc`, `AntPages.mc` — classes, constantes **et** leurs fonctions
`(:test)` — portent `(:antx)`. `source/AntBridgeNo.mc` est `(:noantx)` : même nom de
classe, même surface d'appel (`initialize`/`start`/`onBleFrame`/`onIdleBeat`/`stop`),
corps vides, `isSupported()` faux. `monkey.jungle` les départage :

```
base.excludeAnnotations = noantx
enduro.excludeAnnotations = antx     # …une ligne par produit mesuré trop grand
```

Dans un binaire donné il n'existe donc qu'une seule classe `AntBridge` : `EbikeField` et
`BleManager` ne changent pas d'un caractère. Le point non évident, vérifié par la sonde :
deux classes homonymes aux annotations exclusives compilent ; sans le jungle le compilateur
dit `Redefinition of '$.AntBridge'` — c'était l'état rouge voulu entre les deux tâches.

La liste des 22 n'est **pas écrite à la main** : `tools/memory-gate.py` lit la table du SDK
pour expliquer la contrainte, et écrit le bloc entre marqueurs à partir du CSV de l'audit.
La règle « produits dont la limite est ≤ 32 768 » avait d'abord donné **25** lignes : trois
produits à la même limite — `instinct3solar45mm`, `instincte40mm`, `instincte45mm` — font
**25 296 o**, parce que la taille dépend du produit (bits de ressources, API), pas seulement
des sources. Retenir la table aurait supprimé un pont ANT+ fonctionnel sur trois montres
qui le font tenir. La règle est donc la mesure ; la table ne sert plus qu'à rappeler en
commentaire, dans le bloc, les 3 produits à petite limite qui passent aujourd'hui — ce sont
eux où la place manquera en premier. `--check` sort 1 si le bloc a dérivé.

### Ce que perd un produit exclu, et ce qui est gardé

Le pont (donc les trames ANT+ émises), le journal d'appareil — les lignes `HB`/`OPEN`
vivent à l'intérieur du pont, il ne reste que la ligne `APP`, qui n'affiche plus de champ
`bridge=` puisqu'elle n'aurait rien à mesurer — et l'entrée « ANT+ Bridge » du réglage,
gardée par `AntBridge.isSupported()`. La propriété `cfgBridge` reste déclarée dans
`resources/settings.xml` : elle est encore visible depuis l'appli téléphone, sans effet sur
ces montres. Tout le reste est intact : affichage BLE, mode démo, champs développeur
`.FIT`, écran de recherche avec logo et barre animée.

### Ce que la preuve a trouvé — `_speed`

Le contrôle promis était « le `.prg.debug.xml` d'un produit exclu ne doit plus nommer le
bloc ANT+ ». Il a d'abord échoué : `enduro` portait encore

```
<entry filename="…\source\AntPages.mc" lineNum="719" parent="globals" symbol="_speed"/>
```

`_speed` (`AntPages.mc:719`) est l'utilitaire qui décode une vitesse dans les tests de
pages : `(:test)` n'était posé que sur les fonctions de test, pas sur ce helper qu'elles
appellent. C'était la seule déclaration top-level des trois fichiers sans `(:antx)` —
64 annotées, une oubliée. Elle partait dans les 22 produits, ~60 o de code mort et un
contrôle faux. Corrigé, et `tools/ant-annotations-check.py` devient la preuve de
complétude : 12 / 8 / 45 declarations annotees, 0 oubli. Le plan était trop large (« ne
plus nommer AntPages ») : un commentaire de code passe dans le `<documentation>` du
debug.xml, ce qui n'est pas du code. Le contrôle retenu est double — aucun symbole `Ant*`
dans le binaire exclu, et présence attendue dans un binaire à pont.

### Chiffres après le changement (même SDK, 9.3.0)

| produit | avant (`702b1f2`) | après | limite |
|---|---|---|---|
| enduro (exclu) | 34 867 | **26 049** | 32 768 → marge 6 719 |
| edgeexplore (avec pont) | 34 874 | 35 037 | 131 072 (la valeur « 1 048 576 » notée ici d'abord est la limite widget, corrigée au §44) |

Les 163 o de plus sur le binaire à pont sont les gardes `isSupported()` et le constructeur
de la ligne `APP` : à payer une fois pour que le réglage et la marque disent la vérité sur
les deux arbres. Le debug.xml d'enduro ne contient plus aucune occurrence de `AntPages`,
`AntChannel`, `AntSchedule` ; `AntBridgeNo` est présent. Celui d'edgeexplore : 109 / 134 /
58. Les deux variantes compilent avec leurs tests (`-d edge1060 -t -l 2`,
`-d enduro -t -l 2`) — la seconde est ce qui prouve que les 28 fonctions `(:test)` partent
bien avec leurs classes ; la suite Run No Evil n'a jamais tourné ici (pas de simulateur),
la preuve reste la compilation des deux arbres, la taille, et les symboles.

### Preuve de publication (l'audit des 139 produits, arbre `d8144d0`)

Deux campagnes de compilation, chacune dans son rôle :

* **config publiée** — `python tools/memory-audit.py --out gate.csv` : 139 produits,
  **0 dépassement, 0 échec**. Le plus gros binaire publié est à 35 037 o (`descentmk1`,
  `edgeexplore`, `gpsmap66` — limite datafield 131 072 o), les produits exclus à 26 049 o
  (marge 6 719 sur 32 768).
* **contre-factuel** — `--bridge --only <les 22>` : **les 22 passent tous à
  35 030 o** (35 037 pour `fenixchronos` et `vivoactive3mlte`) contre 32 768 : la liste
  des 22 ids du jungle est exactement le rendu de la mesure (`egalite: True`). Les trois
  `instinct*` conservés sont à 25 408 o avec leur pont — c'est l'écart qui rendait la
  règle « table du SDK » fausse, et ce sont eux à surveiller.

Le contrôle de symboles est fait par fichier (`<entry filename=…>` du `.prg.debug.xml`) :
le binaire `enduro` ne contient **aucune** entrée de `AntBridge.mc`, `AntChannel.mc`,
`AntPages.mc`, et 4 entrées de `AntBridgeNo.mc` ; le binaire `edgeexplore` 171 / 99 / 93
et 0 de `AntBridgeNo`. Un point à connaître pour les tailles : les fonctions `(:test)`
n'apparaissent pas dans un binaire produit (0 occurrence de `bpPowerPageLayoutTest`,
`channelStateMachineTest`, `bridgeWithoutRadioTest`) — les 8 818 o gagnés sur enduro sont
le pont lui-même, pas du code de test ; en revanche `_speed`, lui, y était bien.

Le `.prg` monté porte la marque : recherche des octets dans le binaire, `APP s2 demo=`
présent, `APP s1 demo=` absent. `md5 7BAC88A106922D063E75A84E53675616`, 167 916 o,
écrit sur `E:\GARMIN\Apps\MGUDASH.PRG` à 14:36 avec son `.debug.xml`, journal
`LOGS\MGUDASH.TXT` remis à zéro avant la sortie de validation.

Quatre avertissements du build de publication, tous jugés sans suite : l'icône de
lanceur 60×60 réduite au 36×36 de l'Edge (le champ de données n'a pas d'icône
utilisée) ; `FtpError`/`FtpPrompt` non traduits en `deu` ; et « Statement is not
reachable » à `AntPages.mc:132`, garde `cum = 0` dont le paramètre est typé `Number`
donc jamais nul — le compilateur l'a déjà supprimée, la retirer ne ferait que retirer
la défense si le type changeait.

### Rejouer

Après tout changement de SDK, de source qui bouge la taille, ou de liste de produits :
`python tools/memory-audit.py --out %TEMP%\gate.csv` puis
`python tools/memory-gate.py --audit %TEMP%\gate.csv --write` / `--check` (docs/BUILD.md).
Ne jamais éditer le bloc à la main.


## 44. Budget d'exécution jugé : 25 produits à 32 768 o sortent du manifeste — « ça compile » ne veut pas dire « ça s'exécute » (2026-12-02)

### Le symptôme, et pourquoi il n'était pas atteignable par la gate §43

Le partenaire installe le champ (variante sans pont, `bin/ebikedf.prg` — vérifié par le
debug.xml : `AntBridgeNo` seulement) dans le simulateur 9.3.0 : sur **Enduro** et
**instinct2**, `System Error / Failed loading application / Encountered app crash`, sans
qu'aucune ligne de sortie soit produite. Sur **edge1050** et **epix2pro51mm**, le champ
démarre et affiche la page Recherche. La gate §43 comparait `code+data` à la limite du
type d'app : enduro passait (26 049 < 32 768, marge 6 719). Ce que la gate ne mesurait
pas : la réserve du type d'app est aussi **le budget de tas de l'exécution**, et le VM en
prend une part fixe avant la première ligne de l'app.

### Les sondes (projets jetables sous `%TEMP%\opencode`, aucun dans le dépôt)

1. Sonde `WatchUi.DataField` nue comme entrée du manifest → `Unexpected Type Error`,
   pile vide : erreur de **structure**, pas de mémoire. Le projet, lui, entre par
   `Application.AppBase` dont `getInitialView()` rend le champ — la sonde a été refaite
   sur cette forme (918 o de code+data).
2. Cette sonde **démarre sur enduro** : ces produits savent héberger ce gabarit de champ ;
   `minSdkVersion 3.1.0` est satisfait (le simulateur Enduro est en API 3.4.2) ;
   `app_storage_capacity` n'est pas le facteur commun — enduro a 262 144 o de stockage et
   plante quand même, et 14 des 22 produits exclus pouvaient stocker le `.prg`.
3. Build de diagnostic à `a4e5400` + six `println` de position (worktree
   `%TEMP%\opencode\diag`) : `DIAG 1 appbase.initialize` n'est **jamais atteint**. La mort
   est au chargement du module, avant toute exécution de notre code — ni le modèle, ni le
   BLE, ni le FIT ne sont en cause.
4. Sonde de la même forme + chaîne globale dans Data : à **20 997 o** de code+data elle
   se charge, et fait `Out Of Memory Error` sur le premier `System.println` — une
   concaténation de 14 octets. Donc sur ces produits le VM consommait déjà
   `32 768 − 20 997 = 11 771 o` avant la première allocation de l'app.

### L'arithmétique qui tranche

`tas disponible = limite − ~11 800 o (VM) − (code+data de l'app)`. Notre champ sans pont
est à 26 049 o : le tas est **négatif** — ce n'est pas « trop juste », c'est au-dessous
de zéro, ce que le refus de chargement montrait. Étude demandée par le partenaire,
retrait du banc demo par annotations (worktree `%TEMP%\opencode\nodb`) : le format du
jungle n'accepte **pas de liste** sur une ligne `excludeAnnotations` (ni virgule, ni
espace — un seul jeton) ; le jeu de produits étant identique à celui d'`antx`, la mesure
a réutilisé ce jeton : **−1 114 o → 24 935 o**, toujours hors d'atteinte. Les langues
(deu/fre/ita) coûtent 0 o en mémoire vive — mesuré en anglais seul : −1 792 o de `.prg`
seulement. Pour laisser un tas viable (~12 ko) à un champ de cette forme il faudrait un
code+data ≲ 18 000 o en gardant BLE et FIT : rien de tel n'existe dans ces sources.

Et les trois « à surveiller » du §43 (`instinct3solar45mm`, `instincte40mm`,
`instincte45mm`, 25 408 o avec pont) : `32 768 − 25 408 = 7 360 < 11 771` — même sort,
sans besoin de les tester. Les 8 produits à `app_storage_capacity` 131 072 o (fenixchronos,
fr245, fr55, instinct2, instinct2s, instinct2x, instinctcrossover, venusq) échouent en
outre au stockage : leur `.prg` fait ~147 600 o, et une sonde de 918 o de code pèse déjà
~92 400 o de `.prg` (le socle est par produit).

Correction d'une erreur du §43 : le « 1 Mo (Edge) » cité comme plafond datafield est la
limite du type **widget** ; les plafonds datafield de la table vont de 16 384 à
262 144 o (epix2pro51mm), l'edgeexplore et l'edge1050 sont à **131 072 o**. Les chiffres
mesurés du §43 viennent des erreurs du compilateur, ils restent exacts.

### Décision du partenaire, et ce qui change

Les produits dont la limite `datafield` est 32 768 o **sortent du manifest** : les 22
exclus du §43 + les 3 susnommés = **25 retraits, 114 produits publiés**. Un champ qui
refuse de se charger chez l'utilisateur est un avis négatif sur le store ; le publier
était mentir. La machine noantx du §43 (annotations, stub, `base` du jungle) est **gardée
comme assurance** : aucun coût à l'exécution, et si un produit à 32 768 o revenait au
manifest un jour, le mécanisme est là et prouvé. Le prototype « demo retirée » n'est pas
implémenté : −1 114 o qui ne sauvent personne.

### La gate est tenue des deux côtés, plus un seul

`tools/memory-gate.py` devient **rouge** si un produit à limite `datafield` ≤ 32 768 o
est au manifest (aucune exclusion de compilation n'y peut rien, cf. l'arithmétique
ci-dessus), et signale les produits mesurés dont la marge sous la limite passerait sous
`VM_HEADROOM = 12 288 o` (le 11 771 o mesuré, plus marge). `tools/memory-audit.py` :
docstring corrigé (plafonds réels, et « le chiffre `Total:` est la gate de compilation,
pas le budget d'exécution »). Le retrait lui-même est fait par `tools/remove-small-products.py`
(liste exacte + comptes d'assertion, sort rouge si le manifest ne correspond pas).

### Preuve de publication (arbre après retrait)

* **audit séquentiel des 114 produits** (`gate44-serial.csv`) : **0 dépassement,
  0 échec**, tailles mesurées 25 397 o…35 037 o — tous les produits publiés sont
  à 65 536 o (un seul : fr645m), 131 072 o (61) ou 262 144 o (51), plus
  `edge1060` sans table (alias de famille du `default.jungle`). La marge la plus
  mince est `32 768` absente : le plus petit budget publié est 65 536 o contre
  35 037 o, soit ~30 ko d'air — la clause `VM_HEADROOM` est satisfaite partout.
* Un audit **parallèle** (4 processus) avait rendu les mêmes 114 tailles mais avec
  des rejets fantômes (`fenix9prosolar47mm`, `Undefined symbol :onBleFrame`) dus
  au partage de `bin/gen` : seul il passe. Comparé, identique octet pour octet de
  taille ; la preuve de record reste la course séquentielle, les morceaux se lancent
  l'un après l'autre.
* **bloc du jungle régénéré** à partir de cet audit : plus aucune ligne
  `.excludeAnnotations`, seul `base.excludeAnnotations = noantx` subsiste ;
  `memory-gate.py --check` = OK (0 exclus, 0 petite limite, 0 marge mince,
  0 échec, 1 sans table).
* **binaire publié inchangé** : rebuild `edgeexplore` après le retrait =
  `md5 7BAC88A106922D063E75A84E53675616`, 167 916 o, 35 037 o code+data —
  identique octet pour octet au `.prg` monté sur l'Explore. Retirer d'autres
  produits du manifest ne change pas CE binaire.
* **les deux variantes compilent toujours**, et il a fallu le prouver autrement :
  depuis le retrait, `monkeyc -d enduro` est refusé (« Target device id 'enduro'
  is not enabled in the application manifest file ») — la variante sans pont
  n'était plus compilée par rien. `tools/ant-variant-compile-check.py` écrit un
  manifest + un jungle jetables (ignores) qui remettent `enduro` et `fr55` le
  temps du contrôle : avec pont OK (196 988 o de `.iq` de tests), sans pont OK
  (152 012 o). C'est ça, garder une assurance : pas du code qui dort, du code
  qu'une commande continue de compiler et de tester.

### Rejouer

Après ce retrait, ou tout changement de SDK/source/liste : `python tools/memory-audit.py
--out %TEMP%\gate.csv` (114 produits attendus, morceaux **séquentiels** — pas de
compilations parallèles, elles partagent `bin/gen`) puis `memory-gate.py --audit …
--write` / `--check` — le check est rouge tant qu'un produit à 32 768 o est au
manifest. Et parce qu'aucun produit publié n'exclut plus `antx`, la variante sans
pont ne se compile plus d'elle-même : `python tools/ant-variant-compile-check.py`
la compile et la teste (avec et sans pont), c'est le contrôle à rejouer pour
l'assurance.


## 45. L'avertissement du compilateur qui disait vrai : traductions `.FIT` manquantes, et le plafond de stockage des 4 appareils restants (2026-12-02)

### Ce que l'utilisateur a vu

`WARNING: edgeexplore: String id 'FtpError' undefined for language 'deu'` (et
`FtpPrompt`). Le §43 avait jugé ces deux avertissements « sans suite ». C'était
faux : `resources/settings.xml:46-47` s'en sert pour le réglage FTP
(`prompt=`, `errorMessage=`) ; sans traduction, une montre allemande affiche la
chaîne anglaise dans un menu sinon tout allemand — le défaut est exactement ce
que la traduction existe à empêcher. Le contrôle de complétude fait à la main a
trouvé pire que ce que le compilateur disait : **fre et ita avaient les deux
mêmes trous**, sans un seul avertissement. `tools/strings-languages-check.py`
rend rouge tout id manquant ou en trop par langue ; les trois traductions sont
posées (`0 bis 400 Watt`, `0 à 400 watts`, `da 0 a 400 watt`).

Marque portée à **`APP s3`** : le `.prg` change d'octets (167 916 → 168 108 o sur
edgeexplore, les chaînes vivent dans les ressources), `code+data` reste à 35 037 o
— rien à redire à la gate mémoire, tout à redire à l'attribution des sorties (§17).
Le `.prg` `s2` monté sur l'Explore est donc périmé : **montage du s3 fait** —
`E:\GARMIN\Apps\MGUDASH.PRG`, md5 `981B96678492217353C9F11023829322`, 168 108 o,
marque `APP s3 demo=` vérifiée dans les octets ; couple `.prg.debug.xml` remplacé
en phase ; journal `Apps\LOGS\MGUDASH.TXT` déjà à zéro. La sortie de validation se
fait sur ce build.

### Le troisième plafond, trouvé en rebâtissant : la capacité de stockage

Leçon §44 appliquée aux produits **restés au manifest** — la gate ne comparait que
`code+data` à la limite d'exécution et ne regardait jamais `Total PRG Size` contre
`app_storage_capacity` de la table. Quatre produits passent la compilation, et
leur `.prg` est plus gros que la place où l'appareil doit le loger :

| produit | `.prg` mesuré | capacité de stockage |
|---|---|---|
| descentmk1 | 165 820 o | 131 072 o |
| gpsmap66 | 167 980 o | 131 072 o |
| gpsmap67 | 167 964 o | 131 072 o |
| montana7xx | 175 004 o | 131 072 o |

Aucune économie réaliste ne rattrape 35–44 ko : une sonde de 918 o de code pèse
déjà ~92 400 o de `.prg` (socle par produit). Décision du partenaire : **sortie du
manifest de ces 4 aussi** — publication à **110 produits** (`tools/remove-storage-products.py`).
Honnêteté : contrairement à la mesure §44 (crash observé en simulateur), celle-ci
s'appuie sur la table du SDK sans vérification sur ce matériel précis ; le chiffre
est le seul que la table donne, et un produit qui ne peut pas installer le champ ne
doit pas être proposé. Les produits restants sont à 10 485 760 o de capacité
(ou sans table), le problème ne se repose plus là.

### La gate tient trois chiffres, plus deux

`memory-audit.py` enregistre désormais la taille du `.prg` (`prg=` dans la colonne
note du CSV) ; `memory-gate.py` la compare à `app_storage_capacity` et sort
**ROUGE** (catégorie `sans_stockage`) comme pour les petites limites — ces produits
ne se réparent pas en compilant moins, ils sortent du manifest. Les trois mesures
qu'un produit publié doit passer sont donc : code+data sous la limite du type
d'app, marge d'exécution au-dessus de `VM_HEADROOM`, `.prg` sous la capacité de
stockage.

### Preuve (arbre après les deux retraits)

* Audit **séquentiel des 110 produits** (`gate45-serial.csv`) : **0 dépassement,
  0 échec** ; code+data 25 397 o…35 037 o, `.prg` 160 044 o…172 316 o — tous sous
  la capacité de stockage du produit (le plus petit reste 10 485 760 o, ou sans
  table). `memory-gate.py --check` = **OK** : 0 exclus, 0 petite limite, 0 marge
  mince, 0 sans stockage, 0 échec, 1 sans table (edge1060, alias de famille).
* Le chemin neuf de la gate est vérifié hors chemin : sur un CSV synthétique
  forçant `approachs50 prg=11 000 000` (capacité 10 485 760), `--write` rend
  l'alerte `sans_stockage` et un code de sortie bloquant.
* La correction des chaines a supprimé les deux avertissements du compilateur :
  le rebuild edgeexplore ne sort plus aucun `WARNING: String id …`.

### Rejouer (remplace celui du §44)

`python tools/memory-audit.py --out %TEMP%\gate.csv` (110 produits, morceaux
**séquentiels**), puis `memory-gate.py --audit … --write` / `--check`, et
`python tools/strings-languages-check.py` après toute touche aux chaînes.


## 46. La sortie de validation est concluante ; nos champs `.FIT` sont bien écrits sur l'appareil, la copie Garmin Connect non (2026-12-02)

### Ce que la sortie a montré

Monté : s3 (`E:\GARMIN\Apps\MGUDASH.PRG`, md5 `981B96678492217353C9F11023829322`).
Sortie Edge+Epix du 2/12 17:24. Journal `Apps\LOGS\MGUDASH.TXT` : trois
initialisations `APP s3 demo=false bridge=true`, deux blocs sans data puis le flux
réel (`w=70…260`, `cad=74…78`, âges 3-5 s), `BLE UP/DOWN`, pont ouvert dès le
départ, HB cohérents. **Affichage, BLE et pont : validés sur l'appareil.**

D'abord une **erreur de mesure de notre côté**, à connaître parce qu'elle a fait
perdre une soirée : la sonde cherchait les messages FIT nommés
`developer_data_index` et `developer_field_id` — ce sont des **champs**, pas des
messages. Les messages s'appellent `developer_data_id` (l'identité du
contributeur) et `field_description` (la définition d'un champ). Elle rapportait
donc 0 partout, y compris sur les fichiers qui en portent 11. Le relevé ci-dessous
est fait avec `tools/fit-fields-check.py`, qui nomme les bons messages.

Re-mesuré, sortie du 2/12 :

* **Edge local `E:\GARMIN\Activities\2026-12-02-17-24-26.fit` : les 11 définitions
  sont présentes** (`Cyclist Power` `native_field_num=7`, `Cadence` =4,
  `Motor Power` =82, plus 8 autres) et les **valeurs aussi** : 201 records portent
  une valeur développeur (`Cyclist Power` 10…290 W, `Cadence` 1…87 tr/min,
  `Battery` 100 %, `Range` 86…157 km, `Motor Power` 10…200 W), session
  `Avg Power` 67 / `Avg Cadence` 52 / `Min Battery` 100, idem au lap.
  `application_id` à zéros et `application_version` 0 : c'est la signature d'une
  app **sans identité de store** (sideload), pas l'absence de contribution.
* **Copie synchronisée `…\logs\25269620602_ACTIVITY.fit` : 0 définition, 0 valeur.**
  Les `power`/`cadence` qu'elle porte viennent des champs natifs de la montre.

Census des 31 `.fit` encore sur l'Edge (`E:\GARMIN\Activities`) : **28 portent les 11
définitions, et 27 portent aussi des valeurs non nulles** — toutes les sorties où le
champ a tourné avec le vélo connecté, du 16/10 à aujourd'hui (`application_id` à
zéros partout sauf un fichier du 16/10). Quatre fichiers ne portent rien : 26/11 21:06,
26/11 22:04, 27/11 20:20 (aucune définition — candidate explication, le champ
n'était pas au profil de l'activité, et un datafield ne contribue que s'il est dans
les écrans de l'activité) et 16/10 12:43 (définitions présentes, valeurs toutes à
zéro : sortie sans data). Le seul `.fit` synchronisé qui portait les 11 champs,
`25205307891_ACTIVITY.fit` (26/11 14:21), est aussi le seul avec un `application_id`
**réel** et `application_version` 11 : une identité de store, donc. Ce point-là reste
**non élucidé** (le prototype BPTXDF1 n'a jamais été commité, son mode d'installation
n'a pas été retrouvé) ; il ne change rien à la preuve du dessus.

### Ce que l'on sait maintenant, et ce que la publication doit encore prouver

* Côté **appareil**, FitContributor écrit bien ses champs en sideload : preuve sur
  matériel, sur des sorties réelles, depuis des mois. P4 n'est pas en défaut.
* Côté **Garmin Connect**, rien ne passe tant que l'app n'est pas au catalogue :
  la copie synchronisée de la même sortie ne porte ni définition ni valeur. C'est
  la propriété noncée par le partenaire (« les FitContributor ne fonctionnent
  qu'avec l'app publiée ») et documentée par la communauté depuis 2015 : Connect a
  besoin des métadonnées de l'app du store pour porter et interpréter les champs
  (forums Garmin, « the FIT contributor fields will only show if the app is
  installed from the store, not sideloaded »). **C'est là que la publication
  change le résultat**, et c'est ce que l'item 10 du strip ira mesurer.
* L'artefact `MGUDASH-fit_contributions.json` est produit au build et doit
  accompagner l'`.iq` envoyé au store : c'est lui, lu depuis le catalogue, qui
  donne aux champs leur interprétation côté Connect.

Ce que l'enquête a éliminé au passage (et qu'il ne faudra pas rejouer) :
l'architecture est celle du sample officiel `MoxyField` (`AppBase` +
`WatchUi.DataField` + `createField`) ; la permission `FitContributor` est au
manifest ; `resources/fitcontributions.xml` est inchangé depuis toujours ; les
SDK 9.1.0 et 9.3.0 produisent le même `fit_contributions.json` octet pour octet ;
et les entrées de manifeste `type="datafield" entry="EbikeField"` (classe
`AppBase`) sont le patron du sample — pas la cause du symptôme, qui n'existait pas.

Détail mesuré, à ne pas prendre pour un défaut : les trois champs mappés sur un
champ natif (`:nativeNum`) écrivent leur valeur **dans l'emplacement développeur**
sur les fichiers actuels, alors que le fichier du 26/11 les laissait à 0 et
portait les valeurs dans `power`/`cadence` natifs. L'outil accepte les deux
endroits et dit lequel porte la valeur.

### Rejouer / vérifier

`python tools/fit-fields-check.py <activity.fit>` — l'attente est **lue dans la
source** (les `createField` de `source/EbikeFitContributor.mc` + le nombre de
`fitField` du XML) : si le code ajoute un champ, l'outil le demande. Rouge si une
définition manque ou si un champ défini ne porte aucune valeur non nulle ;
`--definitions-only` pour un fichier de banc, `--expect-none` pour la copie
Connect d'une app non publiée (le cas attendu comme vide, ci-dessus).

Après installation depuis le store : une sortie Edge + une sortie Epix, pont
activé et désactivé, juger **la copie synchronisée** (c'est elle qui est vide
aujourd'hui), définitions ET valeurs. C'est la seule preuve de P4 qui manque.


## 47. Le pont ANT+ repart désactivé par défaut pour la publication (2026-12-02)

Demande partenaire avant publication : le réglage `cfgBridge` doit être **OFF par
défaut** ; l'utilisateur l'activera lui-même. L'ON forcé venait de D5
(`7d3cecb`, 27/11) : l'Edge Explore n'ouvrant jamais le menu d'options d'un champ
de données, un défaut OFF semblait inaccessible sur l'appareil même que le pont
cible. La voie reachable est le téléphone (GCM/Express — c'est déjà pour cela que
les properties `settings.xml` existent, note D5 du 28/11) ; le défaut redevient
donc OFF, le toggle et la clé restent.

Trois endroits tiennent le défaut, changés ensemble : `resources/settings.xml`
(valeur déclarée), `EbikeConfig.isBridgeEnabled()` (repli `_getBool(..., false)`)
et le test `configPropertyNamesResolve` qui épingle les défauts d'une installation
fraîche (message inversé, il serait passé silencieusement faux sinon).

Marque **`APP s4`** : le défaut est dans le binaire, le `.prg` change d'octets —
§17. Piège H2 rappelé dans le commentaire : **une installation existante garde sa
valeur matérialisée au premier install** ; le défaut neuf ne vaut que pour une
installation fraîche. Sur l'Edge/Epix déjà montés en sideload, le pont restera
activé tant que le réglage téléphone ne le coupe pas — important pour les sorties
« pont activé ET désactivé » de l'item 10 : couper explicitement dans GCM, sinon
les deux sorties se ressembleraient.


## 48. Après publication : l'installation store porte l'identité de l'app, et le téléphone atteint bien les réglages (2026-12-02, 18:38 et 19:27)

Montage : installée **depuis le store** sur l'Edge Explore →
`E:\GARMIN\Apps\GC2H3536.PRG`, 45 072 o (le paquet du store n'est pas le `.prg`
que nous produisons, 168 108 o). **Le journal suit le nom du paquet installé** :
`E:\GARMIN\Apps\LOGS\GC2H3536.txt`, et non `MGUDASH.TXT` qui est notre nom de
sideload. Règle pratique pour les prochains relevés : chercher le journal sous le
nom du `.PRG` posé par le store. (Le fichier était là sans qu'on l'ait créé ; la
règle « les journaux ne sont pas créés automatiquement », citée du SDK, a été
mesurée en sideload — à ne pas tenir pour acquise sur une install store.)

Configuration du test, consignée telle quelle : Edge en **mode démo**, **pont
ANT+ activé** ; Epix sur un profil eBike **sans** MGU Dashboard (témoin négatif).

Journal (session de 356 s) : `APP s4 demo=true bridge=true`, canaux BP et LEV sur
`dn=5101` ouverts, `sent` de 3 à 607 pages, valeurs du modèle démo
(`w=129…215`, `cad=74…88`). Les deux `.fit` de la soirée, jugés par
`tools/fit-fields-check.py` :

* **`developer_data_id` avec un `application_id` réel**
  (`78,24,77,153,1,252,77,9,187,68,124,249,17,149,221,19`,
  `application_version` 12) — plus les zéros du sideload. Le point que §46 laissait
  non élucidé s'éclaire dans l'autre sens : le fichier du 26/11 qui portait ce même
  `application_id` (version 11) venait déjà d'une installation à identité.
* **11 définitions sur 11**, avec valeurs partout où le mode démo en produit :
  `Cyclist Power` 111…251 W, `Cadence` 73…90, `Assistance` 1…4, `Battery` 83…84 %,
  `Range` 72…78 km, et session/lap `Avg Power` 181 / `Avg Cadence` 81 /
  `Min Battery` 83.
* **`Motor Power` à zéro : voulu, pas un défaut de la chaîne FIT.**
  `source/DemoManager.mc:92` pose `model.motorPowerW = 0` — reliquat du banc H7
  (§24) qui reproduisait l'état réel du FD6D (moteur à 0), avec la note « au
  dépouillement : rétablir assistance et moteur simulés » jamais appliquée. Une
  sortie en démo ne peut donc pas prouver la valeur de ce champ : il faudra une
  sortie vélo réel.

**Réglages depuis le téléphone : confirmés.** Le partenaire a basculé démo et pont
depuis Garmin Connect, et le journal porte `demo=true bridge=true`. La voie
`settings.xml`/properties fonctionne pour une app publiée. Ça précise D5 : ce qui
est absent sur l'Edge, c'est le **menu d'options du champ de données sur la montre**
— pas le réglage lui-même, atteignable par le téléphone. Un défaut OFF (§47) est
donc bien atteignable.

Reste à mesurer pour l'item 10 :

1. la **copie synchronisée** de ces activités côté Connect — c'est elle qui était
   vide avant publication (§46), et c'est la seule partie de P4 encore non prouvée ;
2. une sortie **vélo réel** : valeurs non synthétiques, et le champ `Motor Power` ;
3. l'**Epix avec le champ installé**, pont activé et désactivé. La sortie du 2/12
   soir sur l'Epix est un témoin négatif utile (profil eBike sans MGU : aucune
   contribution attendue), pas une preuve.

Question ouverte, posée au partenaire, non décidée : le mode démo affiche Motor à 0
et une assistance en mode (1…4) sans pourcentage (`assistPercent` null) — héritage
du banc H7. Est-ce l'image qu'on veut donner d'un mode démo vendu ? Candidat 0.1.1.


## 49. Les copies Garmin Connect de la sortie du 2/12 soir : P4 obtenu, et le pont reçu par un autre appareil (2026-12-02, mesuré)

Les deux copies `_ACTIVITY.fit` téléchargées de Connect sont dans le sandbox. Leur
identification est faite sur `file_id.serial_number` et `session.sub_sport` — l'ordre
de la demande était inversé par rapport au contenu :

* `25271050192_ACTIVITY.fit` — serial 3341517819, `sub_sport: mountain`, 18:27:07 :
  **l'Edge**, le champ installé depuis le store (même session que
  `E:\GARMIN\Activities\2026-12-02-19-27-07.fit`).
* `25271040294_ACTIVITY.fit` — serial 3471544025, `sub_sport: e_bike_mountain`,
  18:27:01 : **l'Epix**, profil eBike, sans MGU Dashboard.

### P4, côté Connect : obtenu

`tools/fit-fields-check.py` sur la copie de l'Edge : **11 définitions sur 11**,
`application_id` réel, `application_version` 12, et les valeurs — `Cyclist Power`
248 records 111…251 W, `Cadence` 73…90, `Assistance` 1…4, `Battery` 83…84 %,
`Range` 72…78 km, session/lap `Avg Power` 181, `Avg Cadence` 81, `Min Battery` 83.
Contre-épreuve du même chemin avant publication : la copie du 2/12 17:38
(`25269620602_ACTIVITY.fit`) portait 0 définition, 0 valeur. Seul écart restant :
`Motor Power` à zéro, posé ainsi par le mode démo (`DemoManager.mc:92`) — et le
partenaire confirme que **l'écran affichait 0 aussi** : cohérent, pas une divergence
écran/`.fit`. À corriger plus tard, non urgent.

La chaîne FitContributor est donc prouvée de bout en bout — appareil, fichier local,
copie Connect — avec l'identité de l'app portée. C'était la dernière partie non
prouvée de P4 : elle est fermée.

### Le pont, reçu et enregistré par un autre appareil : obtenu

La copie de l'Epix ne porte aucune définition (attendu : le champ n'y est pas
installé), mais ses `device_info` portent **nos deux canaux ANT+** :

* device_index 4, `antplus_device_type: bike_power`, `serial_number: 5101` ;
* device_index 5, `antplus_device_type: light_electric_vehicle`, `serial_number: 5101`.

Et ses 251 records portent `power` et `cadence`, session `avg_power` 180 /
`max_power` 247 / `avg_cadence` 81 / `max_cadence` 90 — les mêmes nombres que ce
que l'Edge a émis et que son propre `.fit` déclare (`Avg Power` 181, `Cadence`
73…90). Le numéro 5101 est celui que publie notre page 0x51
(`AntPages.productPage` : le série est le numéro d'appareil) : l'Epix a donc **nommé
nos appareils** et enregistré leurs valeurs dans ses champs standards.

C'est la réponse définitive à la phase E (« nos watts ne sont pas dans
l'enregistrement », §14) : ils y sont chez le récepteur, en champ natif — le profil
eBike de l'Epix a pris nos pages pour la puissance et la cadence du vélo.

### Le nom du journal est décidé par Garmin, appareil par appareil

Précision du partenaire : pour une app installée depuis le store, **Garmin donne à
l'app un nom de fichier unique, différent sur chaque appareil**, et c'est Garmin qui
le gère ; le journal doit être créé **avec ce nom-là** (celui du `.PRG` posé sur cet
appareil). Sur l'Explore du 2/12 : `GC2H3536.PRG` → journal `LOGS\GC2H3536.txt` ;
l'Epix aura un autre nom. La règle du SDK (« les fichiers de journal ne sont pas
créés automatiquement ») reste vraie — seul le nom change. §48 laissait entendre que
le fichier était apparu seul : c'est ici qu'il faut le lire.

### Ce qui reste ouvert

Une sortie **vélo réel** (valeurs non synthétiques, et `Motor Power`), et l'Epix
**avec** le champ installé — la sortie de l'Epix du 2/12 est un témoin négatif
côté définitions, mais une preuve côté réception ANT+.


## 50. Test inverse : l'Epix émet, l'Edge reçoit — et l'Edge e-bike ne peut pas appairer le canal puissance (2026-12-02, 20:01)

Configuration déclarée par le partenaire : **Epix** profil vélo électrique, MGU Dashboard
installé, **mode démo**, **pont activé** ; **Edge** sans MGU Dashboard, un capteur LEV
appairé, pas de capteur puissance — limitation intentionnelle de Garmin sur ce produit.
Les deux fichiers jugés sont dans le sandbox. Identification par
`file_id.serial_number` : `25271439096_ACTIVITY.fit` = **l'Epix** (serial 3471544025),
`25271447842_ACTIVITY.fit` = **l'Edge** (serial 3341517819, même fichier que
`E:\GARMIN\Activities\2026-12-02-20-01-45.fit`). Les deux sessions portent le même
`time_created` à 2 s près (19:01:41 et 19:01:45, horloge des appareils) : c'est la même
sortie, mesurée des deux côtés.

### L'Epix avec le champ installé : P4 obtenu aussi sur ce modèle

11 définitions sur 11, `application_id` réel, `application_version` 12, 149 records avec
valeurs : `Cyclist Power` 120…249 W, `Cadence` 73…90, `Assistance` 1…4, `Battery`
79…80 %, `Range` 68…75 km ; session et lap `Avg Power` 180 / `Avg Cadence` 82 /
`Min Battery` 79. `Motor Power` à zéro, comme attendu en démo (§48). L'item « l'Epix
avec le champ » est donc fermé ; seul le vélo réel reste ouvert.

L'Epix, lui, n'enregistre **aucun** `power`/`cadence` natif : il n'a pas de capteur
puissance appairé, et son profil ne prend pas le nôtre — ses seules puissances sont nos
champs développeur. C'est le miroir exact du test précédent, où l'Epix récepteur
enregistrait du natif sans nos champs.

### L'Edge reçoit le LEV émis par l'Epix

Le fichier de l'Edge ne porte aucune définition (attendu : pas de champ sur ses écrans)
mais son `device_info` déclare un appareil **`antplus_device_type: light_electric_vehicle`,
`serial_number: 5101`** — notre numéro d'appareil — et ses 18 records portent deux champs
que fitparse ne nomme pas, **117 et 118**, à `69…74` et `79…80`. La démo de l'Epix
émettait pendant la même fenêtre `Range` 68…75 km et `Battery` 79…80 %.

Ce qui est établi et ce qui ne l'est pas :

* **Établi** : l'Edge a appairé un appareil ANT+ de type LEV portant le numéro **5101**,
  que seule notre app émet (page 0x51, `AntPages.productPage`), et il a enregistré les
  deux valeurs de ce signal dans ses propres champs de record. Le pont est donc reçu et
  exploité par un appareil qui n'exécute pas notre code.
* **Établi aussi** : ce signal ne vient pas de l'Edge lui-même. Son journal ne montre
  aucune ligne `HB` pendant la sortie (la dernière initialisation date de 19:59, avant le
  départ), et un émetteur ne reçoit pas sa propre émission.
* **Détail corroborant, pas la preuve** : les valeurs 69…74 et 79…80 correspondent à celles
  que la démo de l'Epix émettait minute par minute. Comme ces valeurs sont synthétiques et
  tournent toujours autour des mêmes ordres de grandeur, elles confirment sans l'établir.

Deux choses à retenir, mesurées :

* **Sur le profil e-bike d'un Edge, le canal `bike_power` ne peut pas être appairé**
  (confirmé par le partenaire : limitation Garmin assumée sur ce produit). L'Edge n'a
  donc enregistré **ni puissance ni cadence** — `avg_power` et `avg_cadence` absents de sa
  session — alors même que notre canal BP était ouvert du côté de l'Epix. Le LEV, lui,
  est accepté et ses données (batterie, autonomie) entrent dans les champs standards de
  l'Edge. Autrement dit : **l'utilité du pont dépend du profil du récepteur**, pas de son
  modèle — sur un Edge en profil e-bike, le pont ne peut apporter que le LEV.
* Un récepteur qui n'a pas le champ reste **témoin négatif côté définitions** et **preuve
  côté réception ANT+** : les deux rôles sont complémentaires, les deux tests sont à refaire
  tels quels après un changement de `AntPages`/`AntBridge`.

### Observation annexe, non expliquée et sans effet mesuré

L'émetteur (l'Epix) déclare dans son propre `.fit` un `device_info`
`antplus_device_type: bike_power` **sans `serial_number` ni `product`** — ce que
déclare un émetteur qui s'écoute lui-même, probablement. À comparer avec le fichier du
test précédent, où l'Epix récepteur déclarait le même type avec `serial_number: 5101` et
`product: 21553`. Rien n'en dépend ici ; à savoir avant d'interpréter un `device_info`
comme preuve d'émission : **le `serial_number` est ce qui attribue le signal**, pas le type.

Le journal de l'Edge portait aussi une brève initialisation (`APP s4 demo=true
bridge=true`, un seul `HB t=32`, `sent=3`) juste avant cette sortie, sans que le champ
soit aux écrans de l'activité enregistrée — et le `.fit` de cette activité ne porte
aucune définition. Cohérent avec §46 : un datafield ne contribue que s'il est dans les
écrans de l'activité ; son appariement ANT+ peut, lui, avoir eu lieu avant.


## 51. Décision du partenaire : la configuration deux appareils est documentée dans les QUICKSTART (2026-12-02)

À la question ouverte du §50 (« dire ou non la limite du profil e-bike aux
utilisateurs ? »), le partenaire répond : **oui, documenter toutes les
particularités**, et en donne la trame en 5 points, reprise mot pour mot dans
`docs/QUICKSTART-FR.md` et `docs/QUICKSTART-EN.md` (nouvelle section
« Utiliser deux appareils (avec le pont ANT+) ») :

1. deux appareils Garmin **de la liste des appareils pris en charge** ;
2. MGU Dashboard installé **sur un seul des deux** — sinon conflit ;
3. configurer le champ de données et le démarrer (le pont est désactivé par
   défaut, §47 — l'activer dans les réglages) ;
4. sur l'autre appareil, **connecter les deux capteurs** LEV et puissance ;
   mentionner que **les capteurs de puissance ne sont pas pris en charge sur
   les appareils d'entrée de gamme Garmin** (exactement ce que §50 a mesuré
   sur l'Edge Explore en profil e-bike : appairage `bike_power` refusé) ;
5. sur ce second appareil, démarrer une activité et **configurer les champs
   natifs Garmin** que l'on veut voir.

Point 2, corrigé le jour même par le partenaire : j'avais écrit que le
conflit « installé des deux côtés » n'était pas observé et j'avais proposé
un mécanisme ANT+ (numéro fixé à 5101, deux émissions au même numéro).
**Faux sur les deux points.** Le conflit **a été observé le 2/12**, et il
est **côté Bluetooth, pas ANT+** : les deux appareils installés tentent de
se connecter au vélo en BLE simultanément et la communication devient
instable. Le vélo (liaison Pinion/Sigma) n'accepte donc pas deux connexions
BLE stables à la fois — c'est d'ailleurs ce qui donne tout son sens à
l'architecture : **un seul appareil connecté en BLE au vélo, le pont ANT+
partageant les données avec les autres**. Le scénario « deux émissions
ANT+ au même numéro 5101 » n'a jamais été observé et n'a plus de portée
sur ce conflit. Consigné dans les deux QUICKSTART sous « observé ».

Question §50 fermée ; rien de technique n'a changé — documentation seule.


## 52. Sorties vélo réel : P4 prouvé avec valeurs réelles, `Motor Power` enfin mesuré, pont reçu par l'Epix en emtb (2026-12-04, mesure)

Deux sorties vélo réel, même configuration que §49 : **Edge avec le champ (install store) +
pont activé, émetteur** ; **Epix profil VTT électrique (emtb), récepteur, sans le champ**.
Quatre copies Connect dans le sandbox. Identification par `file_id.serial_number` (3341517819
= Edge, 3471544025 = Epix) : Edge = `25287564274_ACTIVITY.fit` (sortie 1, 09:16) et
`25287568512_ACTIVITY.fit` (sortie 2, 10:56) — mêmes octets que les `.fit` locaux de
`E:\GARMIN\Activities` ; Epix = `25286834928_ACTIVITY.fit` et `25287554991_ACTIVITY.fit`.

### Côté Edge : `tools/fit-fields-check.py` rend **code 0 pour la première fois**

11 définitions sur 11, `application_id` réel, et **toutes les valeurs sont réelles**, plus
synthétiques : `Cyclist Power` 10…340 / 10…400 W, `Cadence` 1…113 / 1…129, `Motor Power`
**458 valeurs, 10…540 W** (sortie 1) — le champ que le démo ne pouvait pas prouver (§48)
l'est enfin — `Battery` 96…100 %, `Range` 82…86 km, session/lap `Avg Power` 71 / 89.
**Item 14(a) fermé : P4 est prouvé de bout en bout avec des valeurs de vélo réel.**

Observation expliquée par le partenaire le jour même : la sortie 2 a été faite
**moteur coupé sauf au départ** — assistance à peine sollicitée. D'où les peu d'échantillons
non nuls `Assistance` (18, tous =1), `Motor Power` (10) et `Range` (19, tous =149) : le
comptage de l'outil ignore les zéros, et un moteur coupé lit zéro filtre-à-filtre. Les
définitions sont toutes là et les autres champs pleins (652 `Cyclist Power`, 749 `Battery`) :
rien de cassé dans la chaîne, le profil des valeurs suit l'usage réel du vélo.

### Côté Epix : le profil emtb accepte les deux canaux

Aucune définition (attendu, pas de champ), mais `device_info` avec **`bike_power` ET
`light_electric_vehicle`, `serial_number: 5101`** — et du natif plein : session 1 `avg_power`
67 / `max_power` 292, `avg_cadence` 82 / `max_cadence` **113** ; session 2 `avg_power` 85 /
369, `max_cadence` **129**. Cela confirme que la limitation du §50 (appairage `bike_power`
refusé) est propre au **profil e-bike de l'entrée de gamme**, pas au concept : le même
appareil qui recevait déjà nos signaux en natif le 2/12 (§49) les appaire et les nomme
(`product: 21553`) en profil emtb.

### Confrontation seconde par seconde des deux enregistrements

La **cadence colle** : 91 % et 92 % des paires temporelles à ±2 tours/min, et le
`max_cadence` des deux fichiers est exactement égal (113/113, 129/129). La **puissance ne
colle pas au dixième** (31…41 % à ±2 W), **et c'est voulu, c'est dans le code** : le pont
émet une **moyenne glissante de 3 s** (`_model.powerW3s`, `AntBridge.mc:381-399` — un vrai
capteur tient une moyenne ; la Table 8-1 porte la force appliquée), l'écran et le champ
développeur gardent l'instantané. Réchauffer la série instantanée de l'Edge par une fenêtre
de 3 s fait monter la concordance (41→54 %, 31→46 %) sans atteindre la cadence — chaque
appareil date ses records à sa main et le récepteur lisse aussi. Aux extrémités longues
(moyennes de session), les deux fichiers disent la même sortie : 71 vs 67 W et 89 vs 85 W
(±5 %). Le partenaire juge l'ensemble cohérent à l'usage ; les chiffres le sont.

Le sandbox `C:\Users\greg\git\ebike-sandbox` a été **supprimé le 4/12** sur accord du
partenaire (item 12 du strip de publication : répertoire de travail, jamais committé ; il
portait aussi un dépôt git local d'archives de mesures, sans remote). Une archive complète
est gardée dans `C:\Users\greg\AppData\Local\Temp\opencode\ebike-sandbox-archive-2026-12-04.zip`
(5,7 Mo, temporaire — à purger comme le reste). Les fichiers `.fit` cités par chemin dans ce
dossier ne sont donc plus sur disque ; les activités Garmin restent téléchargeables depuis
Garmin Connect.
