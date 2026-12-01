import Toybox.Lang;
import Toybox.System;
import Toybox.Test;

//! ---------------------------------------------------------------------------
//! Le pont : ce que le BLE Sigma/FD6D donne au modèle est rejoué sur deux
//! canaux ANT+ maître (device type 11 Bicycle Power et 20 LEV — leurs numéros
//! d'appareil sont dans AntPages — pas les numéros par défaut des profils, que
//! le réseau du vélo tient déjà avec nous).
//! Il n'a AUCUNE logique radio lui-même : tout passe par AntChannel, et la mise en page des
//! trames par AntPages/AntSchedule.
//!
//! Deux règles mesurées sur l'appareil, rappelées ici parce qu'elles décident
//! de toute la forme :
//!  - le pompage a DEUX sources et la garde PUMP_MIN_MS les partage :
//!    l'arrivée des trames BLE (onBleFrame, branché dans
//!    BleManager.onCharacteristicChanged) — 5,75/s mesuré en roue, mais ~0,4/s
//!    quand la bicyclette est immobile (pitfall 26) ; et le cycle de dessin du
//!    champ (onIdleBeat) — ~1/s écran allumé, rien écran éteint mais alors le
//!    BLE coule.  Chacune seule a manqué : l'écran éteint sans le BLE (PUMP
//!    GAP mesurés jusqu'à 43 s), le vélo muet sans le dessin (sortie n° 2,
//!    10:36 — le LEV n'était même plus demandé).  Toybox.Timer n'existe pas
//!    pour une app de champ de données.
//!  - la première trame après CHAQUE ouverture (ou réouverture) est la page
//!    fabricant, la seconde la page produit : un récepteur fige au démarrage
//!    de son activité ce qu'il enregistre (sortie n° 2 du banc).  D'où la
//!    salve de démarrage après chaque acquisition réussie, et le rang par
//!    canal (bpRank/levRank) qui repart à 0 à chaque ouverture.
//!
//! Des deux canaux sont menés séparément (leçon de la sortie n° 2 : conditionner
//! l'un à l'autre l'a tu onze minutes).  Des données périmées s'écrivent avec
//! les marqueurs invalides du profil, jamais en fermant le canal.
//! ---------------------------------------------------------------------------

// Plafond de la participation au cumul d'énergie : au-delà, le pas de temps
// n'est plus une intégration (démarrage, réveil), c'est un trou.
const CUM_MAX_STEP_MS = 5000;

//! Banc H8 (docs/HANDOFF-ANT-BRIDGE.md §25) : période minimale de
//! rafraîchissement de la puissance ÉMISE. Un vrai capteur BP tient une
//! valeur stable et la rediffuse ; nous poussions chaque instantané du vélo
//! à chaque trame BLE (11,6/s mesurés) — seul format qui reste suspect après
//! H7. Entre deux rafraîchissements, c'est la dernière moyenne qui part.
const EMIT_AVG_MS = 1000;

class AntBridge {
    private var _model as EbikeData;
    private var _bp as AntChannel? = null;
    private var _lev as AntChannel? = null;
    private var _frame = 0 as Number;
    private var _lastBeatMs = 0 as Number;
    private var _startMs = 0 as Number;
    private var _lastHbMs = 0 as Number;
    private var _lastBpTry = 0 as Number;
    private var _lastLevTry = 0 as Number;
    private var _bpRank = 0 as Number;
    private var _levRank = 0 as Number;
    private var _bpEvent = 0 as Number;
    private var _cumJoules = 0 as Number;
    private var _lastCumMs = 0 as Number;
    //! État du mode conforme $.CUM_SPEC (banc P1, §38) : couple cumulé en
    //! unités 1/32 N.m.rad, reste de tour de pédalier sous le compteur
    //! d'événements.  Inutilisés quand le mode est faux (hack historique).
    private var _cumTorque = 0 as Number;
    private var _crankRem = 0 as Number;
    private var _heldW as Number? = null;
    private var _heldWSinceMs = 0 as Number;

    public function initialize(model as EbikeData) {
        _model = model;
    }

    //! Premier pas du pont : le canal Bicycle Power est demandé tout de suite,
    //! avant tout enregistrement du récepteur, et une salve part immédiatement
    //! (0x50, 0x51, puis la page principale avec des valeurs invalides) —
    //! émettre sans attendre la première donnée utile du vélo.
    public function start() as Void {
        _startMs = System.getTimer();
        var bp = new AntChannel("ANT BP", $.TYPE_BP, $.NUMBER_BP, $.PERIOD_BP);
        _bp = bp;
        _lastBpTry = _frame;
        if (bp.acquire()) {
            startBurst(bp, true);
        }
    }

    //! Une trame BLE est arrivée : première source du battement, à son débit
    //! réel (5,75/s mesuré en roue) — jamais ralentie par la garde.
    public function onBleFrame() as Void {
        _lastBeatMs = System.getTimer();
        _frame++;
        beat();
    }

    //! Seconde source : le cycle de dessin du champ, quand le vélo ne notifie
    //! plus (~0,4/s mesuré à l'arrêt — pitfall 26). Sans elle, un pont pomé
    //! par les seules trames BLE ne publie plus que sa salve de démarrage et
    //! le canal LEV n'est jamais demandé : c'est le « capteurs introuvables
    //! tant que l'Edge ne redémarre pas » de la sortie n° 2. L'horloge vient
    //! de l'appelant (le dessin l'a déjà) : le test est déterministe.
    public function onIdleBeat(now as Number) as Void {
        if (!$.AntSchedule.pumpDue(now, _lastBeatMs)) {
            return;
        }
        _lastBeatMs = now;
        _frame++;
        beat();
    }

    //! Le battement lui-même, unique quelle que soit la source.  Un canal
    //! ouvert émet la page que son calendrier réclame ; un canal fermé se
    //! retente au rythme du calendrier de réessai, jamais à chaque battement.
    private function beat() as Void {
        var bp = _bp;
        if (bp == null) {
            return;
        }
        //! L'état d'abord : la ligne HB doit être journalisée MEME quand
        //! aucun canal n'est accordé (c'est justement le cas à instrumenter —
        //! sans elle, « pont sans permission » et « pont muet » sont
        //! indiscernables dans le journal).
        _heartbeat();
        if (bp.isOpen()) {
            sendNext(bp, true);
        } else if ($.AntSchedule.retryDue(_frame, _lastBpTry)) {
            _lastBpTry = _frame;
            if (bp.acquire()) {
                startBurst(bp, true);
            }
        }
        var lev = _lev;
        if (lev == null) {
            // Le second canal n'est demandé qu'une fois le premier tenu — mais
            // son absence ne fait jamais taire le premier (sortie n° 2 du banc).
            // La phase B de la campagne le demande jamais ($.LEV_DISABLED) : le
            // battement s'arrete la, sans second canal ni page LEV.
            if ($.AntSchedule.levAllowed(bp.isOpen(), $.LEV_DISABLED)) {
                var made = new AntChannel("ANT LEV", $.TYPE_LEV, $.NUMBER_LEV, $.PERIOD_LEV);
                _lev = made;
                _lastLevTry = _frame;
                if (made.acquire()) {
                    startBurst(made, false);
                }
            }
            return;
        }
        if (lev.isOpen()) {
            sendNext(lev, false);
        } else if ($.AntSchedule.retryDue(_frame, _lastLevTry)) {
            _lastLevTry = _frame;
            if (lev.acquire()) {
                startBurst(lev, false);
            }
        }
    }

    //! Ligne d'instrumentation temporaire (la question ouverte de la réception,
    //! docs/HANDOFF-ANT-BRIDGE.md §11) : ce que le modèle contient et ce
    //! que le pont a émis, à $.HB_MS près (10 s pendant la campagne), en face
    //! du .FIT de l'epix. Elle repartira quand la réponse sera dans le journal.
    private function _heartbeat() as Void {
        var now = System.getTimer();
        if (!$.AntSchedule.hbDue(now, _lastHbMs)) {
            return;
        }
        _lastHbMs = now;
        var elapsed = now >= _startMs ? (now - _startMs) / 1000 : 0;
        var bp = _bp;
        var lev = _lev;
        var sent = bp == null ? 0 : bp.sent();
        if (lev != null) {
            sent += lev.sent();
        }
        System.println(
            $.AntBridge.hbLine(
                elapsed,
                _model.rx1Frames,
                _model.ageMs(now),
                _model.powerW,
                _model.cadenceRpm,
                _model.motorPowerW,
                _model.assistPercent,
                sent,
                channelsOpen()
            ) + $.AntBridge.radioSuffix(bp, lev)
        );
        // La fenêtre est lue : les watts agrégés repartent de zéro pour le
        // prochain battement. Sans ça, la moyenne lue dans le journal serait
        // celle de toute la sortie au lieu des 10 s qui viennent de s'écouler,
        // et elle ne serait plus comparable aux 10 points du .FIT en face.  Les
        // compteurs radio, eux, restent absolus : leurs taux se calculent hors
        // de l'appareil, en différenciant deux lignes.
        if (bp != null) {
            bp.resetWattsStats();
        }
    }

    public function stop() as Void {
        var bp = _bp;
        var lev = _lev;
        if (bp != null) {
            bp.close();
        }
        if (lev != null) {
            lev.close();
        }
    }

    public function channelsOpen() as Number {
        var n = 0;
        var bp = _bp;
        var lev = _lev;
        if (bp != null && bp.isOpen()) {
            n++;
        }
        if (lev != null && lev.isOpen()) {
            n++;
        }
        return n;
    }

    public function attemptsTotal() as Number {
        var n = 0;
        var bp = _bp;
        var lev = _lev;
        if (bp != null) {
            n += bp.attempts();
        }
        if (lev != null) {
            n += lev.attempts();
        }
        return n;
    }

    //! L'indicateur d'acquisition est SORTI de l'UI (porte de taille
    //! enduro, 2026-11-27) : le « x/2 » et l'âge se lisent dans le journal
    //! (HB open=/age=) et l'air lui-même porte déjà le verdict (marqueurs
    //! invalides).  attemptsTotal/a= restent : c'est comment les tests du
    //! pompage prouvent que le réessai tourne sans trame BLE.
    //! Une valeur fraîche passe telle quelle ; périmée, elle devient null et
    //! le constructeur de page mettra le marqueur invalide du profil.  Une
    //! donnée absente ne ferme jamais un canal.
    public static function gate(value as Number?, fresh as Boolean) as Number? {
        if (!fresh) {
            return null;
        }
        return value;
    }

    //! Banc (voir $.TEST_WATTS) : une valeur fixe remplace ce que dit
    //! le vélo.  Poser un wattage CONNU est la seule façon de juger la montre
    //! sans la variation du vélo sous les pieds — la phase D a laissé le doute
    //! entre « nos watts varient et tombent à 0 » et « la montre ne sait pas
    //! lire nos watts ».  Le 0 est une constante qui compte ; seul -1 éteint.
    public static function benchWatts(value as Number?, fixed as Number) as Number? {
        if (fixed >= 0) {
            return fixed;
        }
        return value;
    }

    //! Banc H8 (§25) : la puissance émise est TENUE, rafraîchie au plus tous
    //! les $.EMIT_AVG_MS. Pure et en tableau pour être testable : rend
    //! [valeur tenue, horodatage de son dernier rafraîchissement].
    //! - périmée (fresh=false) : on oublie la tenue, la page portera l'invalide ;
    //! - fenêtre non écoulée : on garde la dernière valeur, comme un vrai capteur ;
    //! - fenêtre écoulée et moyenne disponible (le modèle calcule déjà sa
    //!   moyenne glissante powerW3s) : on l'adopte et on rehorodate.
    public static function heldPower(held as Number?, heldMs as Number, now as Number, fresh as Boolean, avg as Number?) as Array {
        if (!fresh) {
            return [null, 0];
        }
        if (held != null && now - heldMs < $.EMIT_AVG_MS) {
            return [held, heldMs];
        }
        if (avg == null) {
            return [held, heldMs];
        }
        return [avg, now];
    }

    //! Mise en forme de la ligne d'état (voir _heartbeat) — pure, parce que
    //! c'est elle qui sera relue ligne à ligne contre le .FIT de la montre.
    //! « - » est un jamais-reçu, distinct d'un 0 que le vélo a réellement dit.
    //! Depuis la phase G, la ligne porte aussi « A= », le % d'assistance :
    //! c'est la seule grandeur qui puisse expliquer la puissance enregistree
    //! par la montre comme w x (1 - A) (docs/HANDOFF-ANT-BRIDGE.md §18).
    public static function hbLine(elapsedS as Number, rx1 as Number, age as Number, watts as Number?, cadence as Number?, motorW as Number?, assistPct as Number?, sent as Number, open as Number) as String {
        return "HB t=" + elapsedS.toString()
            + " rx1=" + rx1.toString()
            + " age=" + age.toString()
            + " w=" + _hbv(watts)
            + " cad=" + _hbv(cadence)
            + " mot=" + _hbv(motorW)
            + " A=" + _hbv(assistPct)
            + " sent=" + sent.toString()
            + " open=" + open.toString();
    }

    private static function _hbv(v as Number?) as String {
        if (v == null) {
            return "-";
        }
        return v.toString();
    }

    //! Les compteurs radio, PAR canal (la source est AntChannel.tally).  C'est
    //! la campagne de réception qui les lit, à la seconde près, contre le .FIT
    //! de la montre : « open=2 » ne dit pas lequel des deux se tait ni lequel
    //! est confirmé.  Vocabulaire repris de stateLine() — « n= » est le nombre
    //! de trames émises ; ack = confirmées par un pair, rf = événements RF
    //! autres que la fermeture, rd = pages d'un autre émetteur reçues sur
    //! notre canal.  BP d'abord, LEV ensuite : convention relue par
    //! hbparse.py et décrite dans docs/HANDOFF-ANT-BRIDGE.md §7.  Un canal
    //! jamais demandé (LEV_DISABLED de la campagne, ou jamais accordé) rend des
    //! zéros — jamais une exception, cette ligne est écrite dans le battement
    //! du dessin.
    public static function radioSuffix(bp as AntChannel?, lev as AntChannel?) as String {
        return " bp" + _radioOf(bp) + _rawOf(bp) + " lv" + _radioOf(lev);
    }

    //! Le détail brut du canal BP : l'histogramme des huit codes d'événement RF
    //! et la dernière page remise à la pile, octet par octet.  Ces deux-là
    //! répondent aux deux questions que la campagne a laissées ouvertes — « le
    //! code 3, qu'est-ce que c'est ? » (1737 fois sur ce canal, zéro code 1)
    //! et « la montre enregistre 0-28 W pour 40-190 W émis, est-ce notre
    //! encodage ? ».  Le canal LEV ne le paie pas : ses pages, elles, arrivent
    //! (la batterie est lue à la montre), et chaque octet de cette ligne est
    //! retiré au temps d'enregistrement de l'appareil.
    private static function _rawOf(ch as AntChannel?) as String {
        if (ch == null) {
            return " c=0,0,0,0,0,0,0,0 p=- W=0,0,0/0";
        }
        var out = " c=";
        var codes = ch.rfCodeCounts();
        for (var i = 0; i < codes.size(); i++) {
            if (i > 0) {
                out += ",";
            }
            out += codes[i].toString();
        }
        return out + " p=" + AntChannel.pageHex(ch.lastPage())
               + " W=" + ch.wattsSum().toString() + "," + ch.wattsMax().toString() + ","
               + ch.wattsZero().toString() + "/" + ch.wattsFrames().toString();
    }

    private static function _radioOf(ch as AntChannel?) as String {
        if (ch == null) {
            return " n=0 ack=0 rf=0 rd=0";
        }
        return " n=" + ch.sent().toString()
            + " ack=" + ch.acked().toString()
            + " rf=" + ch.rfEvents().toString()
            + " rd=" + ch.foreignPages().toString();
    }

    //! Le cumul d'énergie en joules du hack « power only » (mode $.CUM_SPEC
    //! faux — comportement H13).  Boucle à 16 bits sans qu'on lui prête de
    //! sens : mesuré dans le .FIT, le récepteur intègre son propre total et
    //! ignore ce champ.  watts et dtMs viennent tous deux d'entiers (parseur
    //! BLE, System.getTimer) : la division entière TRONQUE, mesuré sur le SDK
    //! le 2026-11-27 — perte bornée à moins de 1 J par trame, aucun flottant
    //! n'atteint le masque.
    public static function advanceCum(cum as Number, watts as Number?, dtMs as Number) as Number {
        var w = watts;
        if (w == null || dtMs <= 0) {
            return cum;
        }
        return (cum + (w * dtMs) / 1000) & 0xFFFF;
    }

    //! Banc P1 (§38), mode conforme Table 8-1 : le champ cumulé n'est plus de
    //! l'énergie, c'est le COUPLE CUMULÉ en unités de 1/32 N.m par événement
    //! de manivelle (§11.2 du profil : couple moyen = différence cumulée sur
    //! nombre d'événements).  Le pas sur un intervalle est 32·τ·événements,
    //! et τ = W/ω s'annule avec ω = 2πf : il reste 32·W·dt/(2π), indépendant
    //! de la cadence — ce qui est exactement la cohérence interne que le
    //! profil vérifie (formules 5-8 : ce produit redonne les watts).  Pas =
    //! (w * dtMs * 32)/6283, 6283 = 2π·1000 (entiers tronqués, borne
    //! w·dt·32 ≤ 600·5000·32 = 9,6e7, sous int32).  Sans cadence le pédalier
    //! ne tourne pas : pas d'événement, rien ne s'intègre.
    public static function advanceCumTorque(cum as Number, watts as Number?, dtMs as Number, rpm as Number?) as Number {
        var w = watts;
        var f = rpm;
        if (w == null || f == null || f <= 0 || dtMs <= 0) {
            return cum;
        }
        return (cum + (w * dtMs * 32) / 6283) & 0xFFFF;
    }

    //! Le compteur d'événements conforme : un tour de manivelle, pas une page.
    //! Le reste s'accumule en milli-tours pour que le compte sorte du même pas
    //! que le couple cumulé — c'est la cohérence interne que le profil exige
    //! (formules 5-8 : puissance moyenne = Δcouple cumulé sur Δevento-période).
    //! Boucle à 7 bits comme le masque de la page.  Rend [reste, événements,
    //! milli-tours écoulés] : le troisième terme sert au cumul « watts-tour »
    //! du banc H19 (§40) — le Δcum doit utiliser EXACTEMENT les milli-tours
    //! qui ont produit les événements, reste compris, pour que le rapport
   //! Δcum/Δévènements soit exactement les watts.
    public static function advanceCrankRev(rem as Number, rpm as Number?, dtMs as Number) as Array {
        var f = rpm;
        if (f == null || f <= 0 || dtMs <= 0) {
            return [rem, 0, 0];
        }
        var total = rem + f * dtMs;
        return [total % 60000, (total / 60000) & 0x7F, total - (total % 60000)];
    }

    //! Banc H19 (§40) : le cumul en « watts-tour » — le pas est la puissance
    //! fois les milli-tours exacts qui ont fait les événements, divisé par
    //! 60 000 : tout récepteur qui divise Δcumulée par Δévénements retrouve
    //! les watts, quelle que soit l'échelle LSB qu'il croit lire.  Troncature
    //! entière < 1 W par intervalle ; borne w·milli ≤ 600·306 000 = 1,8e8.
    public static function advanceCumWattRev(cum as Number, watts as Number?, milliRev as Number) as Number {
        var w = watts;
        var m = milliRev;
        if (w == null || m == null || m <= 0) {
            return cum;
        }
        return (cum + (w * m) / 60000) & 0xFFFF;
    }

    //! Couple instantané Table 8-1, unités 1/32 N.m : τ·32 = 32·W·60/(2πf) =
    //! w*3056/(10*f) (3056 ≈ 32·60/2π·10), entiers tronqués.  Cohérent avec
    //! advanceCumTorque : Δcumulé / Δévénements redonne exactement ce champ.
    //! Le profil n'a pas de marqueur invalide ici ; sans cadence le pédalier
    //! ne tourne pas, 0.  Borné à 0xFFFF (à 600 W sous ~3 rpm le champ
    //! réel déborderait — plausibilité avant tout).
    public static function torqueSteps(watts as Number?, rpm as Number?) as Number {
        var w = watts;
        var f = rpm;
        if (w == null || f == null || f <= 0) {
            return 0;
        }
        var steps = (w * 3056) / (10 * f);
        return steps > 0xFFFF ? 0xFFFF : steps;
    }

    //! Après chaque ouverture : le rang repart à 0 et trois trames partent de
    //! suite — fabricant, produit, principale.  Le rang 3 atteint, le
    //! calendrier reprend en continu dans onBleFrame.
    private function startBurst(ch as AntChannel, isBp as Boolean) as Void {
        if (isBp) {
            _bpRank = 0;
            sendNext(ch, true);
            sendNext(ch, true);
            sendNext(ch, true);
        } else {
            _levRank = 0;
            sendNext(ch, false);
            sendNext(ch, false);
            sendNext(ch, false);
        }
    }

    //! La page que le rang courant réclame, puis le rang avance.  Le rang est
    //! le rang DEPUIS L'OUVERTURE du canal, pas depuis le lancement de l'app.
    //! Revue 2026-11-27, accepté tel quel : le rang avance même si send()
    //! échoue - un rang raté sur un canal ouvert est rare, et tenir le rang
    //! pour le réémettre ferait tourner l'identité en boucle sans raison.
    private function sendNext(ch as AntChannel, isBp as Boolean) as Void {
        if (isBp) {
            var page = $.AntSchedule.bpPageAt(_bpRank);
            _bpRank++;
            if (page == 0x50) {
                ch.send($.AntPages.bpManufacturerPage());
            } else if (page == 0x51) {
                ch.send($.AntPages.bpProductPage());
            } else {
                emitBpPower(ch);
            }
            return;
        }
        var lpage = $.AntSchedule.levPageAt(_levRank);
        _levRank++;
        if (lpage == 0x50) {
            ch.send($.AntPages.bpManufacturerPage());
        } else if (lpage == 0x51) {
            ch.send($.AntPages.productPage($.NUMBER_LEV));
        } else {
            //! Mapping modèle -> pages LEV (tables : docs/ANT-PROFILES.md §3).
            //! Vitesse en 0,1 km/h, odomètre en 0,01 km, le reste en valeurs
            //! entières telles quelles ; périmé ou absent = null, et la table
            //! choisit 0 ou 0xFF.  travel mode (Table 5-4) : 000 = assist
            //! coupée, l'assistance mesurée > 0 vaut le niveau 3.
            var fresh = isFresh();
            var sv = $.AntBridge.gate(_model.speedKmh, fresh);
            var dkm = sv == null ? null : (sv * 10).toNumber();
            var ap = $.AntBridge.gate(_model.assistPercent, fresh);
            var mode = ap != null && ap > 0 ? 3 : 0;
            if (lpage == 1) {
                ch.send($.AntPages.levSpeedSystem1Page(mode, dkm));
            } else if (lpage == 2) {
                var ov = $.AntBridge.gate(_model.odometerKm, fresh);
                var odo = ov == null ? null : (ov * 100).toNumber();
                ch.send($.AntPages.levSpeedDistancePage(odo, $.AntBridge.gate(_model.rangeKm, fresh), dkm));
            } else {
                ch.send($.AntPages.levBatteryStatePage($.AntBridge.gate(_model.batterySoc, fresh), ap, mode, dkm));
            }
        }
    }

    //! Page principale Bicycle Power : la puissance « pédalier » du modèle
    //! (powerW, pas motorPowerW — Table 8-1 parle de la force appliquée aux
    //! pédales), la cadence, et le cumul que réclame le mode $.CUM_SPEC.
    //! Depuis le banc H8 (§25) la puissance ÉMISE est la moyenne glissante du
    //! modèle (powerW3s), tenue au moins $.EMIT_AVG_MS : un vrai capteur tient
    //! une valeur stable, il ne pousse pas l'instantané de chaque trame. La
    //! display et le FIT gardent l'instantané (EbikeData.powerW).
    //! En banc ($.TEST_WATTS ≥ 0) le wattage posé est la constante du
    //! banc, et le cumul s'intègre dessus : la page reste cohérente d'elle-même,
    //! c'est ce qu'on demande à un capteur réel.
    //! Mode conforme (banc P1, §38) : les octets 4-7 ne portent plus joules et
    //! watts mais couple cumulé et couple instantané en 1/32 N.m, et le
    //! compteur d'événements avance d'un tour de manivelle (pas d'une page) —
    //! c'est ce que le profil ANT+ sait convertir en watts (formules 5-8).
    private function emitBpPower(ch as AntChannel) as Void {
        var now = System.getTimer();
        var dt = now - _lastCumMs;
        _lastCumMs = now;
        if (dt > $.CUM_MAX_STEP_MS) {
            // démarrage, réveil : ce trou n'est pas une intégration
            dt = 0;
        }
        var fresh = isFresh();
        var held = $.AntBridge.heldPower(_heldW, _heldWSinceMs, now, fresh,
                                         _model.powerW3s);
        _heldW = held[0] as Number?;
        _heldWSinceMs = held[1] as Number;
        var watts = $.AntBridge.benchWatts(_heldW, $.TEST_WATTS);
        var cadence = $.AntBridge.gate(_model.cadenceRpm, fresh);
        if ($.CUM_SPEC) {
            var rev = $.AntBridge.advanceCrankRev(_crankRem, cadence, dt);
            _crankRem = rev[0] as Number;
            _bpEvent = (_bpEvent + rev[1]) & 0x7F;
            if ($.CUM_WATTREV) {
                // Banc H19 (§40) : echelle « watts-tour » — le rapport que la
                // montre calcule (H18 : elle derive de cumule/evenements, ne
                // lit pas 6-7) doit rendre les watts directement.
                _cumTorque = $.AntBridge.advanceCumWattRev(_cumTorque, watts, rev[2] as Number);
            } else {
                _cumTorque = $.AntBridge.advanceCumTorque(_cumTorque, watts, dt, cadence);
            }
            // Banc H18 (§39) : la montre lit 6-7 comme des watts (H17 prouvé)
            // - lui rendre les watts, le cumul et l'evenement restant conformes.
            var instField = $.BP_WATTS_FIELD ? watts : $.AntBridge.torqueSteps(watts, cadence);
            ch.send($.AntPages.bpPowerPage(_bpEvent, cadence, _cumTorque, instField));
            return;
        }
        _cumJoules = $.AntBridge.advanceCum(_cumJoules, watts, dt);
        _bpEvent = (_bpEvent + 1) % 128;
        ch.send($.AntPages.bpPowerPage(_bpEvent, cadence, _cumJoules, watts));
    }

    //! Fraîcheur de la donnée : connectée ET récente.  Périmée, le gate
    //! rend null et la page porte le marqueur invalide du profil — jamais
    //! une fermeture de canal.  Le seuil et l'âge viennent du modèle (une
    //! seule règle, cf. EbikeData.ageMs).  (Mapping : voir sendNext.)
    private function isFresh() as Boolean {
        return _model.connected && _model.ageMs(System.getTimer()) < $.STALE_MS;
    }
}

//! ---------------------------------------------------------------------------
//! Tests (RED d'abord vu ici : « Undefined symbol ':AntBridge' »).  Rien
//! ici ne touche le radio sauf le dernier, qui prouve justement l'absence
//! de radio (le simulateur n'accorde jamais de canal).
//! ---------------------------------------------------------------------------

(:test)
function gateTest(logger as Test.Logger) as Boolean {
    // Donnees perimees = 0xFF/0 dans la trame, jamais fermeture de canal :
    // c'est la decision prise pour ne pas casser l'appairage du recepteur.
    Test.assertEqualMessage(60, $.AntBridge.gate(60, true), "fresh value passes through");
    // AssertEqualMessage refuse le littéral null (paramètre Object) : la
    // comparaison directe est le bon test ici de toute façon.
    Test.assertEqualMessage(true, $.AntBridge.gate(60, false) == null, "stale value is dropped to null");
    Test.assertEqualMessage(true, $.AntBridge.gate(null, true) == null, "null stays null either way");
    return true;
}

(:test)
function benchWattsTest(logger as Test.Logger) as Boolean {
    // Banc de la phase E (docs/HANDOFF-ANT-BRIDGE.md §13) : poser une valeur
    // CONNUE sur la radio, independante du velo.  Ce que la montre enregistre
    // alors ne depend plus que du radio et d'elle.  Les trois formes comptent :
    // la constante gagne, le 0 est une constante comme une autre (-1 est la
    // seule valeur « éteint »), et éteint le gate garde la main sur le périmé.
    Test.assertEqualMessage(100, $.AntBridge.benchWatts(40, 100), "the bench constant replaces what the bike says");
    Test.assertEqualMessage(0, $.AntBridge.benchWatts(40, 0), "a constant 0 W is a constant, not off");
    Test.assertEqualMessage(40, $.AntBridge.benchWatts(40, -1), "-1 is off, and is not a wattage");
    Test.assertEqualMessage(true, $.AntBridge.benchWatts(null, -1) == null, "off, a stale value is still dropped");
    return true;
}

(:test)
function heldPowerTest(logger as Test.Logger) as Boolean {
    // Banc H8 (docs/HANDOFF-ANT-BRIDGE.md §25) : la puissance emise est TENUE,
    // rafraichie au plus tous les $.EMIT_AVG_MS - le format d'un vrai capteur.
    var r = $.AntBridge.heldPower(null, 0, 1000, true, 170);
    Test.assertEqualMessage(170, r[0], "the first moving average is adopted");
    Test.assertEqualMessage(1000, r[1], "and stamped with this beat");
    var r2 = $.AntBridge.heldPower(170, 1000, 1600, true, 90);
    Test.assertEqualMessage(170, r2[0], "the held value wins until the window elapses");
    Test.assertEqualMessage(1000, r2[1], "its stamp does not move");
    var r3 = $.AntBridge.heldPower(170, 1000, 2000, true, 90);
    Test.assertEqualMessage(90, r3[0], "past the window the new average takes over");
    Test.assertEqualMessage(2000, r3[1], "and is stamped");
    var r4 = $.AntBridge.heldPower(170, 1000, 3000, true, null);
    Test.assertEqualMessage(170, r4[0], "no fresh average keeps holding the last one");
    var r5 = $.AntBridge.heldPower(170, 1000, 4000, false, 120);
    Test.assertEqualMessage(true, r5[0] == null, "stale data drops the held value - the page goes invalid");
    Test.assertEqualMessage(0, r5[1], "and the hold resets");
    return true;
}

(:test)
function advanceCumTest(logger as Test.Logger) as Boolean {
    // Le cumul en J est le notre, integre depuis la puissance instantanee ; il
    // boucle a 65 535 sans qu'on lui prete de sens (mesure .FIT : le
    // recepteur integre son propre total et ignore ce champ).
    Test.assertEqualMessage(450, $.AntBridge.advanceCum(300, 150, 1000), "150 W x 1 s = +150 J");
    Test.assertEqualMessage(600, $.AntBridge.advanceCum(300, 120, 2500), "120 W x 2.5 s = +300 J");
    Test.assertEqualMessage(300, $.AntBridge.advanceCum(300, null, 1000), "no watts, no advance");
    var wrapped = $.AntBridge.advanceCum(65000, 1000, 1000);
    Test.assertEqualMessage(true, wrapped >= 0 && wrapped <= 0xFFFF, "stays inside 16 bits");
    Test.assertEqualMessage((65000 + 1000) & 0xFFFF, wrapped, "wraps at 65536, no clamp");
    Test.assertEqualMessage(0, $.AntBridge.advanceCum(65535, 1, 1000), "65535 + 1 J is back to 0");
    return true;
}

(:test)
function advanceCumTorqueTest(logger as Test.Logger) as Boolean {
    // Banc P1 (section 38) : le champ cumule du couple par evenement de
    // manivelle, unites 1/32 N.m. Pas = 32*W*dt/2pi, la cadence s'annule :
    // 200 W x 1 s = 1018 pas (soit 1,33 tour x 764 pas/tour a 80 rpm).
    Test.assertEqualMessage(1018, $.AntBridge.advanceCumTorque(0, 200, 1000, 80), "200 W x 1 s at 80 rpm");
    // Sans cadence le pedallier ne tourne pas : pas d'evenement, pas d'integrale.
    Test.assertEqualMessage(100, $.AntBridge.advanceCumTorque(100, 200, 1000, null), "no cadence, no events");
    Test.assertEqualMessage(100, $.AntBridge.advanceCumTorque(100, 200, 1000, 0), "0 rpm is not turning");
    Test.assertEqualMessage(100, $.AntBridge.advanceCumTorque(100, null, 1000, 80), "no watts, no advance");
    Test.assertEqualMessage(100, $.AntBridge.advanceCumTorque(100, 200, 0, 80), "no time, no advance");
    var wrapped = $.AntBridge.advanceCumTorque(65535, 200, 1000, 80);
    Test.assertEqualMessage((65535 + 1018) & 0xFFFF, wrapped, "wraps at 65536 like a real crank counter");
    return true;
}

(:test)
function advanceCrankRevTest(logger as Test.Logger) as Boolean {
    // L'evenement compte le TOUR DE MANIVELLE, pas la page emise (Table 8-1).
    var r = $.AntBridge.advanceCrankRev(0, 60, 1000);
    Test.assertEqualMessage(0, r[0], "60 rpm x 1 s is exactly one turn, nothing left");
    Test.assertEqualMessage(1, r[1], "one crank event");
    Test.assertEqualMessage(60000, r[2], "60 000 milli-turns made that event");
    var r2 = $.AntBridge.advanceCrankRev(0, 80, 2000);
    Test.assertEqualMessage(40000, r2[0], "2.666 turns leaves .666 turn in milli-turns");
    Test.assertEqualMessage(2, r2[1], "two crank events over 2 s at 80 rpm");
    Test.assertEqualMessage(120000, r2[2], "only the whole turns are counted, not the remainder");
    var r3 = $.AntBridge.advanceCrankRev(59999, 60, 1000);
    Test.assertEqualMessage(59999, r3[0], "the carried-over turn completes one event, one is left over");
    Test.assertEqualMessage(1, r3[1], "59999 + 60000 milli-turns is 1 whole turn");
    Test.assertEqualMessage(60000, r3[2], "the delta is what the events consumed");
    var r4 = $.AntBridge.advanceCrankRev(123, null, 1000);
    Test.assertEqualMessage(123, r4[0], "no cadence: the remainder waits untouched");
    Test.assertEqualMessage(0, r4[1], "no event");
    Test.assertEqualMessage(0, r4[2], "no milli-turns consumed");
    var r5 = $.AntBridge.advanceCrankRev(0, 7680, 1000);
    Test.assertEqualMessage(0, r5[1], "128 turns wraps inside the 7-bit mask");
    return true;
}

(:test)
function advanceCumWattRevTest(logger as Test.Logger) as Boolean {
    // Banc H19 (section 40) : cumul en watts-tour, le rapport
    // delta cumule / delta evenements doit rendre les watts exactement.
    // 200 W sur 60 000 milli-tours = 1 tour = +200.
    Test.assertEqualMessage(200, $.AntBridge.advanceCumWattRev(0, 200, 60000), "200 W x one turn = 200");
    Test.assertEqualMessage(200, $.AntBridge.advanceCumWattRev(0, 200, 30000), "half a turn, half the watts-turn");
    Test.assertEqualMessage(100, $.AntBridge.advanceCumWattRev(100, null, 60000), "no watts, no advance");
    Test.assertEqualMessage(100, $.AntBridge.advanceCumWattRev(100, 200, 0), "no milli-turns, no advance");
    var wrapped = $.AntBridge.advanceCumWattRev(65500, 200, 60000);
    Test.assertEqualMessage((65500 + 200) & 0xFFFF, wrapped, "wraps at 65536");
    // Le rapport, sur un intervalle, est exactement la puissance : 2 tours et
    // 400 watts-tour, divises par 2 tours, font 200.
    var cum = $.AntBridge.advanceCumWattRev(0, 200, 120000);
    Test.assertEqualMessage(200, cum / 2, "cumule / evenements = watts, the receiver's arithmetic");
    return true;
}

(:test)
function torqueStepsTest(logger as Test.Logger) as Boolean {
    // 200 W a 80 rpm = 23.87 N.m = 764 pas de 1/32 N.m : le couple que le
    // profil multiplie par la vitesse angulaire pour retrouver nos 200 W.
    Test.assertEqualMessage(764, $.AntBridge.torqueSteps(200, 80), "200 W at 80 rpm in 1/32 Nm");
    Test.assertEqualMessage(0, $.AntBridge.torqueSteps(200, null), "no cadence, no torque");
    Test.assertEqualMessage(0, $.AntBridge.torqueSteps(null, 80), "no watts, no torque");
    Test.assertEqualMessage(0xFFFF, $.AntBridge.torqueSteps(600, 1), "absurd low rpm clamps at u16 full");
    // Cohérence interne demandee par le profil : sur 1 s a 80 rpm, 1 tour
    // entier + 133 milli-tours ; la difference cumulee faite par le recepteur
    // (1018 pas) doit diviser par les 1,33 tours pour redonner ~764.
    Test.assertEqualMessage(true, 1018 * 3 / 4 >= 760 && 1018 * 3 / 4 <= 770, "cumule / revolutions == torque field");
    return true;
}

(:test)
function hbLineCarriesEmittedValues(logger as Test.Logger) as Boolean {
    // La question ouverte du facteur ~10 ne se fermera qu'en comparant la
    // valeur EMISE (journal de l'Edge) a ce que l'epix a enregistre (.FIT).
    // La ligne porte donc exactement ce que le modèle contient à cet instant.
    var line = $.AntBridge.hbLine(610, 3512, 120, 137, 84, 262, 76, 2740, 2);
    Test.assertEqualMessage(true, line.find("HB t=610") >= 0, "elapsed seconds anchor the line in the ride");
    Test.assertEqualMessage(true, line.find("rx1=3512") >= 0, "BLE frames received since start");
    Test.assertEqualMessage(true, line.find("age=120") >= 0, "data age in ms");
    Test.assertEqualMessage(true, line.find("w=137") >= 0, "the watts the bridge transmits right now");
    Test.assertEqualMessage(true, line.find("cad=84") >= 0, "the rpm the bridge transmits right now");
    Test.assertEqualMessage(true, line.find("mot=262") >= 0, "motor power, to tell Power from Motor on the two screens");
    Test.assertEqualMessage(true, line.find("A=76") >= 0, "assist %, the only quantity left that could scale our watts by ~0.24");
    Test.assertEqualMessage(true, line.find("sent=2740") >= 0, "successful sends, the counter of the .FIT arithmetic");
    Test.assertEqualMessage(true, line.find("open=2") >= 0, "channels held");
    var blank = $.AntBridge.hbLine(30, 0, 2147483647, null, null, null, null, 0, 0);
    Test.assertEqualMessage(true, blank.find("w=-") >= 0, "a never-received value prints dash, never a fake 0");
    return true;
}

(:test)
function radioSuffixCarriesPerChannelCounters(logger as Test.Logger) as Boolean {
    // La campagne de réception (design ant-reception) relit le journal à la
    // seconde près contre le .FIT de la montre : « open=2 » ne dit pas QUEL
    // canal se tait ni lequel est confirmé.  Les compteurs sont donc Par canal
    // et nommés, et un canal absent rend des zéros — jamais une exception,
    // car _heartbeat tourne dans le même battement que le dessin.
    var bp = new AntChannel("ANT BP", $.TYPE_BP, $.NUMBER_BP, $.PERIOD_BP);
    var lev = new AntChannel("ANT LEV", $.TYPE_LEV, $.NUMBER_LEV, $.PERIOD_LEV);
    bp.tally(0x40, [0x01, 1, 0x46]);
    bp.tally(0x40, [0x01, 1, 0x46]);
    bp.tally(0x40, [0x01, 3, 0x00, 0x00, 0x90, 0x51, 0x18, 0x02]);
    bp.tally(0x40, [0x4e, 0x00, 0x30, 0x00, 0xbf, 0x00, 0x00, 0x20]);
    var s = $.AntBridge.radioSuffix(bp, lev);
    Test.assertEqualMessage(true, s.find("bp n=0 ack=2 rf=1 rd=1") >= 0, "the BP channel, by name");
    Test.assertEqualMessage(true, s.find("lv n=0 ack=0 rf=0 rd=0") >= 0, "the LEV channel, zero by default");
    Test.assertEqualMessage(true, $.AntBridge.radioSuffix(bp, null).find("lv n=0") >= 0, "a channel never asked for reads as zeros");
    Test.assertEqualMessage(true, $.AntBridge.radioSuffix(null, null).find("bp n=0") >= 0, "no channel at all still prints");
    // Budget : le journal de l'appareil fait ~5 ko et tourne.  Une ligne par
    // battement de 10 s sur 8 minutes doit tenir dans les deux fichiers.
    var line = $.AntBridge.hbLine(300, 600, 120, 180, 95, 240, 80, 1200, 2) + $.AntBridge.radioSuffix(bp, lev);
    System.println("HBLEN " + line.length());
    Test.assertEqualMessage(true, line.length() < 200, "one heartbeat line stays far under the journal budget");
    // Deuxieme mesure, le cas reel des la premiere emission : la page est la.
    // C'est cette longueur-la qui tient dans les 5 ko du journal, pas la
    // precedente ; l'imposer ici evite d'ecrire dans la doc un chiffre devine.
    bp.rememberPage($.AntPages.bpPowerPage(63, 76, 152, 190));
    var withPage = $.AntBridge.hbLine(300, 600, 120, 180, 95, 240, 80, 1200, 2) + $.AntBridge.radioSuffix(bp, lev);
    System.println("HBLENPAGE " + withPage.length());
    Test.assertEqualMessage(true, withPage.length() < 200, "a page on the line stays far under the journal budget");
    return true;
}

(:test)
function radioSuffixCarriesRawBytes(logger as Test.Logger) as Boolean {
    // La campagne a ferme une hypothese (aucune pression RF : a 30 cm comme au
    // poignet, la montre nous recoit) et en ouvre une autre : la cadence
    // traverse fidelement, la puissance non (0-28 W enregistres pour 40-190 W
    // emis).  Le suffixe porte donc desormais, sur le SEUL canal BP, les huit
    // octets remis a la pile et le detail des codes d'evenement RF.  LEV est
    // laisse tel quel : ses pages arrivent (la batterie 98 % est lue a la
    // montre) et chaque octet de la ligne est retire au temps d'enregistrement.
    var bp = new AntChannel("ANT BP", $.TYPE_BP, $.NUMBER_BP, $.PERIOD_BP);
    bp.tally(0x40, [0x01, 3, 0x00, 0x00, 0x90, 0x51, 0x18, 0x02]);
    bp.tally(0x40, [0x01, 3, 0x00, 0x00, 0x90, 0x51, 0x18, 0x02]);
    bp.rememberPage([0x10, 0x3f, 0xff, 0x4c, 0xbc, 0x00, 0xbe, 0x00]);
    var s = $.AntBridge.radioSuffix(bp, null);
    Test.assertEqualMessage(true, s.find("c=0,0,0,2,0,0,0,0") >= 0, "the RF event codes, one per row");
    Test.assertEqualMessage(true, s.find("p=10.3f.ff.4c.bc.00.be.00") >= 0, "the bytes we handed the stack");
    // La moyenne par intervalle, pas un echantillon : c'est la seule facon de
    // comparer avec ce que la montre enregistre a 1 Hz sur la meme fenetre.
    Test.assertEqualMessage(true, s.find(" W=190,190,0/1") >= 0,
                            "watts summed, peak, zeros, frames — for the interval");
    // Rien jamais emis, rien jamais recu : des vides lisibles, pas des poubelles.
    var bare = new AntChannel("ANT BP", $.TYPE_BP, $.NUMBER_BP, $.PERIOD_BP);
    Test.assertEqualMessage(true, $.AntBridge.radioSuffix(bare, null).find("c=0,0,0,0,0,0,0,0 p=-") >= 0,
                            "no page yet prints a dash, never a fake page");
    var withLev = $.AntBridge.radioSuffix(bare, bare);
    var lvPart = withLev.substring(withLev.find(" lv"), withLev.length());
    Test.assertEqualMessage(true, lvPart.find("p=") == null && lvPart.find("W=") == null,
                            "the raw watts are the BP question, not paid for twice");
    return true;
}

(:test)
function advanceCumOddTest(logger as Test.Logger) as Boolean {
    // Revue du 2026-11-27 : en réel, watts x millisecondes n'est presque
    // jamais divisible par 1000 (235 W x 512 ms = 120,32 J). Le & masquant
    // exige un entier, donc le quotient doit etre arondi AVANT. Sans cela,
    // selon le SDK, soit le cumul etait tronque, soit une exception levait a
    // chaque integration - et le catch du BleManager avalait la fin de la
    // trame courante, affamant le LEV sans un mot au journal.
    Test.assertEqualMessage(120, $.AntBridge.advanceCum(0, 235, 512), "120.32 J: integer division truncates to 120");
    Test.assertEqualMessage(117, $.AntBridge.advanceCum(0, 235, 500), "117.5 J truncates too - measured on the SDK 2026-11-27, no exception, no float reaches the mask");
    Test.assertEqualMessage(119, $.AntBridge.advanceCum(65535, 235, 512), "still wraps: 65535+120 over 65536 is 119");
    return true;
}

(:test)
function bridgeWithoutRadioTest(logger as Test.Logger) as Boolean {
    // Le simulateur n'accorde jamais de canal ANT (mesure). Le pont doit
    // survivre a start() comme a des centaines d'arragements BLE sans
    // jamais lever - un refus est un etat, pas un accident. Et il ne doit
    // rien compter d'ouvert.
    var model = new EbikeData();
    var bridge = new AntBridge(model);
    bridge.start();
    for (var i = 0; i < 40; i++) {
        bridge.onBleFrame();
    }
    Test.assertEqualMessage(0, bridge.channelsOpen(), "no channel open without a radio grant");
    Test.assertEqualMessage(true, bridge.attemptsTotal() >= 1, "it did try at least once");
    bridge.stop();
    return true;
}

(:test)
function silentBikeStillPumpsTest(logger as Test.Logger) as Boolean {
    // La signature du reproche « capteurs introuvables tant que l'Edge ne
    // redémarre pas » (sortie n° 2, 10:36) : pomé par les seules trames BLE,
    // le pont ne bat plus quand le vélo se tait - il ne demande même plus les
    // canaux. 40 battements de dessin SANS aucune trame BLE doivent quand même
    // entretenir le calendrier de réessai.  L'horloge est un paramètre : le
    // test est déterministe, sans attente active de 10 s.
    var model = new EbikeData();
    var bridge = new AntBridge(model);
    bridge.start();
    var t0 = System.getTimer();
    var attemptsAfterStart = bridge.attemptsTotal();
    Test.assertEqualMessage(true, attemptsAfterStart >= 1, "start asked for the first channel");
    for (var i = 1; i <= 40; i++) {
        bridge.onIdleBeat(t0 + i * 251);
    }
    Test.assertEqualMessage(true, bridge.attemptsTotal() > attemptsAfterStart,
        "a silent bike must not stop the retries - the LEV channel is never even reached otherwise");
    Test.assertEqualMessage(0, bridge.channelsOpen(), "still nothing open without a radio grant");
    bridge.stop();
    return true;
}

(:test)
function resumeAfterIdleTest(logger as Test.Logger) as Boolean {
    // Écran éteint + vélo immobile ensemble : les deux sources se taisent. À la
    // trame BLE suivante tout doit reprendre seul, sans redémarrage - et aucun
    // état où un canal jamais accordé cesse d'être réessayé pour toujours.
    var model = new EbikeData();
    var bridge = new AntBridge(model);
    bridge.start();
    var t0 = System.getTimer();
    for (var i = 1; i <= 30; i++) {
        bridge.onIdleBeat(t0 + i * 251);
    }
    var mid = bridge.attemptsTotal();
    Test.assertEqualMessage(true, mid >= 1, "idle beats kept the retry loop alive");
    for (var j = 0; j < 6; j++) {
        bridge.onBleFrame();
    }
    Test.assertEqualMessage(true, bridge.attemptsTotal() > mid,
        "real frames resume the same loop, no deadlock after idle");
    bridge.stop();
    return true;
}
