import Toybox.Activity;
import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.Test;
import Toybox.UserProfile;

// Property ids as declared in resources/settings.xml.  No dots on purpose: the
// same id is the Application.Properties key read by EbikeConfig AND the
// @Properties.<id> reference in settings.xml; dotted ids risk the resource
// parser.  These replaced the dotted "cfg.*" storage keys of 2026-11-28 when
// the app-settings channel was added (nothing was ever stored under the old
// keys on the Edge - its field menu is unreachable, see D5).
const CFG_KEY_DEMO = "cfgDemo";
const CFG_KEY_LABELS = "cfgLabels";
const CFG_KEY_METRIC_MOTOR_POWER = "cfgMetricMotorPower";
const CFG_KEY_METRIC_CADENCE = "cfgMetricCadence";
const CFG_KEY_METRIC_ASSIST = "cfgMetricAssist";
const CFG_KEY_METRIC_BATTERY = "cfgMetricBattery";
const CFG_KEY_METRIC_RANGE = "cfgMetricRange";
const CFG_KEY_FTP = "cfgFtp";
const CFG_KEY_BRIDGE = "cfgBridge";

//! Bench H8 knob: product behavior again — real ride, level 0, with the held
//! 1 s emission (docs/HANDOFF-ANT-BRIDGE.md §25).
//! Banc H13 (docs/HANDOFF-ANT-BRIDGE.md §32) : chemin PRODUIT (vélo réel,
//! niveau 0) avec la souscription réduite à 4 caractéristiques et TEST_WATTS
//! constant. Si la montre enregistre enfin nos 200 W, la charge des
//! notifications était le déclencheur et cette réduction part en production.
//! false = production (c'est le cas testé ici).
const FORCE_DEMO = false;

//! Marqueurs de banc (docs/HANDOFF-ANT-BRIDGE.md §32) : en démo, le flux BLE
//! est écarté du modèle ; et le départ du scan est journalisé ("BLE SCAN on")
//! dans tous les modes, pour que la chaîne BLE soit vérifiable depuis le
//! journal. Éteints au dépouillement H19 (§41) : la démonstration n'est plus
//! un banc, c'est le produit. false = production.
const BENCH_DEMO_BLE = false;

//! Settings access, two write paths one read path:
//! 1. on-device settings menu (works on watches, never on an Edge Explore) ->
//!    Application.Storage;
//! 2. Garmin Connect Mobile / Express app settings -> application properties,
//!    the only path reachable from an Edge.
//! Read order: storage (explicit local choice wins on the device that made it),
//! then the application property, then the code default.  The property defaults
//! in settings.xml match the code defaults below, so an untouched install reads
//! the same on both paths.
class EbikeConfig {
    //! Demo mode. Bench H6 (docs/HANDOFF-ANT-BRIDGE.md §23): back to the
    //! product behavior - default off, and $.FORCE_DEMO false.  History kept
    //! for the record: the toggle is unreachable on an Edge (no field menu,
    //! D5; GCM app-settings editor does not list a sideloaded app, measured
    //! 2026-11-28) and property defaults are materialized at FIRST install,
    //! an update not resetting them - so the store of this Edge holds
    //! cfgDemo=false either way, and the journal's `APP h6 demo=` line is
    //! the control that proves it.
    public static function isDemo() as Boolean {
        if ($.FORCE_DEMO) {
            return true;
        }
        return _getBool($.CFG_KEY_DEMO, false);
    }

    //! The ANT+ re-emission bridge. Default ON for now (measured 2026-11-27:
    //! the Edge Explore never shows a data field's options menu - neither on
    //! the device nor in the simulator - so an off-by-default toggle would be
    //! unreachable on the very device the bridge targets). Decision D5 said
    //! off; it is on until a way to reach settings is found. The user can
    //! still flip it off once that path exists - the key and the toggle stay.
    public static function isBridgeEnabled() as Boolean {
        return _getBool($.CFG_KEY_BRIDGE, true);
    }

    public static function showLabels() as Boolean {
        return _getBool($.CFG_KEY_LABELS, true);
    }

    public static function isMetricEnabled(key as String) as Boolean {
        return _getBool(key, true);
    }

    //! Explicit rider FTP in watts set on the device: 0 means "auto", i.e. the
    //! field falls back to the user profile's cycling FTP, then to 200 W.
    public static function ftpOverride() as Number {
        var v = _getInt($.CFG_KEY_FTP, 0);
        if (v < 0 || v > 400) {
            return 0;
        }
        return v;
    }

    //! Rider FTP the "auto" setting actually resolves to: the user profile's
    //! cycling FTP when the API is exposed, otherwise 200 W. This is what the
    //! gauge scales against AND what the settings menu / picker show next to
    //! "Auto", so both always agree. The profile read is feature-gated
    //! (getFunctionalThresholdPower exists only from API 5.2.2 on a subset of
    //! bodies) and cached per session; a failed/absent read is retried on the
    //! next call and still yields 200 W.
    public static function autoFtp() as Number {
        var profile = _profileFtp;
        if (profile == null) {
            if (UserProfile has :getFunctionalThresholdPower) {
                try {
                    var v = UserProfile.getFunctionalThresholdPower(Activity.SPORT_CYCLING);
                    if (v instanceof Number && (v as Number) > 0) {
                        profile = v as Number;
                    }
                } catch (ex) {
                }
            }
            _profileFtp = profile;
        }
        if (profile != null && profile > 0) {
            return profile as Number;
        }
        return 200;
    }

    //! Profile FTP read once per session (null until it can be read).
    private static var _profileFtp as Number? = null;

    //! One read for both write paths: local storage first (a deliberate
    //! on-device choice beats a phone-set property), then the application
    //! property set by Garmin Connect Mobile / Express.  getValue() throws on a
    //! key that settings.xml does not declare - that is a build bug, and the
    //! null fallback keeps it from crashing the draw loop while the test below
    //! pins the names.
    private static function _any(key as String) as Object? {
        var value = Application.Storage.getValue(key);
        if (value != null) {
            return value;
        }
        try {
            return Application.Properties.getValue(key);
        } catch (ex) {
            return null;
        }
    }

    private static function _getInt(key as String, def as Number) as Number {
        var value = _any(key);
        if (value instanceof Number) {
            return value as Number;
        }
        return def;
    }

    private static function _getBool(key as String, def as Boolean) as Boolean {
        var value = _any(key);
        if (value == null) {
            return def;
        }
        if (value instanceof Boolean) {
            return value as Boolean;
        }
        return def;
    }
}

(:test)
function configPropertyNamesResolve(logger as Test.Logger) as Boolean {
    // The ids in settings.xml and the CFG_KEY_* constants are ONE name used by
    // two writers (device menu, phone).  A drift between them is silent on the
    // Edge - the field menu is unreachable there - so this test is the drift
    // detector: getValue() throws when settings.xml does not declare the key.
    // Reading through EbikeConfig also pins the defaults: an untouched install
    // must read the same on both paths.
    Test.assertEqualMessage($.FORCE_DEMO, $.EbikeConfig.isDemo(), "isDemo follows the compile knob (bench H8: false, product behavior)");
    Test.assertEqualMessage(true, $.EbikeConfig.isBridgeEnabled(), "bridge on by default (D5: the phone path is the only reachable one on an Edge)");
    Test.assertEqualMessage(true, $.EbikeConfig.showLabels(), "labels on by default");
    Test.assertEqualMessage(true, $.EbikeConfig.isMetricEnabled($.CFG_KEY_METRIC_ASSIST), "metrics on by default");
    Test.assertEqualMessage(0, $.EbikeConfig.ftpOverride(), "FTP auto by default");
    try {
        Application.Properties.getValue($.CFG_KEY_DEMO);
    } catch (ex) {
        Test.assertEqualMessage(true, false, "cfgDemo must be declared in settings.xml");
    }
    try {
        Application.Properties.getValue($.CFG_KEY_BRIDGE);
    } catch (ex) {
        Test.assertEqualMessage(true, false, "cfgBridge must be declared in settings.xml");
    }
    return true;
}
