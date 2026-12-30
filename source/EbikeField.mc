import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Test;
import Toybox.WatchUi;

class EbikeDataField extends WatchUi.DataField {
    private var _model as EbikeData;
    private var _ble as BleManager?;
    private var _demo as DemoManager?;
    private var _fit as EbikeFitContributor?;
    private var _bridge as AntBridge?;
    //! Indicateur de dessin : vrai quand le modèle n'a rien reçu depuis
    //! $.STALE_MS. Posé une fois par onUpdate, lu par _fmt0 (une seule
    //! application du seuil, pas une par cellule).
    private var _drawStale as Boolean = false;

    public function initialize(model as EbikeData, ble as BleManager?, demo as DemoManager?, bridge as AntBridge?) {
        DataField.initialize();
        //! Marque de construction du banc (§17 : un build ne doit jamais être
        //! cité sans une marque que lui seul imprime) et diagnostic direct :
        //! H2 a montré que la config résolue sur l'appareil peut différer du
        //! build (le magasin de propriétés garde la valeur matérialisée au
        //! premier install). Cette ligne est le témoin du contraire.  `s4` = le
        //! build de publication : le pont ANT+ repart DÉSACTIVÉ par défaut
        //! (demande partenaire du 2/12 ; l'ON forcé était le contournement D5
        //! pour les tests Edge de novembre) — le défaut est dans le binaire,
        //! la sortie de validation doit être attribuable à CE binaire-là.
        //! Attention propriété (H2) : une installation existante garde sa
        //! valeur matérialisée ; le défaut neuf ne vaut que pour une
        //! installation fraîche.  Le champ `bridge=` n'est imprimé que là où le
        //! pont existe : sur les produits sans pont le réglage ne veut rien dire
        //! et la ligne ne doit pas le faire croire.
        var marker = "APP s4 demo=" + EbikeConfig.isDemo();
        if (AntBridge.isSupported()) {
            marker += " bridge=" + EbikeConfig.isBridgeEnabled();
        }
        System.println(marker);
        _model = model;
        _ble = ble;
        _demo = demo;
        _bridge = bridge;
        var fit = new EbikeFitContributor(self);
        _fit = fit;
        //! Wire the FIT contributor into the BLE manager so decoded frames are
        //! recorded even when this field page isn't displayed (onUpdate only
        //! runs while visible, but the BLE callbacks keep firing).
        if (ble != null) {
            ble.setFitContributor(fit);
        }
    }

    //! Best available rider FTP in watts for the gauge scale: the explicit
    //! on-device setting if set (> 0), otherwise the "auto" resolution shared
    //! with the settings menu (profile FTP, else 200 W). The setting is
    //! re-read every draw (it changes only through the settings menu, but the
    //! field may stay alive across pages).
    private function _resolveFtp() as Number {
        var override = EbikeConfig.ftpOverride();
        if (override > 0) {
            return override;
        }
        return EbikeConfig.autoFtp();
    }

    //! Make sure the correct data source (demo vs BLE) matches the current
    //! settings, switching if the user changed the mode while this field
    //! instance was kept alive. Returns the current demo mode.
    public function onTimerStart() as Void {
        var fit = _fit;
        if (fit != null) {
            fit.onTimerStart();
        }
    }

    public function onTimerResume() as Void {
        var fit = _fit;
        if (fit != null) {
            fit.onTimerResume();
        }
    }

    public function onTimerPause() as Void {
        var fit = _fit;
        if (fit != null) {
            fit.onTimerPause();
        }
    }

    public function onTimerStop() as Void {
        var fit = _fit;
        if (fit != null) {
            fit.onTimerStop();
        }
    }

    public function onTimerLap() as Void {
        var fit = _fit;
        if (fit != null) {
            fit.onTimerLap();
        }
    }

    public function onTimerReset() as Void {
        var fit = _fit;
        if (fit != null) {
            fit.onTimerReset();
        }
    }

    //! Make sure the correct data source (demo vs BLE) matches the current
    //! settings, switching if the user changed the mode while this field
    //! instance was kept alive. Returns the current demo mode.
    //!
    //! The BLE manager is NOT created here, it is only borrowed from
    //! BleManager.getShared(): this runs once per second from the draw path,
    //! and building a manager there re-registered the GATT profiles. The
    //! uncaught registerProfile() in its constructor is what killed this field
    //! on an Edge 1030 — see docs/HANDOFF-NOUVELLE-SESSION.md.
    private function _ensureMode() as Boolean {
        var demoMode = EbikeConfig.isDemo();
        var ble = _ble;
        if (demoMode) {
            if (_demo == null) {
                _demo = new DemoManager(_model);
            }
            if (ble != null && ble.isActive()) {
                ble.stop();
            }
            //! Le pont survit au démo depuis la campagne ant-reception : le
            //! banc H (docs/HANDOFF-ANT-BRIDGE.md §19) a besoin d'un émetteur
            //! unique à l'antenne, et le démo est ce qui reste quand le vélo
            //! est hors tension. La fraîcheur suit : DemoManager pose
            //! connected et lastUpdate à chaque tick, donc AntBridge.isFresh
            //! est vrai sans entorse. Le réglage « pont » reste maître.
            var dbridge = _bridge;
            if (dbridge == null && AntBridge.isSupported() && EbikeConfig.isBridgeEnabled()) {
                var mb = new AntBridge(_model);
                _bridge = mb;
                if (ble != null) {
                    ble.setBridge(mb);
                }
                mb.start();
            }
        } else {
            _demo = null;
            if (ble == null) {
                ble = BleManager.getShared(_model);
                _ble = ble;
            }
            if (ble != null && !ble.isActive()) {
                ble.startScan();
            }
            //! Sortie de démo à chaud : le pont doit repartir avec l'écran,
            //! sinon l'ANT+ reste silencieux toute la sortie (la signature
            //! « capteurs introuvables »). stop() est idempotent, et
            //! startBridge n'est pas atteignable ici : le champ est
            //! proprietaire de son pont quand l'app ne lui en a pas donné un.
            if (_bridge == null && ble != null && AntBridge.isSupported() && EbikeConfig.isBridgeEnabled()) {
                var mb = new AntBridge(_model);
                _bridge = mb;
                ble.setBridge(mb);
                mb.start();
            }
        }
        return demoMode;
    }

    public function onUpdate(dc as Dc) as Void {
        var demoMode = _ensureMode();
        var demo = _demo;
        var ble = _ble;
        if (demo != null) {
            demo.onTick();
        }

        //! Seconde source du pompage ANT+ (mesure sortie n° 2 : le FD6D se
        //! tait à l'arrêt).  La garde PUMP_MIN_MS est dans le pont : cet
        //! appel ne double jamais le débit quand le BLE coule.
        var bridge = _bridge;
        if (bridge != null) {
            bridge.onIdleBeat(System.getTimer());
        }

        var fit = _fit;
        if (fit != null) {
            fit.update(_model);
        }

        var bg = getBackgroundColor();
        var fg = Graphics.COLOR_WHITE;
        if (bg == Graphics.COLOR_WHITE) {
            fg = Graphics.COLOR_BLACK;
        }
        dc.setColor(fg, bg);
        dc.clear();
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);

        var safe = _computeSafeRect(dc);
        var x = safe[:x] as Number;
        var y = safe[:y] as Number;
        var w = safe[:w] as Number;
        var h = safe[:h] as Number;

        var model = _model;
        if (!demoMode && ble == null) {
            //! The GATT profiles could not be registered and every retry is
            //! spent (see BleManager.getShared). Say so instead of claiming
            //! the app is still scanning.
            dc.drawText(x + w / 2, y + h / 2, _stateFont(h), WatchUi.loadResource(Rez.Strings.BleError), Graphics.TEXT_JUSTIFY_CENTER);
            return;
        }
        if (!demoMode && !model.connected) {
            _drawLooking(dc, safe, WatchUi.loadResource(Rez.Strings.Scanning) as String);
            return;
        }
        if (!demoMode && model.batterySoc == null && model.ageMs(System.getTimer()) > $.STALE_MS) {
            _drawLooking(dc, safe, WatchUi.loadResource(Rez.Strings.Waiting) as String);
            return;
        }

        // Layout first, then four sequential draws: the layout frame
        // returns before any draw enters, keeping the VM stack shallow.
        var L = _layoutMetrics(dc, model, safe);
        _drawPowerGauge(dc, L[:power] as Number?, safe, L[:y] as Number, L[:gaugeH] as Number, L[:ftp] as Number, fg, L[:drawLabels] as Boolean, L[:gfit] as Dictionary);
        _drawValueRow(dc, L[:row2] as Array<Dictionary>, L[:x] as Number, L[:yRow2] as Number, L[:w] as Number, L[:row2H] as Number, L[:drawLabels] as Boolean);
        _drawValueRow(dc, L[:row3] as Array<Dictionary>, L[:x] as Number, L[:yRow3] as Number, L[:w] as Number, L[:row3H] as Number, L[:drawLabels] as Boolean);
        _drawTitle(dc, model, safe, L[:x] as Number, L[:w] as Number, L[:yTitle] as Number, L[:titleH] as Number);
    }

    //! Ecran de recherche/attente : le logo MGU Dashboard, et la barre orange
    //! qui souligne « MGU » balaie de droite a gauche et retour tant que le
    //! velo ne parle pas.  La barre n'est pas dans le bitmap (resource
    //! dithering="none", 3 encres) : elle est redessinee ici pour bouger.
    //! Geometre relevee sur l'original 720x720 : le sprite est cadre sur
    //! x[32,692] y[58,606] (660x548), la barre occupe x[35,219] juste sous le
    //! mot.  Ecrans trop petits pour le sprite : texte seul, comme avant.
    private function _drawLooking(dc as Dc, safe as Dictionary, label as String) as Void {
        var x = safe[:x] as Number;
        var y = safe[:y] as Number;
        var w = safe[:w] as Number;
        var h = safe[:h] as Number;
        var logo = WatchUi.loadResource(Rez.Drawables.Logo) as WatchUi.BitmapResource;
        // Dimensions figees a la conversion du sprite (resources/mgu_logo.png,
        // 120x100) : le bitmap n'est pas reedimensionne au dessin.
        var lw = 120;
        var lh = 100;
        var font = _stateFont(h);
        var textH = Graphics.getFontHeight(font) + 12;
        if (w < lw + 8 || h < lh + textH) {
            dc.drawText(x + w / 2, y + h / 2, font, label, Graphics.TEXT_JUSTIFY_CENTER);
            return;
        }
        var lx = x + (w - lw) / 2;
        var ly = y + (h - lh - 12) / 2;
        dc.drawBitmap(lx, ly, logo);
        // La barre : piste sombre pleine, segment orange d'un tiers de sa
        // largeur, parti a droite, allant a gauche puis revenant (3 s).
        // Remplissage = la couleur de fond du contexte : on la pose, on la
        // retire (le reste du dessin est en TRANSPARENT).
        var bx = lx + (lw * 3) / 660;
        var bw = (lw * 184) / 660;
        var by = ly + lh + 2;
        var bh = 3;
        var fg = getBackgroundColor() == Graphics.COLOR_WHITE ? Graphics.COLOR_BLACK : Graphics.COLOR_WHITE;
        dc.setColor(fg, Graphics.COLOR_DK_GRAY);
        dc.fillRectangle(bx, by, bw, bh);
        var seg = bw / 3;
        var half = 1500;
        var t = System.getTimer() % (2 * half);
        var f = t < half ? (half - t) / half : (t - half) / half;
        dc.setColor(fg, Graphics.COLOR_ORANGE);
        dc.fillRectangle(bx + f * (bw - seg), by, seg, bh);
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + w / 2, by + bh + 4, font, label, Graphics.TEXT_JUSTIFY_CENTER);
        // Le balayage doit vivre meme quand aucun capteur ne demande de
        // redessin : c'est le seul etat ou le champ s'anime lui-meme.
        WatchUi.requestUpdate();
    }

    //! Inset each edge that is cut by the (non-rectangular) screen shape so
    //! that content stays inside the visible area. On rectangular screens no
    //! edge is obscured, so the whole field remains usable.
    private function _computeSafeRect(dc as Dc) as Dictionary {
        var flags = getObscurityFlags();
        var w = dc.getWidth();
        var h = dc.getHeight();
        var top = 0;
        var bottom = 0;
        var left = 0;
        var right = 0;
        if ((flags & OBSCURE_TOP) != 0) {
            top = _obscureInsetTop(w);
        }
        if ((flags & OBSCURE_BOTTOM) != 0) {
            bottom = _obscureInsetTop(w);
        }
        if ((flags & OBSCURE_LEFT) != 0) {
            left = _obscureInsetSide(w);
        }
        if ((flags & OBSCURE_RIGHT) != 0) {
            right = _obscureInsetSide(w);
        }
        return {
            :x => left,
            :y => top,
            :w => w - left - right,
            :h => h - top - bottom,
            :flags => flags,
            :top => top,
            :bottom => bottom,
            :left => left,
            :right => right
        };
    }

    //! Top/bottom edges are cut deep on a round screen (the band narrows at the
    //! poles), so they get a larger inset than the left/right edges which are
    //! only shallowly cut near the horizontal center.
    private function _obscureInsetTop(w as Number) as Number {
        var v = w / 10;
        if (v < 8) {
            v = 8;
        }
        return v;
    }

    private function _obscureInsetSide(w as Number) as Number {
        var v = w / 20;
        if (v < 8) {
            v = 8;
        }
        return v;
    }

    //! Pure layout decision for the power gauge, relative to the safe rect:
    //! no Dc, no font metrics beyond the XTINY height passed in.  Tiers are
    //! legibility units (multiples of FONT_XTINY), not fixed pixels, so a
    //! minuscule watch field gets the small-field regime instead of a
    //! 200 px gauge starved of rows.  `flat` is ry/rx: < 1 flattens a wide,
    //! short field; tall fields keep a circle (cap depth scales with rx).
    public static function gaugePlan(w as Number, h as Number, hXtiny as Number) as Dictionary {
        var minDim = w < h ? w : h;
        var maxDim = w < h ? h : w;
        if (minDim < 1) {
            minDim = 1;
        }
        var pen = minDim / 32;
        if (pen < 6) {
            pen = 6;
        }
        if (pen > 21) {
            pen = 21;
        }
        var tier = 0;
        if (hXtiny > 0) {
            if (minDim >= hXtiny * 9) {
                tier = 2;
            } else if (minDim >= hXtiny * 5) {
                tier = 1;
            }
        }
        var share = 0.28;
        if (tier == 1) {
            share = 0.35;
        } else if (tier == 2) {
            share = 0.42;
        }
        var flat = 1.0;
        if (w > h) {
            flat = minDim.toFloat() / maxDim.toFloat();
            if (flat < 0.45) {
                flat = 0.45;
            }
            if (flat > 1.0) {
                flat = 1.0;
            }
        }
        var theta = 60.0;
        if (h > w) {
            var rxEst = w / 2 - pen / 2;
            if (rxEst > 0) {
                var cosNeed = 1.0 - (0.35 * h) / rxEst.toFloat();
                if (cosNeed > 0.5 && cosNeed < 1.0) {
                    theta = Math.acos(cosNeed) * 180.0 / Math.PI;
                    if (theta < 48.0) {
                        theta = 48.0;
                    }
                    if (theta > 60.0) {
                        theta = 60.0;
                    }
                }
            }
        }
        return {:tier => tier, :pen => pen, :theta => theta, :flat => flat, :gaugeShare => share};
    }

    //! Title band is only drawn when the field is big enough to spare the space.
    private function _titleHeight(w as Number, h as Number) as Number {
        if (w < 120 || h < 70) {
            return 0;
        }
        return Graphics.getFontHeight(Graphics.FONT_XTINY) + 2;
    }

    //! Shorten a (BLE device) name so it fits in maxW pixels at FONT_XTINY.
    private function _fitTitle(dc as Dc, name as String, maxW as Number) as String {
        var font = Graphics.FONT_XTINY;
        if (dc.getTextWidthInPixels(name, font) <= maxW) {
            return name;
        }
        var dots = "...";
        for (var i = name.length() - 1; i > 0; i--) {
            var cand = name.substring(0, i) + dots;
            if (dc.getTextWidthInPixels(cand, font) <= maxW) {
                return cand;
            }
        }
        return name.substring(0, 1) + dots;
    }

    private function _stateFont(h as Number) as FontType {
        if (h >= 100) {
            return Graphics.FONT_MEDIUM;
        }
        if (h >= 60) {
            return Graphics.FONT_SMALL;
        }
        return Graphics.FONT_XTINY;
    }

    //! Layout only, no drawing: returns everything the four sequential
    //! draws need.  Drawing used to happen inside this frame, so the
    //! call chain onUpdate -> _drawMetrics -> _drawPowerGauge ->
    //! _gaugeHalfW exceeded the VM stack and crashed at entry of the
    //! innermost frame.  This frame now returns before any draw enters.
    private function _layoutMetrics(dc as Dc, model as EbikeData, safe as Dictionary) as Dictionary {
        var x = safe[:x] as Number;
        var y = safe[:y] as Number;
        var w = safe[:w] as Number;
        var h = safe[:h] as Number;
        var showLabels = EbikeConfig.showLabels();
        var ftp = _resolveFtp();

        //! Un seul jugement de fraîcheur par dessin : l'indicateur est posé
        //! ici, _fmt0 l'applique à chaque nombre.  Mesure sortie n° 2 : une
        //! valeur que plus personne ne rafraîchit n'est pas une valeur -
        //! l'écran doit le dire, et l'air ANT+ dit exactement la même chose
        //! (marqueurs invalides). Le FIT enregistre le modèle, lui, inchangé.
        _drawStale = model.ageMs(System.getTimer()) >= $.STALE_MS;
        var row2 = _collectRow2(model);
        var row3 = _collectRow3(model);

        // Priority allocation, digits first: the gauge claims its share of
        // the safe rect (and at least the power-number floor), then the
        // rows share what is left.  Sacrifice order when the budget is
        // exceeded: title, labels, row 3, gauge font (inside _fitValueFont),
        // row 2.  The arc itself is never dropped: its pen has a 6 px floor
        // in gaugePlan, and the gauge band keeps at least an XTINY value.
        var hXtiny = Graphics.getFontHeight(Graphics.FONT_XTINY);
        var plan = EbikeDataField.gaugePlan(w, h, hXtiny);
        var drawLabels = showLabels;
        var floorFont = (plan[:tier] as Number) == 0 ? Graphics.FONT_LARGE : Graphics.FONT_NUMBER_MEDIUM;
        var floorH = Graphics.getFontHeight(floorFont) + (drawLabels ? hXtiny + 2 : 0) + 6;
        var titleH = _titleHeight(w, h);
        var gaugeH = (h * (plan[:gaugeShare] as Float)).toNumber();
        if (gaugeH < floorH) {
            gaugeH = floorH;
        }
        var row2Min = row2.size() > 0 ? hXtiny + 8 : 0;
        var maxGauge = h - titleH - row2Min;
        if (gaugeH > maxGauge) {
            gaugeH = maxGauge;
        }
        if (gaugeH < hXtiny + 6) {
            titleH = 0;
            gaugeH = h - row2Min;
            if (gaugeH < hXtiny + 6) {
                gaugeH = hXtiny + 6;
                if (gaugeH > h) {
                    gaugeH = h;
                }
            }
        }
        var avail = h - titleH - gaugeH;
        if (avail < 0) {
            gaugeH = h - titleH;
            avail = 0;
        }

        var row2H = 0;
        var row3H = 0;
        if (avail > 0 && (row2.size() > 0 || row3.size() > 0)) {
            row2H = _rowBandH(dc, row2, w, drawLabels, avail);
            row3H = _rowBandH(dc, row3, w, drawLabels, avail);
            if (row2H + row3H > avail && drawLabels) {
                drawLabels = false;
                row2H = _rowBandH(dc, row2, w, drawLabels, avail);
                row3H = _rowBandH(dc, row3, w, drawLabels, avail);
            }
            if (row2H + row3H > avail) {
                row2H = _rowBandH(dc, row2, w, drawLabels, avail);
                row3H = 0;
            }
        }

        var yRow2 = y + gaugeH;
        var yRow3 = yRow2 + row2H;
        var yTitle = yRow3 + row3H;

        var power = _drawStale ? null : model.powerW3s;

        // The gauge lives inside the safe rect, from its top to row 2.
        // NB: the value fit is computed here, not inside the gauge: invoking a
        // class method from that drawing frame crashes the simulator VM, so
        // the plan rides along in `fit`.
        var gfit = _fitValueFont(dc, _fmt0(power), WatchUi.loadResource(Rez.Strings.W) + " 3s", w, gaugeH, drawLabels);
        gfit[:value] = _fmt0(power);
        gfit[:plan] = plan;
        return {:x => x, :y => y, :w => w, :h => h, :ftp => ftp, :row2 => row2, :row3 => row3,
                :row2H => row2H, :row3H => row3H, :yRow2 => yRow2, :yRow3 => yRow3,
                :titleH => titleH, :yTitle => yTitle, :power => power, :drawLabels => drawLabels,
                :gaugeH => gaugeH, :gfit => gfit};
    }

    //! Title strip, drawn last (after the layout frame has returned).
    private function _drawTitle(dc as Dc, model as EbikeData, safe as Dictionary, x as Number, w as Number, yTitle as Number, titleH as Number) as Void {
        if (titleH <= 0) {
            return;
        }
        // The title is a narrow, centered strip, so it can sit lower than
        // the rows: push it down into the round bottom arc (the wide rows
        // must stay in the safe rect because they would clip there).
        var fh = dc.getHeight();
        var titleY = yTitle;
        var lowY = fh - titleH - 2;
        if (lowY > titleY) {
            titleY = lowY;
        }
        // Width available at that height is the circle's chord, so a long
        // bike name truncates instead of running off the glass.
        var titleMaxW = w - 4;
        if ((safe[:flags] as Number) != 0) {
            var sr = (dc.getWidth() < fh ? dc.getWidth() : fh) / 2;
            var dy = (titleY + titleH / 2) - fh / 2;
            if (sr * sr > dy * dy) {
                var half = Math.sqrt((sr * sr - dy * dy).toFloat()).toNumber();
                if (half * 2 - 8 < titleMaxW) {
                    titleMaxW = half * 2 - 8;
                }
            }
        }

        var title = WatchUi.loadResource(Rez.Strings.Title);
        if (EbikeConfig.isDemo()) {
            title = WatchUi.loadResource(Rez.Strings.TitleDemo);
        } else {
            var bikeName = model.bikeName;
            if (bikeName != null && bikeName.length() > 0) {
                title = _fitTitle(dc, bikeName, titleMaxW);
            }
        }
        dc.drawText(x + w / 2, titleY + 1, Graphics.FONT_XTINY, title, Graphics.TEXT_JUSTIFY_CENTER);
    }


    //! Fixed companion band under the gauge: motor power / cadence / assist.
    //! Les valeurs passent par _fmt0, qui applique l'indicateur de fraîcheur
    //! posé par _drawMetrics : périmée = « -- », pas la dernière valeur
    //! répétée indéfiniment.
    private function _collectRow2(model as EbikeData) as Array<Dictionary> {
        var cells = new [0];
        if (EbikeConfig.isMetricEnabled($.CFG_KEY_METRIC_MOTOR_POWER)) {
            cells.add({:label => WatchUi.loadResource(Rez.Strings.Motor), :value => _fmt0(model.motorPowerW), :unit => WatchUi.loadResource(Rez.Strings.W)});
        }
        if (EbikeConfig.isMetricEnabled($.CFG_KEY_METRIC_CADENCE)) {
            cells.add({:label => WatchUi.loadResource(Rez.Strings.Cadence), :value => _fmt0(model.cadenceRpm), :unit => "rpm"});
        }
        if (EbikeConfig.isMetricEnabled($.CFG_KEY_METRIC_ASSIST)) {
            cells.add({:label => WatchUi.loadResource(Rez.Strings.Assist), :value => _fmt0(model.assistMode), :unit => ""});
        }
        return cells;
    }

    //! Fixed bottom band: battery / range.
    private function _collectRow3(model as EbikeData) as Array<Dictionary> {
        var cells = new [0];
        if (EbikeConfig.isMetricEnabled($.CFG_KEY_METRIC_BATTERY)) {
            cells.add({:label => WatchUi.loadResource(Rez.Strings.Battery), :value => _fmt0(model.batterySoc), :unit => "%"});
        }
        if (EbikeConfig.isMetricEnabled($.CFG_KEY_METRIC_RANGE)) {
            cells.add({:label => WatchUi.loadResource(Rez.Strings.Range), :value => _fmt0(model.rangeKm), :unit => "km"});
        }
        return cells;
    }

    //! Height one companion row needs, driven by the largest fitted value font
    //! across its cells at their final cell width. `budget` is the height the
    //! row may claim: the fit is capped by it, and the returned band never
    //! exceeds it, so what the layout reserves and what the draw re-fits can
    //! never disagree. The fit chosen here is STORED in the cell (:fit) and
    //! reused by _drawCell: the fit stored at `budget` is still the tallest
    //! font that fits the band — the band is capped by the budget and bounded
    //! by maxH+labelH+8, so no taller font re-passes at draw time — and the
    //! VM stack is shallow: one text-measurement ladder per cell per draw,
    //! not two.
    private function _rowBandH(dc as Dc, cells as Array<Dictionary>, w as Number, showLabels as Boolean, budget as Number) as Number {
        var n = cells.size();
        if (n == 0 || budget <= 0) {
            return 0;
        }
        var cellW = w / n;
        var maxH = 0;
        var unitBelowH = 0;
        for (var i = 0; i < n; i++) {
            var c = cells[i] as Dictionary;
            var fit = _fitValueFont(dc, c[:value] as String, c[:unit] as String, cellW, budget, showLabels);
            c[:fit] = fit;
            var fh = Graphics.getFontHeight(fit[:valueFont] as FontType);
            if (fh > maxH) {
                maxH = fh;
            }
            if (fit[:showUnitBelow] as Boolean) {
                unitBelowH = Graphics.getFontHeight(Graphics.FONT_XTINY) + 1;
            }
        }
        var labelH = showLabels ? Graphics.getFontHeight(Graphics.FONT_XTINY) + 2 : 0;
        // +8, not +2: _drawCell re-fits with availH = h - 6, so the band must
        // carry maxH + labelH + 6 or the tallest fitted font is rejected at
        // draw time and every companion cell drops one size.  A unit that
        // moved under its value needs its own line too.
        var band = maxH + labelH + unitBelowH + 8;
        if (band > budget) {
            band = budget;
        }
        return band;
    }

    //! Draws a companion row as n equal cells centered in [x, x+w].
    //! Each cell carries the font fit computed by _rowBandH (:fit) — the draw
    //! re-measures nothing except in the label-does-not-fit fallback. The cell
    //! travels as its Dictionary (label/value/unit/fit): the VM stack is
    //! shallow and the compiler caps method arity, so fewer parameters is the
    //! shape this frame must keep.
    private function _drawValueRow(dc as Dc, cells as Array<Dictionary>, x as Number, y as Number, w as Number, h as Number, showLabels as Boolean) as Void {
        var n = cells.size();
        if (n == 0 || h <= 0) {
            return;
        }
        var cellW = w / n;
        for (var i = 0; i < n; i++) {
            _drawCell(dc, x + i * cellW, y, cellW, h, cells[i] as Dictionary, showLabels);
        }
    }

    //! Power gauge: an elliptical cap arc inside the safe rect, flattened
    //! (ry < rx) on wide, short fields.  The cap spans 10h..14h (theta from
    //! gaugePlan): f = 0 (0 W) at a1 = 150 deg on the LEFT, f = 1 (2*FTP) at
    //! a0 = 30 deg on the RIGHT, FTP at the zenith (SDK convention: 0 deg =
    //! east, 90 = top).  Seven EQUAL segments (each 2/7 FTP) read grey, light
    //! blue, light green, yellow (FTP centered), orange, red, purple; the
    //! needle is a short stub just inside the arc; the value (3 s average of
    //! the rider power, plus an optional label and a small "3s" after the W)
    //! stays inside the cap, clearing the needle's sweep.
    //! NB: this frame must stay LEAN: the VM stack is shallow, and the
    //! monolithic version overflowed at entry (device crash, demo build).
    //! Geometry is computed here once, packed in `g`, and the three sub-draws
    //! are separate frames.  NO user class method may be invoked from any of
    //! them: the formatted value, the font fit and the gaugePlan are all
    //! handed in through `fit`.
    private function _drawPowerGauge(dc as Dc, power as Number?, safe as Dictionary, gaugeY as Number, gaugeH as Number, ftp as Number, fg as ColorType, showLabels as Boolean, fit as Dictionary) as Void {
        var vf = fit[:valueFont] as FontType;
        var vh = Graphics.getFontHeight(vf);
        var labelH = showLabels ? Graphics.getFontHeight(Graphics.FONT_XTINY) + 2 : 0;
        var plan = fit[:plan] as Dictionary;
        var bw = plan[:pen] as Number;
        var theta = plan[:theta] as Float;
        var flat = plan[:flat] as Float;
        var safeW = safe[:w] as Number;
        var cx = ((safe[:x] as Number) + safeW / 2).toNumber();
        var rx = (safeW / 2 - bw / 2).toNumber();
        if (rx < 15) {
            rx = 15;
        }
        var ry = (rx * flat).toNumber();
        var maxRy = gaugeH - bw / 2;
        if (maxRy < 12) {
            maxRy = 12;
        }
        if (ry > maxRy) {
            ry = maxRy;
        }
        if (ry < 12) {
            ry = 12;
        }
        var cy = gaugeY + ry + bw / 2;

        // Shrink theta only if the cap's depth would leave no room for the
        // value block inside the gauge band.
        var maxDepth = gaugeH - vh - labelH - 2;
        if (maxDepth < 0) {
            maxDepth = 0;
        }
        if (ry > 0) {
            var maxCos = 1.0 - maxDepth.toFloat() / ry.toFloat();
            if (maxCos > -1.0 && maxCos < 1.0) {
                var thetaLim = Math.acos(maxCos) * 180.0 / Math.PI;
                if (theta > thetaLim) {
                    theta = thetaLim;
                }
            }
        }
        if (theta > 64.0) {
            theta = 64.0;
        }
        if (theta < 40.0) {
            theta = 40.0;
        }

        var g = {:cx => cx, :cy => cy, :rx => rx, :ry => ry, :bw => bw, :theta => theta, :a1 => 90.0 + theta, :tRad => theta * Math.PI / 180.0};
        _drawGaugeArc(dc, g);
        if (power != null) {
            _drawGaugeNeedle(dc, g, power, ftp, fg);
        }
        dc.setPenWidth(1);
        // Sequential, never nested: each frame returns before the next
        // is entered, so their locals never share the VM stack.
        var halfW = _gaugeHalfW(dc, fit);
        var valueTopY = _gaugeTopY(g, fit, gaugeY, gaugeH, showLabels, halfW);
        _drawGaugeValueText(dc, g, fit, valueTopY, showLabels, fg);
    }

    //! The seven zone segments of the cap.  drawArc is circular only, so a
    //! flattened ellipse is sampled as 10 segments per zone.
    private function _drawGaugeArc(dc as Dc, g as Dictionary) as Void {
        var cx = g[:cx] as Number;
        var cy = g[:cy] as Number;
        var rx = g[:rx] as Number;
        var ry = g[:ry] as Number;
        var bw = g[:bw] as Number;
        var theta = g[:theta] as Float;
        var a1 = g[:a1] as Float;
        var zoneColors = [
            Graphics.COLOR_LT_GRAY,  // 0.00 .. 0.29
            Graphics.COLOR_BLUE,     // 0.29 .. 0.57
            Graphics.COLOR_GREEN,    // 0.57 .. 0.86
            Graphics.COLOR_YELLOW,   // 0.86 .. 1.14  (FTP centered)
            Graphics.COLOR_ORANGE,   // 1.14 .. 1.43
            Graphics.COLOR_RED,      // 1.43 .. 1.71
            Graphics.COLOR_PURPLE    // 1.71 .. 2.00
        ];
        var isCircle = ry == rx;
        for (var i = 0; i < zoneColors.size(); i++) {
            var fLo = i / 7.0;
            var fHi = (i + 1) / 7.0;
            dc.setColor(zoneColors[i] as ColorType, Graphics.COLOR_TRANSPARENT);
            dc.setPenWidth(bw);
            if (isCircle) {
                dc.drawArc(cx, cy, rx, Graphics.ARC_CLOCKWISE, (a1 - 2.0 * theta * fLo).toNumber(), (a1 - 2.0 * theta * fHi).toNumber());
            } else {
                var steps = 10;
                var angA = a1 - 2.0 * theta * fLo;
                var angB = a1 - 2.0 * theta * fHi;
                for (var s = 0; s < steps; s++) {
                    var a0r = (angA + (angB - angA) * s / steps) * Math.PI / 180.0;
                    var a1r = (angA + (angB - angA) * (s + 1) / steps) * Math.PI / 180.0;
                    dc.drawLine(
                        (cx + (rx * Math.cos(a0r)).toNumber()), (cy - (ry * Math.sin(a0r)).toNumber()),
                        (cx + (rx * Math.cos(a1r)).toNumber()), (cy - (ry * Math.sin(a1r)).toNumber()));
                }
            }
        }
    }

    //! Partial needle: a short stub just inside the arc, at the current
    //! power, clamped at the gauge ends (0 and 2*FTP).  `power` arrives
    //! already gated by the caller: stale means no needle, exactly like
    //! the "--" drawn in its number slot.
    private function _drawGaugeNeedle(dc as Dc, g as Dictionary, power as Number, ftp as Number, fg as ColorType) as Void {
        var cx = g[:cx] as Number;
        var cy = g[:cy] as Number;
        var rx = g[:rx] as Number;
        var ry = g[:ry] as Number;
        var bw = g[:bw] as Number;
        var theta = g[:theta] as Float;
        var a1 = g[:a1] as Float;
        var f = power.toFloat() / (2.0 * ftp);
        if (f < 0.0) {
            f = 0.0;
        }
        if (f > 1.0) {
            f = 1.0;
        }
        var alpha = (a1 - 2.0 * theta * f) * Math.PI / 180.0;
        var kIn = (rx - bw - 8).toFloat() / rx.toFloat();
        var kOut = (rx - bw / 2 - 2).toFloat() / rx.toFloat();
        if (kIn < 0.2) {
            kIn = 0.2;
        }
        if (kOut > 1.0) {
            kOut = 1.0;
        }
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(6);
        dc.drawLine(
            (cx + (rx * kIn * Math.cos(alpha)).toNumber()), (cy - (ry * kIn * Math.sin(alpha)).toNumber()),
            (cx + (rx * kOut * Math.cos(alpha)).toNumber()), (cy - (ry * kOut * Math.sin(alpha)).toNumber()));
    }

    //! Top Y of the gauge value block, inside the cap: as close to the arc
    //! as the needle's sweep allows (top corners stay inside the inner
    //! ellipse, clearance bw + 16 from the arc centre), clamped to the
    //! gauge band.  Separate frame from the text draw so neither frame
    //! carries both the geometry and the text measurements.
    //! Half-width of the gauge value block (value plus unit, or the unit
    //! line below it), in its own frame so _gaugeTopY stays lean.
    private function _gaugeHalfW(dc as Dc, fit as Dictionary) as Number {
        var value = fit[:value] as String;
        var wid = WatchUi.loadResource(Rez.Strings.W);
        var vf = fit[:valueFont] as FontType;
        var showUnit = fit[:showUnit] as Boolean;
        var showUnitBelow = fit[:showUnitBelow] as Boolean;
        var vw = dc.getTextWidthInPixels(value, vf);
        var halfW = vw / 2 + 2;
        if (showUnit) {
            var uw = dc.getTextWidthInPixels(wid, Graphics.FONT_XTINY);
            var sw = dc.getTextWidthInPixels("3s", Graphics.FONT_XTINY);
            halfW = (vw + uw + 1 + sw) / 2 + 2;
        }
        if (showUnitBelow) {
            var ubw = dc.getTextWidthInPixels(wid + " 3s", Graphics.FONT_XTINY);
            if (ubw / 2 + 2 > halfW) {
                halfW = ubw / 2 + 2;
            }
        }
        return halfW;
    }

    //! Top Y of the gauge value block, inside the cap: as close to the arc
    //! as the needle's sweep allows (top corners stay inside the inner
    //! ellipse, clearance bw + 16 from the arc centre), clamped to the
    //! gauge band.
    private function _gaugeTopY(g as Dictionary, fit as Dictionary, gaugeY as Number, gaugeH as Number, showLabels as Boolean, halfW as Number) as Number {
        var vf = fit[:valueFont] as FontType;
        var showUnitBelow = fit[:showUnitBelow] as Boolean;
        var vh = Graphics.getFontHeight(vf);
        var labelH = showLabels ? Graphics.getFontHeight(Graphics.FONT_XTINY) + 2 : 0;
        var cy = g[:cy] as Number;
        var rx = g[:rx] as Number;
        var ry = g[:ry] as Number;
        var bw = g[:bw] as Number;
        var tRad = g[:tRad] as Float;
        var topY = cy - (ry * Math.cos(tRad)).toNumber() + 1;
        var kInner = (rx - (bw + 16)).toFloat() / rx.toFloat();
        var innerRx = rx * kInner;
        if (kInner > 0.2 && halfW < innerRx) {
            var ratio = halfW.toFloat() / innerRx;
            var rise = ry * kInner * Math.sqrt(1.0 - ratio * ratio);
            if (cy - rise.toNumber() < topY) {
                topY = cy - rise.toNumber();
            }
        }
        if (topY < gaugeY + bw / 2 + 4) {
            topY = gaugeY + bw / 2 + 4;
        }
        var blockH = vh + (showUnitBelow ? Graphics.getFontHeight(Graphics.FONT_XTINY) + 1 : 0);
        if (topY + labelH + blockH > gaugeY + gaugeH) {
            topY = gaugeY + gaugeH - labelH - blockH;
            if (topY < gaugeY) {
                topY = gaugeY;
            }
        }
        return topY;
    }

    //! Text of the gauge value block (label, value, unit inline or below).
    private function _drawGaugeValueText(dc as Dc, g as Dictionary, fit as Dictionary, topY as Number, showLabels as Boolean, fg as ColorType) as Void {
        var value = fit[:value] as String;
        var wid = WatchUi.loadResource(Rez.Strings.W);
        var vf = fit[:valueFont] as FontType;
        var showUnit = fit[:showUnit] as Boolean;
        var showUnitBelow = fit[:showUnitBelow] as Boolean;
        var vh = Graphics.getFontHeight(vf);
        var labelH = showLabels ? Graphics.getFontHeight(Graphics.FONT_XTINY) + 2 : 0;
        var vw = dc.getTextWidthInPixels(value, vf);
        var cx = g[:cx] as Number;
        dc.setColor(fg, Graphics.COLOR_TRANSPARENT);
        if (showLabels) {
            dc.drawText(cx, topY, Graphics.FONT_XTINY, WatchUi.loadResource(Rez.Strings.Power), Graphics.TEXT_JUSTIFY_CENTER);
            topY += labelH;
        }
        if (showUnit) {
            var vx = cx - (vw + dc.getTextWidthInPixels(wid, Graphics.FONT_XTINY) + dc.getTextWidthInPixels("3s", Graphics.FONT_XTINY) + 2) / 2;
            var uy = topY + vh - Graphics.getFontHeight(Graphics.FONT_XTINY);
            dc.drawText(vx + vw / 2, topY, vf, value, Graphics.TEXT_JUSTIFY_CENTER);
            dc.drawText(vx + vw + 1, uy, Graphics.FONT_XTINY, wid, Graphics.TEXT_JUSTIFY_LEFT);
            dc.drawText(vx + vw + 1 + dc.getTextWidthInPixels(wid, Graphics.FONT_XTINY) + 1, uy, Graphics.FONT_XTINY, "3s", Graphics.TEXT_JUSTIFY_LEFT);
        } else {
            dc.drawText(cx, topY, vf, value, Graphics.TEXT_JUSTIFY_CENTER);
            if (showUnitBelow) {
                dc.drawText(cx, topY + vh + 1, Graphics.FONT_XTINY, wid + " 3s", Graphics.TEXT_JUSTIFY_CENTER);
            }
        }
    }

    //! Largest value font whose value+unit fit horizontally and vertically.
    //! Candidates lead with the big digit-only number fonts (FONT_NUMBER_*)
    //! so values render as large as the cell allows; FONT_XTINY is the floor.
    //! The tallest font that fits wins, so the list order does not matter.
    private function _fitValueFont(dc as Dc, value as String, unit as String, w as Number, h as Number, showLabels as Boolean) as Dictionary {
        var ladder = [Graphics.FONT_NUMBER_HOT, Graphics.FONT_NUMBER_MILD, Graphics.FONT_NUMBER_MEDIUM, Graphics.FONT_LARGE, Graphics.FONT_MEDIUM, Graphics.FONT_SMALL, Graphics.FONT_XTINY];
        var uw = dc.getTextWidthInPixels(unit, Graphics.FONT_XTINY);
        var availW = w - 6;
        var availH = h - 6;
        var labelH = showLabels ? Graphics.getFontHeight(Graphics.FONT_XTINY) + 2 : 0;
        var chosen = Graphics.FONT_XTINY;
        var bestH = 0;
        for (var i = 0; i < ladder.size(); i++) {
            var f = ladder[i];
            var fh = Graphics.getFontHeight(f);
            if (fh <= bestH || fh + labelH > availH) {
                continue;
            }
            var vw = dc.getTextWidthInPixels(value, f);
            if (vw + 1 + uw <= availW) {
                chosen = f;
                bestH = fh;
            }
        }
        var showUnit = unit.length() > 0 && dc.getTextWidthInPixels(value, chosen) + 1 + uw <= availW;
        // Units outrank labels (and the value font steps down first, via the
        // ladder above).  If the unit still does not fit inline at the floor
        // font, it goes under the value instead of disappearing.
        var showUnitBelow = false;
        if (!showUnit && unit.length() > 0 && dc.getTextWidthInPixels(value, chosen) <= availW && uw <= availW) {
            var unitH = Graphics.getFontHeight(Graphics.FONT_XTINY);
            if (Graphics.getFontHeight(chosen) + labelH + unitH + 1 <= availH) {
                showUnitBelow = true;
            }
        }
        return {:valueFont => chosen, :showUnit => showUnit, :showUnitBelow => showUnitBelow};
    }

    private function _drawCell(dc as Dc, x as Number, y as Number, w as Number, h as Number, cell as Dictionary, showLabels as Boolean) as Void {
        var withLabel = showLabels;
        var label = cell[:label] as String;
        var value = cell[:value] as String;
        var unit = cell[:unit] as String;
        // Posé par _rowBandH sur ces mêmes cellules : une ligne ne se dessine
        // jamais sans avoir passé par là (garde h <= 0 dans _drawValueRow).
        var fit = cell[:fit] as Dictionary;
        var vf = fit[:valueFont] as FontType;
        var labelH = withLabel ? Graphics.getFontHeight(Graphics.FONT_XTINY) : 0;
        if (withLabel && Graphics.getFontHeight(vf) + labelH + 2 > h - 6) {
            withLabel = false;
            fit = _fitValueFont(dc, value, unit, w, h, false);
            vf = fit[:valueFont] as FontType;
            labelH = 0;
        }
        var showUnit = fit[:showUnit] as Boolean;
        var unitBelow = fit[:showUnitBelow] as Boolean;
        var unitH = Graphics.getFontHeight(Graphics.FONT_XTINY);
        if (unitBelow && Graphics.getFontHeight(vf) + labelH + unitH + 1 > h - 6) {
            unitBelow = false;
        }

        // NB: kept deliberately lean - this frame sits under onUpdate +
        // _drawMetrics + _drawValueRow, and the VM stack is shallow.
        var gap = withLabel ? 2 : 0;
        var top = y + (h - Graphics.getFontHeight(vf) - labelH - gap - (unitBelow ? unitH + 1 : 0)) / 2;
        var valueY = top + labelH + gap;
        var cx = x + w / 2;
        var vw = dc.getTextWidthInPixels(value, vf);

        if (showUnit) {
            var vx = cx - (vw + 1 + dc.getTextWidthInPixels(unit, Graphics.FONT_XTINY)) / 2;
            dc.drawText(vx + vw / 2, valueY, vf, value, Graphics.TEXT_JUSTIFY_CENTER);
            dc.drawText(vx + vw + 1, valueY + Graphics.getFontHeight(vf) - unitH, Graphics.FONT_XTINY, unit, Graphics.TEXT_JUSTIFY_LEFT);
        } else {
            dc.drawText(cx, valueY, vf, value, Graphics.TEXT_JUSTIFY_CENTER);
            if (unitBelow) {
                dc.drawText(cx, valueY + Graphics.getFontHeight(vf) + 1, Graphics.FONT_XTINY, unit, Graphics.TEXT_JUSTIFY_CENTER);
            }
        }
        if (withLabel) {
            dc.drawText(cx, top, Graphics.FONT_XTINY, label, Graphics.TEXT_JUSTIFY_CENTER);
        }
    }

    //! Valeur prête à dessiner : « -- » si absente OU si le modèle n'a rien
    //! reçu depuis $.STALE_MS (l'indicateur _drawStale est posé une fois par
    //! dessin dans _drawMetrics — même seuil, même jugement que l'air ANT+,
    //! cf. AntBridge.isFresh/sendNext : ce que l'écran cache est exactement
    //! ce que le pont écrit en marqueurs invalides). Le FIT n'est pas touché.
    private function _fmt0(v as Number?) as String {
        if (v == null || _drawStale) {
            return "--";
        }
        return v.toString();
    }
}

(:test)
function gaugePlanTest(logger as Test.Logger) as Boolean {
    // hXtiny = 20 px throughout: tiers are legibility units, not pixels.
    var big = $.EbikeDataField.gaugePlan(720, 720, 20);
    Test.assertEqualMessage(2, big[:tier], "large square field is the grand tier");
    Test.assertEqualMessage(21, big[:pen], "pen capped at 21 on a large field");
    Test.assertEqualMessage(1.0, big[:flat], "square field keeps a circle");
    Test.assertEqualMessage(0.42, big[:gaugeShare], "grand tier gauge share");
    Test.assertEqualMessage(60.0, big[:theta], "full 10h..14h cap on a square field");

    var wide = $.EbikeDataField.gaugePlan(480, 240, 20);
    Test.assertEqualMessage(7, wide[:pen], "pen scales with the short side");
    Test.assertEqualMessage(0.5, wide[:flat], "wide field flattens the arc");
    Test.assertEqualMessage(60.0, wide[:theta], "flattening comes from ry, not theta");

    var flatFloor = $.EbikeDataField.gaugePlan(480, 120, 20);
    Test.assertEqualMessage(0.45, flatFloor[:flat], "flattening floors at 0.45");
    Test.assertEqualMessage(1, flatFloor[:tier], "short side 120 = medium tier");

    var tiny = $.EbikeDataField.gaugePlan(80, 80, 20);
    Test.assertEqualMessage(0, tiny[:tier], "minuscule field is the small tier");
    Test.assertEqualMessage(6, tiny[:pen], "pen floors at 6: the arc is never dropped");
    Test.assertEqualMessage(0.28, tiny[:gaugeShare], "small tier gauge share");

    var tall = $.EbikeDataField.gaugePlan(240, 480, 20);
    Test.assertEqualMessage(1.0, tall[:flat], "tall field keeps a circle, never stretches vertically");
    return true;
}

class EbikeField extends Application.AppBase {
    private var _ble as BleManager? = null;
    private var _demo as DemoManager? = null;
    private var _model as EbikeData? = null;
    private var _bridge as AntBridge? = null;

    public function initialize() {
        AppBase.initialize();
    }

    public function onStart(state as Dictionary?) as Void {
        var model = new EbikeData();
        _model = model;
        if (EbikeConfig.isDemo()) {
            _demo = new DemoManager(model);
            _ble = null;
        } else {
            //! getShared(), never new BleManager(): the GATT profiles are
            //! registered once per run of the app and the failure is contained.
            var ble = BleManager.getShared(model);
            _ble = ble;
            _demo = null;
            if (ble != null) {
                ble.startScan();
                startBridge(model, ble);
            }
        }
    }

    public function onStop(state as Dictionary?) as Void {
        var bridge = _bridge;
        if (bridge != null) {
            bridge.stop();
            _bridge = null;
        }
        var ble = _ble;
        if (ble != null) {
            ble.stop();
        }
    }

    //! The bridge starts with the app, before any receiver activity: a
    //! receiver fixes at activity start what it records, so the identity
    //! pages must be airborne first (bench ride 2). Since bench H it is
    //! started in demo mode too (see getInitialView / _ensureMode): the
    //! draw pump (onIdleBeat) feeds it even with no BLE frames.
    private function startBridge(model as EbikeData, ble as BleManager) as Void {
        if (!AntBridge.isSupported() || !EbikeConfig.isBridgeEnabled()) {
            return;
        }
        var bridge = new AntBridge(model);
        _bridge = bridge;
        ble.setBridge(bridge);
        bridge.start();
    }

    public function getInitialView() as [Views] or [Views, InputDelegates] {
        var model = _model;
        if (model == null) {
            model = new EbikeData();
            _model = model;
        }
        if (EbikeConfig.isDemo()) {
            var demo = _demo;
            if (demo == null) {
                demo = new DemoManager(model);
                _demo = demo;
            }
            //! Only stopped, never discarded: the shared manager keeps its
            //! registered profiles, so leaving demo mode does not register
            //! them a second time.
            var ble = _ble;
            if (ble != null && ble.isActive()) {
                ble.stop();
            }
            //! Le pont suit le même rule que _ensureMode : le banc H le veut
            //! vivant en démo (un seul émetteur à l'antenne, §19 du dossier).
            var dbridge = _bridge;
            if (dbridge == null && AntBridge.isSupported() && EbikeConfig.isBridgeEnabled()) {
                var mb = new AntBridge(model);
                _bridge = mb;
                if (ble != null) {
                    ble.setBridge(mb);
                }
                mb.start();
            }
        } else {
            var ble = _ble;
            if (ble == null) {
                ble = BleManager.getShared(model);
                _ble = ble;
            }
            if (ble != null && !ble.isActive()) {
                ble.startScan();
            }
            _demo = null;
            //! The settings menu can flip the bridge between view creations:
            //! attach and start on the way in, the demo branch stops it on
            //! the way out. Same instance otherwise - never a second set of
            //! ANT channels.
            var cur = _bridge;
            if (cur == null && ble != null) {
                startBridge(model, ble);
            } else if (cur != null && !EbikeConfig.isBridgeEnabled()) {
                //! Le reglage vient d'etre coupe : l'air doit suivre le reglage
                //! a ce moment-la, pas a l'arret de l'activite.
                cur.stop();
                _bridge = null;
                if (ble != null) {
                    ble.setBridge(null);
                }
            } else if (cur != null && ble != null) {
                ble.setBridge(cur);
            }
        }
        return [new $.EbikeDataField(model, _ble, _demo, _bridge)];
    }

    public function getSettingsView() as [Views] or [Views, InputDelegates] or Null {
        var menu = new $.EbikeSettingsMenu();
        return [menu, new $.EbikeSettingsMenuDelegate(menu)];
    }
}
