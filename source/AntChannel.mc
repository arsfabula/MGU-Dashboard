import Toybox.Ant;
import Toybox.Lang;
import Toybox.System;
import Toybox.Test;

//! ---------------------------------------------------------------------------
//! Un canal ANT+ maître, et la machine à états autour : fermé → tentative →
//! ouvert ou refusé → réessai.  La forme vient du banc MasterChannel v0.0.5
//! (38 acquisitions accordées sur l'Edge Explore, 2026-11-26) ; les trois
//! pièges payés là-bas sont gardés tels quels : rien entre le `try` et son
//! `catch`, le canal est membre dès le constructeur avant que quoi que ce soit
//! lève, un canal acquis sans configuration n'est jamais relâché en silence.
//!
//! Différences assumées avec la sonde : pas de classe Trace — le produit ne
//! journalise que des transitions et des échecs nommés, avec un budget par
//! canal (le LOGS/.TXT de l'appareil tourne à ~5 ko et perd sa tête) ; et
//! pas de log des accus REPLY, qui ne sont pas des transitions.
//! ---------------------------------------------------------------------------

//! Les états sont comparés par **nombre**, jamais par leur nom : mesuré sur
//! l'Edge, `_state == "OPEN"` répondait faux alors que _state valait « OPEN »
//! — 38 acquisitions accordées, aucune trame émise.  Les noms ne servent
//! qu'au journal.
const ST_CLOSED = 0;
const ST_OPEN = 1;
const ST_CFGREF = 2;
const ST_OPENREF = 3;
const ST_THREW = 4;

// Budget de journal par canal : au-delà, plus rien n'est écrit — une boucle
// de réessai refusée ne doit pas tourner le journal en boucle elle non plus.
const LOG_LIMIT = 60;

class AntChannel {
    private var _name as String;
    private var _deviceType as Number;
    private var _deviceNumber as Number;
    private var _periodTicks as Number;
    private var _channel as Ant.GenericChannel? = null;
    private var _sent = 0 as Number;
    private var _failed = 0 as Number;
    private var _attempts = 0 as Number;
    private var _acked = 0 as Number;     // 01 01 : la pile radio a confirmé la page
    private var _rfEvents = 0 as Number;  // 01 <code>, code ni 1 ni 7 (le 3 de la sortie)
    private var _foreign = 0 as Number;   // 0x40 d'une autre origine : page reçue sur notre canal
    private var _stateCode = $.ST_CLOSED;
    private var _state = "CLOSED";
    private var _why = "";
    private var _logged = 0 as Number;

    public function initialize(name as String, deviceType as Number, deviceNumber as Number, periodTicks as Number) {
        _name = name;
        _deviceType = deviceType;
        _deviceNumber = deviceNumber;
        _periodTicks = periodTicks;
    }

    public function isOpen() as Boolean {
        return _stateCode == $.ST_OPEN;
    }

    public function stateCode() as Number {
        return _stateCode;
    }

    public function attempts() as Number {
        return _attempts;
    }

    public function sent() as Number {
        return _sent;
    }

    public function failed() as Number {
        return _failed;
    }

    //! Une seule ligne, pour le résumé du pont : c'est l'indicateur
    //! d'acquisition (décision D7) et la trace de reprise après fermeture.
    public function stateLine() as String {
        return _name + " " + _state + " n=" + _sent + " f=" + _failed + " a=" + _attempts;
    }

    public function markOpen() as Void {
        _stateCode = $.ST_OPEN;
        _state = "OPEN";
        _why = "";
    }

    public function markClosed() as Void {
        _stateCode = $.ST_CLOSED;
        _state = "CLOSED";
    }

    private function markFailed(code as Number, name as String, why as String) as Void {
        _stateCode = code;
        _state = name;
        _why = why;
    }

    //! Une tentative d'acquisition.  Rien ne lève : un refus est un état, pas
    //! un accident, et le pont doit survivre à des centaines de refus (le
    //! simulateur n'accorde jamais de canal — c'est le cas de test).
    public function acquire() as Boolean {
        close();
        _attempts++;
        say(
            "TRY dn=" + _deviceNumber + " dt=" + _deviceType
            + " per=" + _periodTicks + " tt=" + $.TX_TYPE + " rf=" + $.RF_CHANNEL
        );
        try {
            var assignment = new Ant.ChannelAssignment(Ant.CHANNEL_TYPE_TX_NOT_RX, Ant.NETWORK_PRIVATE);
            _channel = new Ant.GenericChannel(method(:onMessage), assignment);
            var channel = _channel;
            //! La relecture getDeviceConfig (« ligne CFG » de la sonde) est
            //! tombée pour la taille du produit : que cette configuration exacte
            //! soit honorée par l'appareil (dn=252 dt=11 per=8182 tt=5) est déjà
            //! prouvé au banc, sonde v0.0.5, même appel, mêmes constantes.
            var config = {
                :deviceNumber => _deviceNumber,
                :deviceType => _deviceType,
                :transmissionType => $.TX_TYPE,
                :messagePeriod => _periodTicks,
                :radioFrequency => $.RF_CHANNEL,
                :networkKey64Bit => $.NETWORK_KEY_64,
                :networkKey128Bit => $.NETWORK_KEY_128
            };
            if (!channel.setDeviceConfig(new Ant.DeviceConfig(config))) {
                markFailed($.ST_CFGREF, "CFGREF", "cfg refused");
                say("FAIL " + _why);
                channel.release();
                _channel = null;
                return false;
            }
            if (!channel.open()) {
                markFailed($.ST_OPENREF, "OPENREF", "open refused");
                say("FAIL " + _why);
                channel.release();
                _channel = null;
                return false;
            }
            markOpen();
            say("OPEN " + stateLine());
            return true;
        } catch (ex) {
            // Un seul catch par try en Monkey C ; le nom vient du texte de
            // describe(), l'objet seul ne rendrait que « Obj: <id> ».
            markFailed($.ST_THREW, "THREW", _describe(ex));
            say("FAIL " + _why);
            // Le canal est délibérément gardé : le constructeur l'a pris avant
            // de lever, et il faut dire ce qu'un canal acquis sans
            // configuration vaut (mesuré au banc, v0.0.12).
            return false;
        }
    }

    public function send(page as Array<Number>) as Boolean {
        var channel = _channel;
        if (channel == null) {
            _failed++;
            return false;
        }
        var message = new Ant.Message();
        message.setPayload(page);
        var ok = false;
        try {
            ok = channel.sendBroadcast(message);
        } catch (ex2) {
            _why = _describe(ex2);
            say("SEND FAIL " + _why);
        }
        if (ok) {
            _sent++;
        } else {
            _failed++;
        }
        return ok;
    }

    public function close() as Void {
        var channel = _channel;
        if (channel != null) {
            try {
                channel.close();
                channel.release();
            } catch (ex) {
                say("CLOSE FAIL " + _describe(ex));
            }
        }
        _channel = null;
        if (_stateCode == $.ST_OPEN) {
            markClosed();
        }
    }

    //! Ce que le radio répond sur ce canal : trié et compté (voir tally), et la
    //! seule transition qui agisse encore ici est le canal fermé par la pile —
    //! sans cette lecture, isOpen() resterait vrai et le pont émettrait dans le
    //! vide, sans réessai (mesuré, sortie Edge du 2026-11-26).
    public function onMessage(message as Ant.Message) as Void {
        var mid = message.messageId;
        var payload = message.getPayload();
        tally(mid, payload);
        if ($.AntSchedule.channelClosed(mid, payload)) {
            handleClosedEvent();
        }
    }

    //! Compte de ce que la pile radio répond à NOS émissions (la campagne de
    //! réception, docs/HANDOFF-ANT-BRIDGE.md §11) : confirmées, événements RF,
    //! et pages d'un autre émetteur reçues sur notre canal.  Le détail
    //! hexadécimal n'est plus journalisé : il a donné son information (les
    //! trois formes sont dans le test) et il consommait l'essentiel des 5 ko du
    //! journal de la sortie.  Compteurs absolus et monotones — les taux se
    //! calculent hors de l'appareil, sur le journal.  Une réponse de
    //! configuration ou un payload tronqué ne compte pas.
    public function tally(messageId as Number?, payload as Array<Number>) as Void {
        var code = $.AntSchedule.rfEventCode(messageId, payload);
        if (code != null) {
            if (code == 1) {
                _acked++;
            } else if (code != 7) {
                // Le code 7 a son chemin et son compteur d'état : le mélanger
                // aux événements RF ferait disparaître la fermeture qui a sauvé
                // la sortie 3.
                _rfEvents++;
            }
            return;
        }
        if ($.AntSchedule.isForeignPage(messageId, payload)) {
            _foreign++;
        }
    }

    public function acked() as Number {
        return _acked;
    }

    public function rfEvents() as Number {
        return _rfEvents;
    }

    public function foreignPages() as Number {
        return _foreign;
    }

    //! La voie de l'événement radio vers la machine à états, séparée de
    //! onMessage pour être testable sans fabriquer d'Ant.Message.
    public function handleClosedEvent() as Void {
        markClosed();
        say("CLOSED BY STACK " + stateLine());
    }

    //! Une ligne de journal, avec budget : transitions et échecs nommés
    //! seulement (l'appelant choisit ce qui est une transition), jamais les
    //! rotations de pages.  Au-delà du budget, silence — le journal de
    //! l'appareil tourne à ~5 ko et perdre la tête est pire que rien.
    private function say(line as String) as Void {
        if (_logged >= $.LOG_LIMIT) {
            return;
        }
        _logged++;
        System.println(_name + " " + line);
    }

    //! Le nom d'une exception, construit une fois : concaténer l'objet seul ne
    //! donne que « Obj: <id> » (mesuré, banc v0.0.12).  Une seule classe est
    //! nommée exprès — le refus de canal est l'échec attendu ; tout le reste
    //! passe par le message de Lang.Exception.
    private function _describe(ex) as String {
        var out = "" + ex;
        if (ex instanceof Ant.UnableToAcquireChannelException) {
            out = out + " Ant.UnableToAcquireChannelException";
        }
        if (ex instanceof Lang.Exception) {
            out = out + " msg " + ex.getErrorMessage();
        }
        return out;
    }
}

//! ---------------------------------------------------------------------------
//! Test de la machine à états (RED d'abord vu ici : « Undefined symbol
//! ':AntChannel' »).
//! ---------------------------------------------------------------------------

(:test)
function channelStateMachineTest(logger as Test.Logger) as Boolean {
    // Le défaut historique (sortie Edge du 2026-11-26, journal BPTXDF1.TXT) :
    // l'etat etait reconnu par chaine, `==` repondait faux, et la sonde avait
    // un canal obtenu sans jamais emettre.  Tout passe donc par les codes.
    var ch = new AntChannel("CH", $.TYPE_BP, $.NUMBER_BP, $.PERIOD_BP);
    Test.assertEqualMessage(false, ch.isOpen(), "closed before any acquire");
    Test.assertEqualMessage($.ST_CLOSED, ch.stateCode(), "state is a numeric code, 0");
    ch.markOpen();
    Test.assertEqualMessage(true, ch.isOpen(), "an obtained channel stays open until closed");
    Test.assertEqualMessage($.ST_OPEN, ch.stateCode(), "open is code 1");
    // La voie par laquelle l'evenement radio 0x40/7 atteint la machine : sans
    // ce hook, isOpen() resterait vrai et le pont emettrait dans le vide.
    ch.handleClosedEvent();
    Test.assertEqualMessage(false, ch.isOpen(), "a channel closed by the stack is closed for us too");
    Test.assertEqualMessage($.ST_CLOSED, ch.stateCode(), "back to code 0");
    Test.assertEqualMessage(0, ch.sent(), "nothing sent on a channel we never used");
    return true;
}

(:test)
function channelRadioCountersTest(logger as Test.Logger) as Boolean {
    // La campagne de réception (docs/HANDOFF-ANT-BRIDGE.md §11, design
    // ant-reception) a besoin de savoir ce que la pile radio répond à NOS
    // trames : confirmées (01 01), événements RF (01 03, le code lu 116 fois
    // sur ce canal), et pages d'un autre émetteur (0x4E, 0x41).  tally() est
    // séparé d'onMessage pour être testable sans fabriquer d'Ant.Message, comme
    // handleClosedEvent au-dessus.
    var ch = new AntChannel("CH", $.TYPE_BP, $.NUMBER_BP, $.PERIOD_BP);
    ch.tally(0x40, [0x01, 1, 0x46]);
    ch.tally(0x40, [0x01, 1, 0x46]);
    ch.tally(0x40, [0x01, 3, 0x00, 0x00, 0x90, 0x51, 0x18, 0x02]);
    ch.tally(0x40, [0x4e, 0x00, 0x30, 0x00, 0xbf, 0x00, 0x00, 0x20]);
    ch.tally(0x42, [0x51, 0x01]);
    ch.tally(0x40, []);
    Test.assertEqualMessage(2, ch.acked(), "two confirmations of our own pages");
    Test.assertEqualMessage(1, ch.rfEvents(), "one RF event, the code 3 of the ride");
    Test.assertEqualMessage(1, ch.foreignPages(), "one page from another transmitter");
    // Une fermeture par la pile est un événement, pas une page étrangère : le
    // chemin CLOSED BY STACK doit rester compté à part, lui qui a sauvé la
    // sortie 3.
    ch.tally(0x40, [0x01, 7, 0x46]);
    Test.assertEqualMessage(1, ch.foreignPages(), "a closure is not a foreign page");
    Test.assertEqualMessage(1, ch.rfEvents(), "a closure is not counted as an RF event either");
    Test.assertEqualMessage(2, ch.acked(), "confirmations untouched by the rest");
    return true;
}
