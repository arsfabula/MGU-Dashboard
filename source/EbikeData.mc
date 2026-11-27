import Toybox.Lang;
import Toybox.System;
import Toybox.Test;

//! Au-delà de ce délai sans trame BLE utile, la valeur est périmée : l'air
//! ANT+ émet les marqueurs invalides (0xFF / 0) du profil, l'écran affiche
//! « -- », le journal horodate l'âge.  Elle a vécu un temps dans AntBridge ;
//! un doublement silencieux de cette règle est exactement ce qui a laissé
//! l'écran figé pendant les 303 dernières secondes de la sortie n° 2
//! (docs/HANDOFF-ANT-BRIDGE.md §11) — elle vit ici, pour tout le projet.
const STALE_MS = 10000;

//! Âge d'un modèle qui n'a jamais rien reçu (ou d'un tampon lu à travers le
//! rebouclage de System.getTimer()).  Plus grand que tout âge réel : les
//! comparaisons restent < STALE_MS / >= STALE_MS sans cas particulier.
const AGE_UNKNOWN = 0x7FFFFFFF;

class EbikeData {
    public var connected as Boolean = false;
    public var bikeName as String? = null;
    public var speedKmh as Float? = null;
    public var powerW as Number? = null;
    //! 3 s moving average of the rider power: what the gauge draws. powerW
    //! stays raw because the FIT record must keep the instantaneous samples.
    public var powerW3s as Number? = null;
    public var motorPowerW as Number? = null;
    public var cadenceRpm as Number? = null;
    public var torqueNm as Number? = null;
    public var assistPercent as Number? = null;
    public var assistMode as Number? = null;
    public var batterySoc as Number? = null;
    public var rangeKm as Number? = null;
    public var temperatureC as Float? = null;
    public var altitudeM as Number? = null;
    public var odometerKm as Float? = null;
    public var tripTimeS as Number? = null;
    public var tripDistanceKm as Float? = null;
    public var avgSpeedKmh as Float? = null;
    public var maxSpeedKmh as Float? = null;
    public var lastUpdate as Number = 0;

    //! Instrumentation temporaire : notifications RX1 reçues depuis le début
    //! (le débit réel du vélo, à comparer aux trames émises et au .FIT).
    public var rx1Frames as Number = 0;

    //! Rider-power samples kept for the 3 s moving average drawn by the gauge.
    //! 32 slots cover the window up to ~10 samples/s (RX1 is faster than 1 Hz
    //! but well below that); entries older than the window are skipped.
    private const PW_WINDOW_MS = 3000;
    private const PW_SLOTS = 32;
    private var _pwT as Array<Number>;
    private var _pwV as Array<Number>;
    private var _pwHead as Number = 0;
    private var _pwCount as Number = 0;

    public function initialize() {
        _pwT = new [PW_SLOTS] as Array<Number>;
        _pwV = new [PW_SLOTS] as Array<Number>;
        for (var i = 0; i < PW_SLOTS; i++) {
            _pwT[i] = 0;
            _pwV[i] = 0;
        }
    }

    //! Records one rider-power sample (raw value kept in powerW) and refreshes
    //! the 3 s moving average that the gauge draws. Called from the RX1 decoder
    //! and from the demo tick, so the window keeps filling even when another
    //! data page is displayed.
    public function setPower(w as Number) as Void {
        powerW = w;
        var now = System.getTimer();
        var i = _pwHead;
        _pwT[i] = now;
        _pwV[i] = w;
        _pwHead = (i + 1) % PW_SLOTS;
        if (_pwCount < PW_SLOTS) {
            _pwCount++;
        }
        _recomputePower3s(now);
    }

    //! Averages the samples of the last PW_WINDOW_MS ms. System.getTimer()
    //! wraps after ~24.8 days of uptime: an entry stamped ahead of now predates
    //! the wrap, so it counts as stale (same treatment as BleManager).
    private function _recomputePower3s(now as Number) as Void {
        var sum = 0;
        var n = 0;
        for (var k = 0; k < _pwCount; k++) {
            var idx = (_pwHead - _pwCount + k + PW_SLOTS * 2) % PW_SLOTS;
            var t = _pwT[idx];
            if (now >= t && now - t <= PW_WINDOW_MS) {
                sum += _pwV[idx];
                n++;
            }
        }
        if (n == 0) {
            powerW3s = powerW;
            return;
        }
        powerW3s = (sum + n / 2) / n;
    }

    //! Une notification RX1 de plus (appelé par le BleManager, branche RX1
    //! seulement — pas les pages batterie/assistance, qui ne portent ni
    //! puissance ni cadence).
    public function noteRx1() as Void {
        rx1Frames++;
    }

    //! Millisecondes depuis la dernière trame utile, horloge fournie par
    //! l'appelant (System.getTimer() au moment du dessin ou du pompage).
    //! Répond AGE_UNKNOWN quand rien n'a jamais été reçu — lastUpdate posé à 0
    //! par initialize et par reset — ou quand now précède le tampon : le timer
    //! boucle après ~24,8 j de marche, un tampon « devant nous » vient d'avant
    //! le rebouclage.  Jamais un âge négatif, jamais l'âge depuis l'an 0.
    public function ageMs(now as Number) as Number {
        if (lastUpdate == 0 || now < lastUpdate) {
            return AGE_UNKNOWN;
        }
        return now - lastUpdate;
    }

    public function reset() {
        connected = false;
        bikeName = null;
        speedKmh = null;
        powerW = null;
        powerW3s = null;
        _pwHead = 0;
        _pwCount = 0;
        motorPowerW = null;
        cadenceRpm = null;
        torqueNm = null;
        assistPercent = null;
        assistMode = null;
        batterySoc = null;
        rangeKm = null;
        temperatureC = null;
        altitudeM = null;
        odometerKm = null;
        tripTimeS = null;
        tripDistanceKm = null;
        avgSpeedKmh = null;
        maxSpeedKmh = null;
        lastUpdate = 0;
    }
}

//! ---------------------------------------------------------------------------
//! Fraîcheur du modèle.  Une seule horloge, un seul seuil pour tout le projet :
//! l'écran, l'air ANT+ et le journal doivent répondre la même chose à « depuis
//! quand ? ».  Le seuil vit ici (AntBridge ne le redéfinit plus) parce que la
//! question se pose d'abord du modèle.  Mesuré 2026-11-27 : le FD6D notifie à
//! 5,75/s en roue et ~0,4/s à l'arrêt — un modèle sans trame récente n'est pas
//! un vélo à zéro, c'est un vélo qui ne parle plus.
//! ---------------------------------------------------------------------------

(:test)
function dataAgeTest(logger as Test.Logger) as Boolean {
    var now = System.getTimer();

    // Horloge explicite en paramètre : le calcul est exact, pas au ±50 ms près.
    var m = new EbikeData();
    m.lastUpdate = now - 42000;
    Test.assertEqualMessage(42000, m.ageMs(now), "42 s old answers 42000 ms");
    Test.assertEqualMessage(true, m.ageMs(now) >= $.STALE_MS, "42 s is stale");

    // Rien jamais reçu (lastUpdate posé par initialize, remis à 0 par reset) :
    // âge « inconnu », et jamais un nombre d'années depuis l'an 0 du timer.
    var fresh0 = new EbikeData();
    Test.assertEqualMessage(true, fresh0.ageMs(now) >= $.AGE_UNKNOWN / 2, "never updated is unknown age");

    // System.getTimer() boucle après ~24,8 j : un tampon posé « après » now est
    // un tampon d'avant le rebouclage.  Il compte comme inconnu, jamais 0 ms.
    var m3 = new EbikeData();
    m3.lastUpdate = now + 5000;
    Test.assertEqualMessage(true, m3.ageMs(now) >= $.AGE_UNKNOWN / 2, "stamp ahead of now (wrap) is unknown");

    // Fres : la fenêtre du seuil est large, seule la borne importe ici.
    var m4 = new EbikeData();
    m4.lastUpdate = now - 200;
    Test.assertEqualMessage(200, m4.ageMs(now), "200 ms old answers 200");
    Test.assertEqualMessage(true, m4.ageMs(now) < $.STALE_MS, "200 ms is fresh");

    // Le seuil unique du projet : 10 s, la valeur déjà utilisée par le pont.
    Test.assertEqualMessage(10000, $.STALE_MS, "single project-wide stale threshold");
    return true;
}

(:test)
function rx1CountedTest(logger as Test.Logger) as Boolean {
    // Compteur du flux RX1 (l'instrumentation de la sortie) : il doit compter
    // ce que le vélo annonce, pas ce que l'écran dessine. Le branchement
    // (quelle notification incrémente) est de la responsabilité du BleManager
    // — la sortie le jugera, la HB le révélera ; ce test verrouille le
    // primitif : démarrer à zéro, avancer d'un, survivre au redémarrage.
    var m = new EbikeData();
    Test.assertEqualMessage(0, m.rx1Frames, "starts at zero");
    m.noteRx1();
    m.noteRx1();
    m.noteRx1();
    Test.assertEqualMessage(3, m.rx1Frames, "one per announced frame");
    return true;
}
