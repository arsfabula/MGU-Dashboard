//! AntBridge sans pont : assurance pour les produits dont la limite mémoire
//! du type « datafield » est 32 768 o.  À l'audit du 2026-12-28, aucun produit
//! du manifeste n'est assez grand pour exclure le bloc ANT+ : monkey.jungle ne
//! porte que `base.excludeAnnotations = noantx`, sans exclusion `:antx` par
//! produit.  La variante reste compilée et testée par
//! tools/ant-variant-compile-check.py (manifest/jungle jetables remettant
//! enduro et fr55 à 32 768 o), sinon ce serait du code mort non vérifié.
//! Le bloc ANT+ — pont, canaux, pages, journal — est exclu de la compilation
//! par l'annotation `(:antx)` ; cette classe porte le même nom et exactement
//! la surface que les appelants utilisent (EbikeField, BleManager), donc rien
//! d'autre ne change de code.  isSupported() est ce qui permet de ne pas
//! proposer un réglage sans effet.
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
