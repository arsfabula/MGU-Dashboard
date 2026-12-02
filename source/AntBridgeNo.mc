//! AntBridge sans pont : la variante compilée pour les produits dont la limite
//! mémoire du type « datafield » est 32 768 o (22 produits, liste générée par
//! tools/memory-gate.py dans monkey.jungle).  Le bloc ANT+ — pont, canaux,
//! pages, journal — est exclu de la compilation par l'annotation `(:antx)` ;
//! cette classe porte le même nom et exactement la surface que les appelants
//! utilisent (EbikeField, BleManager), donc rien d'autre ne change de code.
//! isSupported() est ce qui permet de ne pas proposer un réglage sans effet.
import Toybox.Lang;

(:noantx) class AntBridge {
    public function initialize(model as EbikeData) {
    }

    public function start() as Void {
    }

    public function onBleFrame() as Void {
    }

    public function onIdleBeat(now as Number) as Void {
    }

    public function stop() as Void {
    }

    public static function isSupported() as Boolean {
        return false;
    }
}
