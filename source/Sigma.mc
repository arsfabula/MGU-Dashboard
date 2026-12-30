import Toybox.Lang;
import Toybox.Test;

//! Decoder for the Sigma frames broadcast by the bike's 0000fd6d service
//! (lib com.sitael.SERIAL_SIGMA_EBIKE_Lib). Each FD6D characteristic
//! 0000000N (RX1..RX8) carries one SIGMA message — see docs/PROTOCOL.md §S.2
//! for the full RX1..RX8 mapping and statuses. Decoded here: RX1 (RIDE),
//! RX2 (MOTOR), RX3 (BATTERY), RX7 (ASSISTANCE) — all four observed on the
//! bike. RX4..RX6/RX8 are logged raw until their traffic is characterised.
//! Layouts are little-endian, taken from the Sitael Deserialize() methods.
class Sigma {
    public function initialize() {
    }

    //! SIGMA_LIVE_RIDE_INFORMATION (10 bytes, RX1, observed): [0:2] Speed u16
    //! ×0.1 km/h, [2:6] Distance u32 m, [6:8] TreadlePower u16 W,
    //! [8] TreadleTorque u8 Nm, [9] Cadence u8 rpm. The distance and torque
    //! fields are decoded nowhere in the app (no reader since the strip) :
    //! they are not injected into the model. See docs/PROTOCOL.md §S.2.
    public function parseRide(d as ByteArray, model as EbikeData) as Void {
        if (d.size() < 10) {
            return;
        }
        model.speedKmh = _u16(d, 0) / 10.0;
        model.setPower(_u16(d, 6));
        model.cadenceRpm = d[9];
    }

    //! SIGMA_LIVE_MOTOR_INFORMATION (10 bytes, RX2, observed): [0:2]
    //! MotorPower u16 W, [2:4] MotorTorque u16 Nm, [4:6] MotorCurrent u16,
    //! [6:8] MotorVoltage u16, [8] MotorTemperature u8, [9] MotorAssistance u8 %.
    //! MotorPower and MotorAssistance are injected into the model
    //! (motorPowerW, assistPercent — the LEV page 3 % Assist); the rest is
    //! visible in the raw RX2 hex log. On the bike seen so far Current/Voltage
    //! read 0xFFFF (not available) and [9] is a 0..76 % (NOT the RX7 mode).
    public function parseMotor(d as ByteArray, model as EbikeData) as Void {
        if (d.size() < 10) {
            return;
        }
        model.motorPowerW = _u16(d, 0);
        model.assistPercent = d[9];
    }

    //! SIGMA_BIKE_ASSISTANCE (2 bytes, RX7, observed): [0] AssistMode u8,
    //! [1] StartUpAssistance byte. AssistMode is the active assist mode
    //! (0 = off, seen 1..3), injected into the model and shown as the
    //! Assistance metric / FIT field.
    public function parseAssist(d as ByteArray, model as EbikeData) as Void {
        if (d.size() < 2) {
            return;
        }
        model.assistMode = d[0];
    }

    //! SIGMA_LIVE_BATTERY_INFORMATION (12 bytes, RX3, observed): [0] SOC %,
    //! [1:3] BatteryCurrent i16, [3:5] BatteryVoltage u16, [5] Temperature °C,
    //! [6:8] EstimatedRange u16, [8] LogicBatteryLevel, [9]
    //! BatteryDisplayFlashing, [10:12] BatteryCapacity u16. SOC and range are
    //! validated on the bike; current / voltage / temperature / capacity
    //! scales are NOT (see docs/PROTOCOL.md §S.3 — temp seen as 0x80=128), so
    //! none of them is injected into the model.
    public function parseBattery(d as ByteArray, model as EbikeData) as Void {
        if (d.size() < 12) {
            return;
        }
        model.batterySoc = d[0];
        model.rangeKm = _u16(d, 6);
    }

    private function _u16(d as ByteArray, i as Number) as Number {
        return (d[i + 1] << 8) | d[i];
    }
}

(:test)
function parseMotorInjectsAssistancePercentTest(logger as Test.Logger) as Boolean {
    // RX2 [9] est le % d'assistance LEV page 3 : sans injection, assistPercent
    // restait null sur vélo réel et la page partait à 0 (docs/ANT-PROFILES.md §6.1).
    var d = new ByteArray();
    d.addAll([100, 0, 0, 0, 0, 0, 0, 0, 0, 42]); // [0:2] 100 W, [9] 42 %
    var model = new EbikeData();
    new Sigma().parseMotor(d, model);
    Test.assertEqualMessage(100, model.motorPowerW, "RX2 [0:2] motor power still injected");
    Test.assertEqualMessage(42, model.assistPercent, "RX2 [9] assistance percent injected");
    // Trame courte : rien n'est posé, la garde taille protège le modèle.
    var short = new ByteArray();
    short.addAll([100, 0, 0, 0, 0, 0, 0, 0, 0]);
    var untouched = new EbikeData();
    new Sigma().parseMotor(short, untouched);
    Test.assertEqualMessage(true, untouched.assistPercent == null, "short frame leaves assistPercent untouched");
    return true;
}
