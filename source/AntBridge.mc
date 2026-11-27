import Toybox.Lang;
import Toybox.System;
import Toybox.Test;

//! ---------------------------------------------------------------------------
//! Le pont : ce que le BLE Sigma/FD6D donne au modèle est rejoué sur deux
//! canaux ANT+ maître (Bicycle Power 252/11, LEV 253/20).  Il n'a AUCUNE
//! logique radio lui-même : tout passe par AntChannel, et la mise en page des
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
            if (bp.isOpen()) {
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
        _heartbeat();
    }

    //! Ligne d'instrumentation temporaire (la question ouverte du facteur
    //! ~10, docs/HANDOFF-ANT-BRIDGE.md §11) : ce que le modèle contient et ce
    //! que le pont a émis, à 30 s près, en face du .FIT de l'epix. Elle
    //! repartira quand la réponse sera dans le journal.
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
                sent,
                channelsOpen()
            )
        );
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

    //! L'indicateur d'acquisition (decision D7), pret a entrer dans une
    //! cellule du champ : « 0/2 », « 1/2 » ou « 2/2 », et l'âge des données
    //! depuis la derniere trame utile.  Le compteur de tentatives est sorti
    //! de l'UI (il reste dans stateLine, le journal) : ce qui rendait
    //! l'ecran lisible pendant les 303 s figees de la sortie n° 2, c'est
    //! l'age, pas le nombre d'essais.
    public function statusCell() as [String, String] {
        var age = _model.ageMs(System.getTimer());
        return [channelsOpen().toString() + "/2", ageLabel(age)];
    }

    //! Secondes entieres depuis la derniere trame, bornees a « 999s » :
    //! AGE_UNKNOWN (rien jamais, ou tampon lu a travers le rebouclage du
    //! timer) comme 999 s — l'afficheur ne doit jamais voir un nombre geant.
    public static function ageLabel(age as Number) as String {
        if (age >= $.AGE_UNKNOWN / 2) {
            return "999s";
        }
        var secs = age / 1000;
        if (secs > 999) {
            secs = 999;
        }
        return secs.toString() + "s";
    }

    //! Une ligne, à la demande (événements de l'enregistreur, onStop) : l'état
    //! des deux canaux dans un ordre fixe, pour que deux sorties se relisent
    //! côte à côte.  Jamais appelé à chaque trame.
    public function logSummary(what as String) as Void {
        var bp = _bp;
        var lev = _lev;
        var line = bp == null ? "ANT BP NONE" : bp.stateLine();
        line += " | ";
        line += lev == null ? "ANT LEV WAIT" : lev.stateLine();
        System.println(what + " " + line);
    }

    //! Une valeur fraîche passe telle quelle ; périmée, elle devient null et
    //! le constructeur de page mettra le marqueur invalide du profil.  Une
    //! donnée absente ne ferme jamais un canal.
    public static function gate(value as Number?, fresh as Boolean) as Number? {
        if (!fresh) {
            return null;
        }
        return value;
    }

    //! Mise en forme de la ligne d'état (voir _heartbeat) — pure, parce que
    //! c'est elle qui sera relue ligne à ligne contre le .FIT de la montre.
    //! « - » est un jamais-reçu, distinct d'un 0 que le vélo a réellement dit.
    public static function hbLine(elapsedS as Number, rx1 as Number, age as Number, watts as Number?, cadence as Number?, motorW as Number?, sent as Number, open as Number) as String {
        return "HB t=" + elapsedS.toString()
            + " rx1=" + rx1.toString()
            + " age=" + age.toString()
            + " w=" + _hbv(watts)
            + " cad=" + _hbv(cadence)
            + " mot=" + _hbv(motorW)
            + " sent=" + sent.toString()
            + " open=" + open.toString();
    }

    private static function _hbv(v as Number?) as String {
        if (v == null) {
            return "-";
        }
        return v.toString();
    }

    //! Le cumul d'énergie en joules, intégration de la puissance instantanée.
    //! Boucle à 16 bits sans qu'on lui prête de sens : mesuré dans le .FIT,
    //! le récepteur intègre son propre total et ignore ce champ.  watts et
    //! dtMs viennent tous deux d'entiers (parseur BLE, System.getTimer) : la
    //! division entière TRONQUE, mesuré sur le SDK le 2026-11-27 — perte
    //! bornée à moins de 1 J par trame, aucun flottant n'atteint le masque.
    public static function advanceCum(cum as Number, watts as Number?, dtMs as Number) as Number {
        var w = watts;
        if (w == null || dtMs <= 0) {
            return cum;
        }
        return (cum + (w * dtMs) / 1000) & 0xFFFF;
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
    //! pédales), la cadence, et notre cumul intégré depuis le dernier pas.
    private function emitBpPower(ch as AntChannel) as Void {
        var now = System.getTimer();
        var dt = now - _lastCumMs;
        _lastCumMs = now;
        if (dt > $.CUM_MAX_STEP_MS) {
            // démarrage, réveil : ce trou n'est pas une intégration
            dt = 0;
        }
        var fresh = isFresh();
        var watts = $.AntBridge.gate(_model.powerW, fresh);
        _cumJoules = $.AntBridge.advanceCum(_cumJoules, watts, dt);
        var cadence = $.AntBridge.gate(_model.cadenceRpm, fresh);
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
function statusCellTest(logger as Test.Logger) as Boolean {
    // L'indicateur d'acquisition (decision D7) : canaux ouverts sur 2, et
    // l'âge des données - un pont qui répète les dernières valeurs doit se
    // voir. Sans radio, sans start() : « 0/2 » et le modèle n'a rien reçu.
    var bridge = new AntBridge(new EbikeData());
    var cell = bridge.statusCell();
    Test.assertEqualMessage("0/2", cell[0], "no channel counted before any acquire");
    Test.assertEqualMessage("999s", cell[1], "a model that never spoke has no age to show");
    return true;
}

(:test)
function statusCellAgeTest(logger as Test.Logger) as Boolean {
    // L'âge remplace le compteur de tentatives (l'écran figé de la sortie
    // n° 2 devait être lisible sans le journal) : secondes entières depuis la
    // dernière trame utile, 0 s quand c'est frais, 999 s quand rien jamais.
    var model = new EbikeData();
    var bridge = new AntBridge(model);
    model.lastUpdate = System.getTimer() - 42000;
    var cell = bridge.statusCell();
    Test.assertEqualMessage("0/2", cell[0], "the channel count is untouched");
    Test.assertEqualMessage("42s", cell[1], "42 s old shows 42s");
    Test.assertEqualMessage("42s", $.AntBridge.ageLabel(42000), "pure on the number");
    Test.assertEqualMessage("0s", $.AntBridge.ageLabel(0), "fresh shows 0s");
    Test.assertEqualMessage("0s", $.AntBridge.ageLabel(999), "under a second is still 0s");
    Test.assertEqualMessage("1s", $.AntBridge.ageLabel(1500), "whole seconds, truncated");
    Test.assertEqualMessage("999s", $.AntBridge.ageLabel($.AGE_UNKNOWN), "never updated shows 999s");
    Test.assertEqualMessage("999s", $.AntBridge.ageLabel(0x7FFFFFFE), "absurd ages are capped, never a giant");
    return true;
}

(:test)
function hbLineCarriesEmittedValues(logger as Test.Logger) as Boolean {
    // La question ouverte du facteur ~10 ne se fermera qu'en comparant la
    // valeur EMISE (journal de l'Edge) a ce que l'epix a enregistre (.FIT).
    // La ligne porte donc exactement ce que le modèle contient à cet instant.
    var line = $.AntBridge.hbLine(610, 3512, 120, 137, 84, 262, 2740, 2);
    Test.assertEqualMessage(true, line.find("HB t=610") >= 0, "elapsed seconds anchor the line in the ride");
    Test.assertEqualMessage(true, line.find("rx1=3512") >= 0, "BLE frames received since start");
    Test.assertEqualMessage(true, line.find("age=120") >= 0, "data age in ms");
    Test.assertEqualMessage(true, line.find("w=137") >= 0, "the watts the bridge transmits right now");
    Test.assertEqualMessage(true, line.find("cad=84") >= 0, "the rpm the bridge transmits right now");
    Test.assertEqualMessage(true, line.find("mot=262") >= 0, "motor power, to tell Power from Motor on the two screens");
    Test.assertEqualMessage(true, line.find("sent=2740") >= 0, "successful sends, the counter of the .FIT arithmetic");
    Test.assertEqualMessage(true, line.find("open=2") >= 0, "channels held");
    var blank = $.AntBridge.hbLine(30, 0, 2147483647, null, null, null, 0, 0);
    Test.assertEqualMessage(true, blank.find("w=-") >= 0, "a never-received value prints dash, never a fake 0");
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
