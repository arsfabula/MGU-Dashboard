import Toybox.Lang;
import Toybox.Test;

//! ---------------------------------------------------------------------------
//! Identité des deux canaux et mise en page des trames, sans état : ces
//! fonctions ne lisent rien de l'appareil, donc leurs tests n'ont pas besoin du
//! radio.  Portées du banc v0.0.5 (ebike-sandbox probe-datafield-ant/
//! Pages.mc), vérifiées octet par octet sur le .FIT de l'epix (sortie n° 3,
//! 2026-11-26).  Tables : docs/ANT-PROFILES.md §2/§3 (pages 0x10/0x50/0x51 =
//! Bicycle Power 5.1 Tables 8-1/5-17/5-18 ; LEV = lev.txt Tables 5-2/5-4/5-5/
//! 5-6/5-7/5-8/5-10).
//!
//! L'identité fabricant/modèle reprise du banc n'est pas un copier-coller
//! paresseux : le .FIT doit montrer les mêmes champs manufacturer/product que
//! la preuve déjà faite, seuls les numéros d'appareil sont ceux du produit.
//! ---------------------------------------------------------------------------

// Deux appareils distincts, et surtout des numéros qui ne sont pas ceux que le
// réseau du vélo occupe déjà. D6 fixait 252/253 (les numéros par défaut des
// profils) ; la campagne du 2026-11-27 en a mesuré le prix : rd = n et rf = n à
// 4,05 trames/s sur nos deux canaux (une page reçue pour chaque page émise), à
// 30 cm comme au poignet — un tiers émetteur tient ces deux numéros avec nous
// (événement RF code 3, identifiant étendu 0x02185190 ; la sortie 3 l'avait
// attribué au moyeu du vélo, ce n'est pas prouvé, et ce n'est pas le FD6D, dont
// le serial est 3341517819). Deux maîtres sur le même (device number, device
// type) se partagent le temps radio : c'est pour cela que 252/253, les numéros
// par défaut des profils, sont exclus. Le profil Bicycle Power 5.1 le demande
// textuellement (Device Number : « It is imperative that the implementation
// allow for a unique device ID »).
//
// En revanche l'idée que nos deux canaux devaient porter des numéros
// DIFFÉRENTS est mesurée fausse : le fichier d'un système e-bike dont la montre
// enregistre la puissance ET le LEV (logs/19169341580_ACTIVITY.fit,
// docs/HANDOFF-ANT-BRIDGE.md §16) déclare le même numéro 19847 sur le canal
// type 11 et sur le canal type 20. L'identité est commune aux deux profils ;
// l'identifiant ANT reste distinct parce que le type d'appareil diffère. Le
// nombre lui-même reste une valeur fixe et libre ; sa règle de fabrique (fixe,
// ou dérivé d'un identifiant d'appareil) se tranche à la publication.
//! Banc H10 (docs/HANDOFF-ANT-BRIDGE.md §27) : 4661 est le numéro que la
//! sortie n° 2 s'était vu attribuer sans conflit CONNU. Le banc H9 (même
//! protocole, vélo sur pied d'atelier) prouve qu'un autre émetteur parle soit
//! notre identité soit la montre n'écoute pas nos octets : une valeur posée
//! constante de 200 W n'apparaît jamais à l'enregistrement quand le vélo est
//! sous tension. Numéro de banc totalement libre, identité commune conservée.
const NUMBER_BP = 5101;
const NUMBER_LEV = 5101;
const TYPE_BP = 11;
const TYPE_LEV = 20;

// 8182 pour Bicycle Power (Table 5-2 du profil : « all receivers shall use the
// 8182 period »), 8192 pour LEV (Table 4-2).  DeviceConfig.DEFAULT_MESSAGE_PERIOD
// vaut 8192 : un seul défaut commun donnerait un capteur de puissance hors
// profil, et c'est précisément le piège que ces deux constantes séparent.
const PERIOD_BP = 8182;
const PERIOD_LEV = 8192;

//! Campagne de réception (phase B) : à true, le second canal n'est jamais
//! demandé, et notre empreinte sur le RF 57 retombe de 8 trames/s a 4 — c'est
//! le seul levier qui soit a nous, les deux profils imposent le canal 57 et le
//! Bicycle Power impose 8182 ([SD_0003]).  Le produit livre false : les pages
//! LEV portent la batterie et l'autonomie a la montre.  Le test le verrouille.
const LEV_DISABLED = false;

const RF_CHANNEL = 57;
const TX_TYPE = 0x05;
const INVALID = 0xFF;

// Clé du réseau géré ANT+, en 64 et en 128 bits (même clé, complétée de zéros) :
// c'est la combinaison qui a fait appairer l'epix.
const NETWORK_KEY_64 = [0xB9, 0xA5, 0x21, 0xFB, 0xBD, 0x72, 0xC3, 0x45];
const NETWORK_KEY_128 = [0xB9, 0xA5, 0x21, 0xFB, 0xBD, 0x72, 0xC3, 0x45, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00];

// Identité du capteur émis, celle prouvée sur l'appareil.
const MANUFACTURER_ID = 1;
const MODEL_NUMBER = 0x5431;
const HW_REVISION = 1;
const SW_REVISION = 1;

// Champs non exercés par le pont : « non disponible » selon les tables.
const TEMP_UNKNOWN = 0x00;
const TRAVEL_NONE = 0x00;
const SYSTEM_NONE = 0x00;
const GEAR_NONE = 0x00;
const ERROR_NONE = 0x00;

// Réessai d'un canal fermé : une tentative tous les 5 battements du pont,
// jamais à chaque battement.  Un battement = une trame BLE entrante OU un
// cycle de dessin passé la garde de pompage (mesuré 2026-11-27 : le FD6D
// notifie à 5,75/s en roue et ~0,4/s une fois immobile — sans seconde source,
// le pont se taisait avec le vélo).
const RETRY_FRAMES = 5;

// Garde partagée des deux sources de battement : jamais deux battements à
// moins de ce délai.  250 ms, la période des canaux (PERIOD_BP 8182 et
// PERIOD_LEV 8192 ticks de 1/32768 s ≈ 1/4 s) : pomper plus vite que la
// période n'émet aucune page de plus.  Le cycle de dessin (~1/s mesuré) ne
// fait alors rien quand le BLE coule (5,75/s) et prend le relais quand le
// vélo se tait (~0,4/s).
const PUMP_MIN_MS = 250;

//! Instrumentation temporaire (monture de campagne, retiree une fois la
//! question de la reception fermee) : une ligne d'etat complete, avec les
//! compteurs radio par canal, toutes les 10 s.  Le journal de l'appareil
//! tourne a ~5 ko : 10 s est le pas le plus court qui tienne dans les deux
//! fichiers pour une epreuve de 4 minutes, et c'est ce qui donne assez de
//! points pour lire une sortie contre le .FIT d'une montre qui enregistre a
//! 1 Hz.  30 s avant la campagne de reception (sortie du 2026-11-27).
const HB_MS = 20000;

//! Banc de la phase E (docs/HANDOFF-ANT-BRIDGE.md §13), pas produit : wattage
//! fixe posé sur la page 0x10 à la place de ce que dit le vélo.  -1 = éteint.
//! Ce qui l'a demandé est mesuré le 2026-11-27 avec des numéros uniques : la
//! montre ne voyait plus QUE notre pont (produit 21553, type 11 n° 4660), sa
//! cadence suivait la nôtre à 1,04 et sans aucun trou sur 71 s, mais elle
//! enregistrait 16-19 W là où nos octets portaient 40-80 W (rapport médian
//! 0,24, corrélé 0,86).  Une valeur connue est la seule façon de séparer « la
//! montre sait lire cette page » de « nos données varient et tombent à 0 ».
//! À remettre à -1 dans le commit de dépouillement, avec HB_MS. Éteint pour le
//! banc H (§19) : le mode démo fournit déjà une série connue et VARIANTE
//! (sinus 100-260 W, période ~44 s), bien plus discriminante qu'une constante.
//! Banc H9 (§26) : rallumé à 200 W CONNUS, comportement produit (BLE actif),
//! pédalier tourné à la main vélo sur pied d'atelier — le facteur ~1/4 ne
//! dépendre que de la présence BLE est exactement ce que ce banc juge.
const TEST_WATTS = 200;

//! Banc P1 (§38), pas produit : la sémantique de la page 0x10.  Vrai = conforme
//! à la Table 8-1 — compteur d'événements incrémenté PAR TOUR DE PÉDALIER et
//! couple cumulé/instantané en unités 1/32 N·m ; le profil ANT+ calcule la
//! puissance moyenne à partir de ces champs (formules 5-8).  Faux = notre hack
//! « power only » historique — compteur incrémenté par page et octets 4-7 en
//! joules/watts bruts, accepté par certaines montres, jamais par d'autres.
//! Le banc H17 juge la différence ; faux = retour exact au comportement H13.
const CUM_SPEC = true;

//! Banc H18 (dossier §39), pas produit : avec le mode conforme actif, que
//! portent les octets 6-7 ?  H17 a montré que la montre, même pendant le flux
//! BLE, accepte désormais nos pages et Lit ces octets COMME DES WATTS (elle a
//! enregistré notre couple de 1/32 N.m tel quel : médiane power×cadence =
//! 61 285 pour 61 120 attendus).  Vrai = watts aux octets 6-7 (le lecture
//! « power only » que la montre applique, et que le Kenevo de référence
//! suivait) ; faux = couple instantané conforme (comportement H17).  Si vrai
//! donne ~200 W constants pendant le flux, c'est la forme produit définitive.
const BP_WATTS_FIELD = true;

//! Banc H19 (dossier §40), pas produit : l'echelle du champ cumule.  H18 a
//! prouve que pendant le flux la montre ne lit PAS les octets 6-7 (ils
//! portaient 200 constants, elle a ecrit ~660, et 0 a l'arret) : elle calcule
//! a partir du RAPPORT difference cumulee / difference d'evenements, en LSB
//! bruts.  Vrai = cumuler des « watts-tour » (le pas est watts x evenements
//! exacts) pour que ce rapport rende directement les watts.  Faux = l'echelle
//! conforme 1/32 N.m du profil (comportement H17/H18).
const CUM_WATTREV = true;

class AntPages {
    //! Common Page 16 (0x10), Table 8-1 : compteur d'événement sur 7 bits
    //! (bit 7 = Pedal Differentiation, non supporté), octet 2 réservé à 0xFF
    //! faute de répartition gauche/droite, cadence en 1/tpm, et deux u16 petit
    //! boutien dont le sens dépend du banc $.CUM_SPEC : couple cumulé et
    //! couple instantané en 1/32 N·m (conforme), ou « joules » et watts bruts
    //! (notre hack power-only — cf. AntBridge.emitBpPower).  Une cadence
    //! inconnue est le 0xFF invalide de la table ; les deux u16 n'ont PAS de
    //! marqueur invalide, donc une valeur absente s'écrit 0 (« on ne pédale
    //! pas ») — mesuré sans effet sur le hack, le récepteur intégrait son
    //! propre total.  Le mise en page est la même dans les deux modes.
    public static function bpPowerPage(eventCount as Number, cadenceRpm as Number?, cumField as Number, instantField as Number?) as Array<Number> {
        var cad = cadenceRpm;
        if (cad == null) {
            cad = $.INVALID;
        }
        var w = instantField;
        if (w == null) {
            w = 0;
        }
        var cum = cumField;
        if (cum == null) {
            cum = 0;
        }
        return [
            0x10,
            eventCount & 0x7F,
            $.INVALID,
            cad & 0xFF,
            cum & 0xFF,
            (cum >> 8) & 0xFF,
            w & 0xFF,
            (w >> 8) & 0xFF
        ];
    }

    //! Common Page 80 (0x50) - Manufacturer's Identification, Table 5-17.
    public static function bpManufacturerPage() as Array<Number> {
        return [
            0x50,
            $.INVALID,
            $.INVALID,
            $.HW_REVISION,
            $.MANUFACTURER_ID & 0xFF,
            ($.MANUFACTURER_ID >> 8) & 0xFF,
            $.MODEL_NUMBER & 0xFF,
            ($.MODEL_NUMBER >> 8) & 0xFF
        ];
    }

    //! Common Page 81 (0x51) - Product Information, Table 5-18.  Le numéro de
    //! série de 32 bits est le numéro d'appareil du canal : c'est ainsi que
    //! device_info.serial_number du .FIT portera 252.
    public static function bpProductPage() as Array<Number> {
        return productPage($.NUMBER_BP);
    }

    //! La même page pour l'autre canal : le série est le numéro d'appareil,
    //! donc le LEV porte 253 et le .FIT nomme les deux appareils.
    public static function productPage(serial as Number) as Array<Number> {
        return [
            0x51,
            $.INVALID,
            $.INVALID,
            $.SW_REVISION,
            serial & 0xFF,
            (serial >> 8) & 0xFF,
            (serial >> 16) & 0xFF,
            (serial >> 24) & 0xFF
        ];
    }

    //! LEV Data Page 1 - Speed & System Information 1 (Table 5-2).  travelMode
    //! est le niveau d'assistance sur 3 bits (Table 5-4 : 000 = assist off),
    //! placé aux bits 5-3 ; speedDkm est en 1/0,1 km/h, une vitesse absente
    //! vaut 0 (valeur valide, pas d' marqueur invalide sur ce champ).
    public static function levSpeedSystem1Page(travelMode as Number, speedDkm as Number?) as Array<Number> {
        var sp = _u12(speedDkm);
        return [
            0x01,
            $.TEMP_UNKNOWN,
            (travelMode & 0x07) << 3,
            $.SYSTEM_NONE,
            $.GEAR_NONE,
            $.ERROR_NONE,
            sp[0],
            sp[1]
        ];
    }

    //! LEV Data Page 2 - Speed & Distance (Table 5-8) : odomètre 3 octets
    //! /0,01 km, autonomie restante 1,5 octet /1 km, vitesse comme page 1.
    //! Un champ absent s'écrit 0.
    public static function levSpeedDistancePage(odometerDkm as Number?, rangeKm as Number?, speedDkm as Number?) as Array<Number> {
        var sp = _u12(speedDkm);
        var rg = _u12(rangeKm);
        var odo = odometerDkm;
        if (odo == null) {
            odo = 0;
        }
        return [
            0x02,
            odo & 0xFF,
            (odo >> 8) & 0xFF,
            (odo >> 16) & 0xFF,
            rg[0],
            rg[1],
            sp[0],
            sp[1]
        ];
    }

    //! LEV Data Page 3 - Speed & System Information 2 (Table 5-10) : état de
    //! charge sur les bits 6-0 avec bit 7 = alerte batterie vide, mode de marche
    //! commun aux pages 1 et 3, % d'assistance, et la vitesse.  Un champ absent
    //! s'écrit 0.
    public static function levBatteryStatePage(socPercent as Number?, assistPercent as Number?, travelMode as Number, speedDkm as Number?) as Array<Number> {
        var sp = _u12(speedDkm);
        var soc = socPercent;
        if (soc == null) {
            soc = 0;
        }
        var ass = assistPercent;
        if (ass == null) {
            ass = 0;
        }
        return [
            0x03,
            soc & 0x7F,
            (travelMode & 0x07) << 3,
            $.SYSTEM_NONE,
            $.GEAR_NONE,
            ass & 0xFF,
            sp[0],
            sp[1]
        ];
    }

    //! Champs sur 1,5 octet (12 bits, maximum 4095) avec le nibble haut réservé
    //! à 0xF, comme l'exigent les Tables 5-2/5-8/5-10.  Nommé _u12, pas _u15 :
    //! « 1,5 octet » n'est pas « 15 bits », et la borne est bien 4095.
    private static function _u12(value as Number?) as Array<Number> {
        var v = value;
        if (v == null) {
            v = 0;
        }
        if (v < 0) {
            v = 0;
        }
        if (v > 4095) {
            v = 4095;
        }
        return [v & 0xFF, ((v >> 8) & 0x0F) | 0xF0];
    }
}

//! ---------------------------------------------------------------------------
//! Calendrier des pages, pur et sans état : il ne connaît que le rang de la
//! trame dans le canal.  Les règles de periodicité viennent des tables 7-3
//! (Bicycle Power) et 4-2/§ rotation (LEV) ; la phase d'identité à l'ouverture
//! vient de la sortie n° 3 du banc (un récepteur fige au démarrage de son
//! activité ce qu'il enregistre — la page fabricant doit être la première
//! trame après chaque ouverture du canal).
//! ---------------------------------------------------------------------------

class AntSchedule {
    //! Bicycle Power : cycle de 121 trames — 0x50 au rang 0, 0x51 au rang 1,
    //! la page principale 0x10 ailleurs.  C'est le cycle le plus long qui
    //! respecte « principale >= 1 sur 9 » et « communes >= 1 sur 121 »
    //! (Table 7-3, bicycle-power-5.1.txt:1066).
    public static function bpPageAt(sinceOpen as Number) as Number {
        var n = sinceOpen;
        if (n < 0) {
            n = 0;
        }
        var slot = n % 121;
        if (slot == 0) {
            return 0x50;
        }
        if (slot == 1) {
            return 0x51;
        }
        return 0x10;
    }

    //! LEV : cycle de 4 périodes (lev.txt:549-584) — pages 1, 2, 3 puis la
    //! 4e période réservée aux pages communes, 0x50 et 0x51 en alternance.
    //! C'est ce qui identifie le canal LEV, que la sonde n'émettait pas.
    //! Avant le cycle : fabricant au rang 0, produit au rang 1.
    public static function levPageAt(sinceOpen as Number) as Number {
        var n = sinceOpen;
        if (n < 0) {
            n = 0;
        }
        if (n == 0) {
            return 0x50;
        }
        if (n == 1) {
            return 0x51;
        }
        var k = n - 2;
        var slot = k % 4;
        var cycle = (k - slot) / 4;
        if (slot == 0) {
            return 1;
        }
        if (slot == 1) {
            return 2;
        }
        if (slot == 2) {
            return 3;
        }
        return cycle % 2 == 0 ? 0x50 : 0x51;
    }

    //! Un canal fermé par la pile radio reste « OPEN » localement sans ce
    //! décodage : émission muette, aucun réessai jamais.  Trame relevée au
    //! banc (AntBpTest.mc:260-266, journal v0.0.9) : messageId 0x40,
    //! payload[0] = 0x01 (événement RF), payload[1] = code ANT ; 7 =
    //! CHANNEL_CLOSED.  Les accus de configuration (0x42, 0x45) et
    //! d'émission (code 1) ne ferment rien.
    public static function channelClosed(messageId as Number?, payload as Array<Number>) as Boolean {
        if (messageId == null || messageId != 0x40) {
            return false;
        }
        return payload.size() > 1 && payload[0] == 0x01 && payload[1] == 7;
    }

    //! Réessai d'acquisition : au plus une tentative tous les RETRY_FRAMES
    //! battements.  Le compteur de battements est commun aux deux sources
    //! (trame BLE, cycle de dessin) — jamais l'une en plus de l'autre.
    public static function retryDue(frame as Number, lastTry as Number) as Boolean {
        return frame - lastTry >= $.RETRY_FRAMES;
    }

    //! Le second canal est-il demande ?  Jamais avant que le premier soit tenu
    //! (mesuré à la sortie n° 2 du banc : les deux à la fois, c'est un seul
    //! qui est accordé), et jamais pendant la phase B de la campagne de
    //! réception, où c'est notre propre empreinte sur le RF 57 que l'on mesure.
    public static function levAllowed(channelOpen as Boolean, disabled as Boolean) as Boolean {
        return channelOpen && !disabled;
    }

    //! Le battement de secours est-il dû ?  Garde unique partagée par les deux
    //! entrées du pompage (AntBridge.onBleFrame / onIdleBeat) : le BLE à son
    //! débit réel (5,75/s mesuré) n'est jamais ralenti, le dessin ne double
    //! jamais le débit.  now < dernier battement = rebouclage du timer
    //! (~24,8 j) : le pompage est dû, jamais bloqué par une attente négative.
    public static function pumpDue(now as Number, lastBeatMs as Number) as Boolean {
        if (now < lastBeatMs) {
            return true;
        }
        return now - lastBeatMs >= $.PUMP_MIN_MS;
    }

    //! Battement de la ligne d'instrumentation (temporaire) : même règle de
    //! rebouclage que pumpDue, jamais une attente négative.
    public static function hbDue(now as Number, lastHbMs as Number) as Boolean {
        if (now < lastHbMs) {
            return true;
        }
        return now - lastHbMs >= $.HB_MS;
    }

    //! Accusé d'émission : trame 0x40 taggée événement RF (0x01) de code 1.
    //! C'est la réponse la plus fréquente du radio — elle ne doit pas
    //! inonder le journal ; la fermeture (code 7) a son propre chemin, et
    //! tout le reste est une surprise à lire.
    //! Le code de l'evenement RF d'une reponse du radio : 0x40 taggee 0x01,
    //! sinon null.  Le code 1 confirme l'emission, le 7 ferme le canal (deja
    //! traite par channelClosed), le 3 est celui que le journal de la sortie du
    //! 2026-11-27 portait 116 fois sur le canal BP et 61 sur le LEV.  Rien
    //! d'autre n'a de code : une reponse de configuration (0x02, 0x42, 0x45)
    //! n'est pas une emission et ne doit rien compter.
    public static function rfEventCode(messageId as Number?, payload as Array<Number>) as Number? {
        if (messageId == null || messageId != 0x40) {
            return null;
        }
        if (payload.size() < 2 || payload[0] != 0x01) {
            return null;
        }
        return payload[1];
    }

    //! Une page recue sur notre canal : 0x40 dont le premier octet n'est pas le
    //! tag d'evenement RF, donc pas une reponse a ce que nous avons emis.  Une
    //! telle trame porte le numero de page de l'emetteur — 0x4E (LEV Main Page)
    //! et 0x41 (Extended ID) ont ete lues sur nos deux canaux pendant la
    //! sortie : un autre appareil ANT+ occupe le RF 57 avec nous.
    public static function isForeignPage(messageId as Number?, payload as Array<Number>) as Boolean {
        if (messageId == null || messageId != 0x40) {
            return false;
        }
        return payload.size() > 1 && payload[0] != 0x01;
    }
}

//! ---------------------------------------------------------------------------
//! Tests de mise en page et de calendrier, octet par octet.  Une page mal
//! ordonnée n'est pas un plantage : c'est un capteur que la montre nomme mal,
//! ou des watts absents du .FIT.  Ports de la suite du banc verrouillés ici.
//! ---------------------------------------------------------------------------

(:test)
function bpPowerPageLayoutTest(logger as Test.Logger) as Boolean {
    var p = $.AntPages.bpPowerPage(3, 60, 300, 140);
    Test.assertEqualMessage(8, p.size(), "8-byte frame");
    Test.assertEqualMessage(0x10, p[0], "Power Only page number");
    Test.assertEqualMessage(3, p[1] & 0x7F, "update event count on 7 bits");
    Test.assertEqualMessage(0, p[1] & 0x80, "bit 7 Pedal Differentiation unsupported");
    Test.assertEqualMessage(0xFF, p[2], "no left/right split");
    Test.assertEqualMessage(60, p[3], "cadence in rpm");
    Test.assertEqualMessage(300, p[4] + (p[5] << 8), "cumulative field u16 LE (J or 1/32 N.m.rad)");
    Test.assertEqualMessage(140, p[6] + (p[7] << 8), "instantaneous field u16 LE (W or 1/32 N.m)");
    return true;
}

(:test)
function bpPowerPageWrapsTest(logger as Test.Logger) as Boolean {
    // The event counter is 7 bits: at 128 it restarts at 0, never into the
    // reserved bit. The joule counter wraps at 16 bits (measured: a receiver
    // integrates total power itself and ignores this field anyway).
    var p = $.AntPages.bpPowerPage(128, 95, 65536, 65535);
    Test.assertEqualMessage(0, p[1] & 0x7F, "counter never past 127");
    Test.assertEqualMessage(0, p[1] & 0x80, "and nothing in the reserved bit");
    Test.assertEqualMessage(0, p[4] + (p[5] << 8), "cumulative 65536 wraps to 0");
    Test.assertEqualMessage(65535, p[6] + (p[7] << 8), "65535 W fits the two bytes");
    return true;
}

(:test)
function bpPowerPageInvalidTest(logger as Test.Logger) as Boolean {
    // Cadence has a spec invalid marker (Table 8-1: 0xFF); the u16 force
    // fields have none, so a missing power is sent as 0 W (not pedalling).
    var p = $.AntPages.bpPowerPage(9, null, 100, null);
    Test.assertEqualMessage(0xFF, p[3], "null cadence is the invalid marker");
    Test.assertEqualMessage(100, p[4] + (p[5] << 8), "the joule counter is still ours");
    Test.assertEqualMessage(0, p[6] + (p[7] << 8), "null watts is 0 W");
    return true;
}

(:test)
function bpManufacturerPageTest(logger as Test.Logger) as Boolean {
    var p = $.AntPages.bpManufacturerPage();
    Test.assertEqualMessage(8, p.size(), "8-byte frame");
    Test.assertEqualMessage(0x50, p[0], "Manufacturer ID common page");
    Test.assertEqualMessage(0xFF, p[1], "byte 1 reserved 0xFF");
    Test.assertEqualMessage(0xFF, p[2], "byte 2 reserved 0xFF");
    Test.assertEqualMessage(1, p[3], "hardware revision");
    Test.assertEqualMessage(1, p[4] + (p[5] << 8), "manufacturer Garmin = 1, little endian");
    Test.assertEqualMessage(0x5431, p[6] + (p[7] << 8), "model 0x5431, the identity proved on hardware");
    return true;
}

(:test)
function bpProductPageTest(logger as Test.Logger) as Boolean {
    var p = $.AntPages.bpProductPage();
    Test.assertEqualMessage(8, p.size(), "8-byte frame");
    Test.assertEqualMessage(0x51, p[0], "Product ID common page");
    Test.assertEqualMessage(0xFF, p[1], "byte 1 reserved 0xFF");
    Test.assertEqualMessage(0xFF, p[2], "byte 2 reserved 0xFF");
    Test.assertEqualMessage(1, p[3], "software revision");
    // The 32-bit serial is the channel's ANT-id: this is how the epix writes
    // device_info.serial_number = <device number> in the .FIT (measured with
    // 252 before the numbers were made unique, 2026-11-27). Depuis la phase F
    // les deux canaux portent le même numéro, comme le système e-bike de
    // référence (§16 du dossier) : ce test épingle la valeur, pas l'écart.
    Test.assertEqualMessage(4661, p[4] + (p[5] << 8) + (p[6] << 16) + (p[7] << 24),
        "serial = device number, u32 little endian");
    return true;
}

(:test)
function levSpeedSystem1PageTest(logger as Test.Logger) as Boolean {
    var p = $.AntPages.levSpeedSystem1Page(1, 255);
    Test.assertEqualMessage(8, p.size(), "8-byte frame");
    Test.assertEqualMessage(0x01, p[0], "Speed & System Information 1");
    Test.assertEqualMessage(0x00, p[1], "temperature unknown = 0x00 (Table 5-3)");
    Test.assertEqualMessage(0x08, p[2], "travel mode at bits 5-3 (Table 5-4)");
    Test.assertEqualMessage(0x00, p[3], "system status: nothing lit (Table 5-5)");
    Test.assertEqualMessage(0x00, p[4], "no gears (Table 5-6, bit 7 = 0)");
    Test.assertEqualMessage(0x00, p[5], "no error (Table 5-7)");
    Test.assertEqualMessage(255, _speed(p), "speed over 1.5 bytes, 0.1 km/h");
    Test.assertEqualMessage(0xF, p[7] >> 4, "byte 7 high nibble reserved 0xF");
    var q = $.AntPages.levSpeedSystem1Page(0, 4095);
    Test.assertEqualMessage(255, q[6], "low byte of 409.5");
    Test.assertEqualMessage(0x0F, q[7] & 0x0F, "high part in the low nibble");
    Test.assertEqualMessage(4095, _speed(q), "409.5 is the profile maximum");
    var n = $.AntPages.levSpeedSystem1Page(0, null);
    Test.assertEqualMessage(0, _speed(n), "null speed is 0, a valid value");
    return true;
}

(:test)
function levSpeedDistancePageTest(logger as Test.Logger) as Boolean {
    var p = $.AntPages.levSpeedDistancePage(12345, 300, 250);
    Test.assertEqualMessage(8, p.size(), "8-byte frame");
    Test.assertEqualMessage(0x02, p[0], "Speed & Distance page");
    Test.assertEqualMessage(12345, p[1] + (p[2] << 8) + (p[3] << 16),
        "odometer 3 bytes /0.01 km = 123.45 km");
    Test.assertEqualMessage(300, p[4] + ((p[5] & 0x0F) << 8), "remaining range, whole km");
    Test.assertEqualMessage(0x01, p[5] & 0x0F, "range high part at byte 5 low nibble");
    Test.assertEqualMessage(0xF, p[5] >> 4, "byte 5 high nibble reserved 0xF");
    Test.assertEqualMessage(250, _speed(p), "speed, same encoding as page 1");
    Test.assertEqualMessage(0xF, p[7] >> 4, "byte 7 high nibble reserved 0xF");
    var n = $.AntPages.levSpeedDistancePage(null, null, null);
    Test.assertEqualMessage(0x02, n[0], "page number untouched by the null path");
    Test.assertEqualMessage(0, n[1] + (n[2] << 8) + (n[3] << 16), "null odometer is 0");
    Test.assertEqualMessage(0, n[4] + ((n[5] & 0x0F) << 8), "null range is 0");
    return true;
}

(:test)
function levBatteryStatePageTest(logger as Test.Logger) as Boolean {
    var p = $.AntPages.levBatteryStatePage(83, 40, 1, 250);
    Test.assertEqualMessage(8, p.size(), "8-byte frame");
    Test.assertEqualMessage(0x03, p[0], "Speed & System Information 2");
    Test.assertEqualMessage(83, p[1] & 0x7F, "battery level at bits 6-0");
    Test.assertEqualMessage(0, p[1] & 0x80, "bit 7 empty-battery alert off at 83 %");
    Test.assertEqualMessage(0x08, p[2], "travel mode shared with page 1");
    Test.assertEqualMessage(40, p[5], "% assist = motor / (motor + rider)");
    Test.assertEqualMessage(250, _speed(p), "page 3 carries speed too");
    Test.assertEqualMessage(0xF, p[7] >> 4, "byte 7 high nibble reserved 0xF");
    var full = $.AntPages.levBatteryStatePage(100, 100, 0, 0);
    Test.assertEqualMessage(100, full[1] & 0x7F, "100 % does not raise the empty alert");
    Test.assertEqualMessage(100, full[5], "100 % assist: bit 7 is not a sign");
    var n = $.AntPages.levBatteryStatePage(null, null, 0, null);
    Test.assertEqualMessage(0, n[1] & 0x7F, "null SOC is 0");
    Test.assertEqualMessage(0, n[5], "null assist is 0 %");
    return true;
}

(:test)
function profileIdentityTest(logger as Test.Logger) as Boolean {
    // Constants compared to the spec values, never to each other: they fail
    // the day someone edits a constant, which is exactly the point.
    Test.assertEqualMessage(5101, $.NUMBER_BP, "Bicycle Power device number, not the profile default (bench H10)");
    Test.assertEqualMessage(5101, $.NUMBER_LEV, "LEV device number, not the profile default (bench H10)");
    // Ce que la campagne du 2026-11-27 a mesuré, et qui a fait réviser D6 : avec
    // 252/253, les numéros par défaut des profils, un tiers émetteur est sur NOS
    // canaux — rd = n et rf = n à 4,05 trames/s, soit une page reçue pour chaque
    // page émise, sur les deux canaux, à 30 cm comme au poignet. Deux maîtres sur
    // le même (device number, device type) se partagent le temps radio.
    Test.assertEqualMessage(true, $.NUMBER_BP != 252 && $.NUMBER_LEV != 253,
                            "never a default another device on the bike would already hold");
    // Phase F, mesuré sur un e-bike natif (`logs/19169341580_ACTIVITY.fit`, un
    // système dont la montre enregistre la puissance ET le LEV) : le même numéro
    // 19847 sert sur les canaux type 11 et type 20. L'identité est donc commune
    // aux deux profils, et c'est le seul écart d'identité restant entre cet
    // émetteur qui marche et le nôtre (nous : 4660 et 4661 depuis la phase D).
    // Un numéro commun ne fusionne pas les canaux : l'identifiant ANT est le
    // triplet (numéro, type d'appareil, type de transmission).
    Test.assertEqualMessage($.NUMBER_BP, $.NUMBER_LEV,
                            "one identity for both profiles, as a working e-bike publishes it");
    Test.assertEqualMessage(true, $.NUMBER_BP > 0 && $.NUMBER_BP < 65536,
                            "device number is the 16-bit field of the profile");
    Test.assertEqualMessage(11, $.TYPE_BP, "Bicycle Power device type");
    Test.assertEqualMessage(20, $.TYPE_LEV, "LEV device type");
    Test.assertEqualMessage(8182, $.PERIOD_BP, "Bicycle Power period in 1/32768 s ticks");
    Test.assertEqualMessage(8192, $.PERIOD_LEV, "LEV period");
    Test.assertEqualMessage(true, $.PERIOD_BP != $.PERIOD_LEV,
        "never one shared default: DEFAULT_MESSAGE_PERIOD is 8192");
    Test.assertEqualMessage(57, $.RF_CHANNEL, "RF channel 57 = 2457 MHz");
    Test.assertEqualMessage(0x05, $.TX_TYPE, "transmission type MSN 0 and LSN 5");
    Test.assertEqualMessage(8, $.NETWORK_KEY_64.size(), "ANT+ key on 64 bits");
    Test.assertEqualMessage(16, $.NETWORK_KEY_128.size(), "ANT+ key on 128 bits");
    Test.assertEqualMessage(0xB9, $.NETWORK_KEY_64[0], "first ANT+ key byte");
    Test.assertEqualMessage(0, $.NETWORK_KEY_128[8], "128-bit key is the 64-bit one zero-padded");
    return true;
}

(:test)
function productPageSerialTest(logger as Test.Logger) as Boolean {
    // Le second canal porte sa propre identite : sans le numero LEV dans cette
    // page, le .FIT nommerait le Bicycle Power deux fois et l'appareil LEV
    // resterait anonyme.
    var p = $.AntPages.productPage(4661);
    Test.assertEqualMessage(0x51, p[0], "product page for any channel");
    Test.assertEqualMessage(4661, p[4] + (p[5] << 8) + (p[6] << 16) + (p[7] << 24),
        "serial follows the channel's device number");
    // Le numero de canal est pose en petit boutien sur 32 bits : byte 4 = octet
    // de poids faible. Epingler l'octet, pas seulement la valeur : c'est la
    // seule facon de voir une inversion de boutien, et les deux canaux portent
    // maintenant le même nombre (phase F), donc leur difference de byte 4 ne
    // suffit plus a la reveler.
    Test.assertEqualMessage(0x35, $.AntPages.bpProductPage()[4], "the BP page carries the BP number, low byte first");
    return true;
}

(:test)
function bpInterleaveTest(logger as Test.Logger) as Boolean {
    // Table 7-3 / MD_0008: main page at least 1 in 9, common pages at least
    // 1 in 121 - a 121-frame cycle is the longest that stays compliant.
    var main = 0;
    var man = 0;
    var prod = 0;
    for (var i = 0; i < 121; i++) {
        var page = $.AntSchedule.bpPageAt(i);
        if (page == 0x10) {
            main++;
        } else if (page == 0x50) {
            man++;
        } else if (page == 0x51) {
            prod++;
        } else {
            Test.assertEqualMessage(0, page, "no page other than 0x10/0x50/0x51 at " + i);
        }
    }
    Test.assertEqualMessage(119, main, "119 main pages per 121-frame cycle");
    Test.assertEqualMessage(1, man, "the manufacturer page once per cycle");
    Test.assertEqualMessage(1, prod, "the product page once per cycle");
    Test.assertEqualMessage(0x50, $.AntSchedule.bpPageAt(121), "cycle re-arms at 121");
    Test.assertEqualMessage(0x51, $.AntSchedule.bpPageAt(122), "immediately followed by the product page");
    return true;
}

(:test)
function identityPhaseFromOpenTest(logger as Test.Logger) as Boolean {
    // Found on hardware, not by a test (bench ride n° 3): off-by-one phase and
    // the identity pages arrive minutes late; a receiver fixes what it records
    // at activity start. The bridge numbers its frames from 0 at every channel
    // open (rank counters), so rank 0 of the schedule IS the first frame.
    Test.assertEqualMessage(0x50, $.AntSchedule.bpPageAt(0), "manufacturer page at the first frame");
    Test.assertEqualMessage(0x51, $.AntSchedule.bpPageAt(1), "product page at the second");
    Test.assertEqualMessage(0x10, $.AntSchedule.bpPageAt(2), "then the main page takes over");
    Test.assertEqualMessage(0x50, $.AntSchedule.bpPageAt(121), "and the manufacturer page returns at 121");
    Test.assertEqualMessage(0x50, $.AntSchedule.levPageAt(0), "LEV same rule, rank 0");
    return true;
}

(:test)
function levPatternTest(logger as Test.Logger) as Boolean {
    // LEV 4-period pattern (lev.txt:549-584): pages 1/2/3, the 4th period for
    // common pages; identity first, exactly like Bicycle Power. The probe never
    // identified its LEV channel - the bridge does.
    Test.assertEqualMessage(0x50, $.AntSchedule.levPageAt(0), "manufacturer page first");
    Test.assertEqualMessage(0x51, $.AntSchedule.levPageAt(1), "product page second");
    Test.assertEqualMessage(1, $.AntSchedule.levPageAt(2), "then page 1");
    Test.assertEqualMessage(2, $.AntSchedule.levPageAt(3), "page 2");
    Test.assertEqualMessage(3, $.AntSchedule.levPageAt(4), "page 3");
    Test.assertEqualMessage(0x50, $.AntSchedule.levPageAt(5), "4th period: common page 0x50");
    Test.assertEqualMessage(1, $.AntSchedule.levPageAt(6), "cycle restarts");
    Test.assertEqualMessage(0x51, $.AntSchedule.levPageAt(9), "the other common page alternates");
    var lastCommon = -1;
    var counts = [0, 0, 0, 0, 0];
    for (var i = 0; i < 500; i++) {
        var page = $.AntSchedule.levPageAt(i);
        if (page >= 1 && page <= 3) {
            counts[page]++;
        } else if (page == 0x50 || page == 0x51) {
            counts[4]++;
            if (lastCommon >= 0) {
                Test.assertEqualMessage(true, i - lastCommon <= 4,
                    "no gap over 4 frames without a common page, at " + i);
            }
            lastCommon = i;
        } else {
            Test.assertEqualMessage(0, page, "no other page, at " + i);
        }
    }
    Test.assertEqualMessage(true, counts[1] > 100 && counts[2] > 100 && counts[3] > 100,
        "each main page keeps its share");
    Test.assertEqualMessage(true, counts[4] >= 125, "a common page at least every 4 frames");
    return true;
}

(:test)
function channelClosedEventTest(logger as Test.Logger) as Boolean {
    // Without decoding 0x40 code 7 a channel closed by the radio stack stays
    // "OPEN" locally: mute emission, no retry ever. Frame measured on the bench
    // (AntBpTest.mc:260-266): payload[0] = 0x01 (RF event), payload[1] = 7.
    Test.assertEqualMessage(true, $.AntSchedule.channelClosed(0x40, [0x01, 7, 0x46]),
        "channel closed by the stack");
    Test.assertEqualMessage(false, $.AntSchedule.channelClosed(0x40, [0x01, 1, 0x46]),
        "transmitted ack, channel alive");
    Test.assertEqualMessage(false, $.AntSchedule.channelClosed(0x40, [0x46, 1]),
        "configuration ack, channel alive");
    Test.assertEqualMessage(false, $.AntSchedule.channelClosed(0x40, [0x01]),
        "event without a code, do not close");
    Test.assertEqualMessage(false, $.AntSchedule.channelClosed(0x51, [0x01, 7]),
        "a page is not an event");
    Test.assertEqualMessage(false, $.AntSchedule.channelClosed(null, [0x01, 7]),
        "no message id, do not close");
    return true;
}

(:test)
function retryDueTest(logger as Test.Logger) as Boolean {
    // The retry is driven by bridge beats, never at every one (a beat is a BLE
    // frame or a draw cycle past the pump guard - see pumpDueTest).
    Test.assertEqualMessage($.RETRY_FRAMES, 5, "one retry every 5 beats");
    Test.assertEqualMessage(true, $.AntSchedule.retryDue(5, 0), "retry after 5 beats");
    Test.assertEqualMessage(false, $.AntSchedule.retryDue(4, 0), "not before");
    Test.assertEqualMessage(true, $.AntSchedule.retryDue(10, 5), "again 5 beats later");
    Test.assertEqualMessage(false, $.AntSchedule.retryDue(9, 5), "never earlier");
    return true;
}

(:test)
function pumpDueTest(logger as Test.Logger) as Boolean {
    // Le second pompage (cycle de dessin) ne doit jamais doubler le débit du
    // premier ni tomber sous la période du canal : une seule garde, les deux
    // entrées du pont la partagent.  250 ms = la période ANT mesurée du canal.
    Test.assertEqualMessage(250, $.PUMP_MIN_MS, "one shared beat every 250 ms at minimum");
    Test.assertEqualMessage(true, $.AntSchedule.pumpDue(1250, 1000), "due at the period");
    Test.assertEqualMessage(false, $.AntSchedule.pumpDue(1249, 1000), "not a millisecond early");
    // System.getTimer() boucle après ~24,8 j : maintenant avant le dernier
    // battement, c'est le rebouclage - le pompage reprend, jamais bloqué.
    Test.assertEqualMessage(true, $.AntSchedule.pumpDue(100, 900), "wrap means due, never a negative wait");
    Test.assertEqualMessage(true, $.AntSchedule.pumpDue(300, 0), "first beat after startup is due");
    return true;
}

(:test)
function hbDueTest(logger as Test.Logger) as Boolean {
    // Le battement de journalisation temporaire (monture d'instrumentation,
    // retiree apres la campagne) : une ligne toute les 10 s depuis la campagne
    // de reception, pas a chaque battement - le journal de l'appareil tourne a
    // ~5 ko, et 10 s est ce qui donne assez de points pour lire une sortie de
    // 4 minutes contre le .FIT d'une montre qui enregistre a 1 Hz.
    Test.assertEqualMessage(20000, $.HB_MS, "one heartbeat every 20 s (bench H12b: a 2.5 min run must fit the 5 KB journal)");
    Test.assertEqualMessage(true, $.AntSchedule.hbDue(11000, 1000), "due after 10 s");
    Test.assertEqualMessage(false, $.AntSchedule.hbDue(10999, 1000), "not a millisecond early");
    Test.assertEqualMessage(true, $.AntSchedule.hbDue(100, 5000), "timer wrap is due, never a negative wait");
    return true;
}

(:test)
function rfEventClassificationTest(logger as Test.Logger) as Boolean {
    // Ce que la pile radio répond à NOS trames, et rien d'autre.  Ces formes
    // sont les trames relevées dans le journal de la sortie du 2026-11-27
    // (v0.1.1-EDGE4-MGUDASH.*), pas des formes inventées : 01 01 = la page est
    // confirmée par un pair, 01 07 = canal fermé par la pile (déjà traité par
    // channelClosed), 01 03 = l'événement vu 116 fois sur le canal BP et 61
    // fois sur le LEV.  Les pages 0x4E (LEV Main) et 0x41 (Extended ID) ne
    // sont jamais émises par nous : les lire sur notre canal, c'est un autre
    // émetteur qui occupe le RF 57 avec nous.
    Test.assertEqualMessage(1, $.AntSchedule.rfEventCode(0x40, [0x01, 1, 0x46]), "transmit confirmed");
    Test.assertEqualMessage(7, $.AntSchedule.rfEventCode(0x40, [0x01, 7, 0x46]), "stack closed the channel");
    Test.assertEqualMessage(3, $.AntSchedule.rfEventCode(0x40, [0x01, 3, 0x00, 0x00, 0x90, 0x51, 0x18, 0x02]),
                            "the RF event the ride journal is full of");
    Test.assertEqualMessage(true, $.AntSchedule.isForeignPage(0x40, [0x4e, 0x00, 0x30, 0x00, 0xbf, 0x00, 0x00, 0x20]),
                            "LEV Main Page from another transmitter");
    Test.assertEqualMessage(true, $.AntSchedule.isForeignPage(0x40, [0x41, 0x15, 0x30, 0x00, 0xbf, 0x00, 0x00, 0x20]),
                            "Extended ID Configuration, not ours either");
    // Le reste n'est rien : reponses de configuration, payload tronque.  Un
    // compteur compte des emissions, pas tout ce qui bouge sur le canal.
    Test.assertEqualMessage(true, $.AntSchedule.rfEventCode(0x02, [0x01, 1]) == null, "config grant, not an RF event");
    Test.assertEqualMessage(true, $.AntSchedule.rfEventCode(null, [0x01, 1]) == null, "no id, no code");
    Test.assertEqualMessage(true, $.AntSchedule.rfEventCode(0x40, []) == null, "empty payload, no code");
    Test.assertEqualMessage(true, $.AntSchedule.rfEventCode(0x40, [0x01]) == null, "a tag without a code, no code");
    Test.assertEqualMessage(false, $.AntSchedule.isForeignPage(0x40, [0x01, 3]), "an RF event tag is not a page");
    Test.assertEqualMessage(false, $.AntSchedule.isForeignPage(0x42, [0x4e, 0x00]), "a config ack is not a page");
    Test.assertEqualMessage(false, $.AntSchedule.isForeignPage(0x40, []), "empty payload, no page");
    return true;
}

(:test)
function levAllowedTest(logger as Test.Logger) as Boolean {
    // La phase B de la campagne de reception coupe le second canal pour mesurer
    // notre propre empreinte sur le RF 57 (8 trames/s retombe a 4).  La regle
    // est ici, pas dans le pont : elle est lisible et testee.
    Test.assertEqualMessage(false, $.LEV_DISABLED, "as shipped, both channels are asked for");
    Test.assertEqualMessage(true, $.AntSchedule.levAllowed(true, false), "the second channel, as shipped");
    Test.assertEqualMessage(false, $.AntSchedule.levAllowed(true, true), "campaign phase B: no second channel");
    Test.assertEqualMessage(false, $.AntSchedule.levAllowed(false, false), "never before the first one is held");
    return true;
}

//! Reconstruct a 1.5-octet speed from the emitted bytes - written here, not in
//! the builder, so the test does not depend on the code it checks.
function _speed(p as Array<Number>) as Number {
    return p[6] + ((p[7] & 0x0F) << 8);
}
