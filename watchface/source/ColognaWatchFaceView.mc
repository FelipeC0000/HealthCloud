import Toybox.Application;
import Toybox.Lang;
import Toybox.ActivityMonitor;
import Toybox.Activity;
import Toybox.Complications;
import Toybox.Graphics;
import Toybox.Math;
import Toybox.SensorHistory;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.UserProfile;
import Toybox.WatchUi;

// Health Cloud 1.2.0 - layout aprovado preservado; cores configuraveis.
class ColognaWatchFaceView extends WatchUi.WatchFace {
    const BLACK = 0x000000;
    const WHITE = 0xFFFFFF;
    const GRAY = 0xAAAAAA;
    const TRACK = 0x555555;
    const BLUE = 0x0088FF;

    var iconBB;
    var iconBattery;
    var iconStress;
    var iconSunrise;
    var iconSunset;
    var iconSleep;
    var iconIntensity;
    var iconRecovery;
    var iconWater;
    var iconSteps;
    var iconRunner;
    var iconSwim;
    var iconStrength;
    var iconFont = null;

    // Cores ativas (-1 em cIcon = cores originais dos icones PNG).
    var cTime = 0xFFFFFF;
    var cDate = 0xAAAAAA;
    var cVal = 0xAAAAAA;
    var cIcon = -1;
    var cArc = 0x0088FF;

    var sportsLastMinute = -1;
    var sportsWeekKey = "";
    var swimMetersCached = null;
    var wakeBB = null;
    var wakeBBDay = -1;

    function initialize() { WatchFace.initialize(); }

    function onLayout(dc as Dc) as Void {
        iconBB = WatchUi.loadResource(Rez.Drawables.IconBodyBattery);
        iconBattery = WatchUi.loadResource(Rez.Drawables.IconBattery);
        iconStress = WatchUi.loadResource(Rez.Drawables.IconStress);
        iconSunrise = WatchUi.loadResource(Rez.Drawables.IconSunrise);
        iconSunset = WatchUi.loadResource(Rez.Drawables.IconSunset);
        iconSleep = WatchUi.loadResource(Rez.Drawables.IconSleep);
        iconIntensity = WatchUi.loadResource(Rez.Drawables.IconIntensity);
        iconRecovery = WatchUi.loadResource(Rez.Drawables.IconRecovery);
        iconWater = WatchUi.loadResource(Rez.Drawables.IconWater);
        iconSteps = WatchUi.loadResource(Rez.Drawables.IconSteps);
        iconRunner = WatchUi.loadResource(Rez.Drawables.IconRunner);
        iconSwim = WatchUi.loadResource(Rez.Drawables.IconSwim);
        iconStrength = WatchUi.loadResource(Rez.Drawables.IconStrength);
    }

    // Le uma cor das configuracoes; usa o padrao se ausente ou invalida.
    function colorProp(id, def) {
        try {
            var v = Application.Properties.getValue(id);
            if (v instanceof Number) { return v; }
        } catch (e) { }
        return def;
    }

    function loadStyle() as Void {
        cTime = colorProp("ColorTime", WHITE);
        cDate = colorProp("ColorDate", GRAY);
        cVal = colorProp("ColorValues", GRAY);
        cIcon = colorProp("ColorIcons", -1);
        cArc = colorProp("ColorArcs", BLUE);
        var all = colorProp("ColorAll", -1);
        if (all >= 0) {
            cTime = all; cDate = all; cVal = all; cIcon = all; cArc = all;
        }
        if (cIcon >= 0 && iconFont == null) {
            try { iconFont = WatchUi.loadResource(Rez.Fonts.IconFont); }
            catch (e) { iconFont = null; }
        }
    }

    // Icone: PNG original ou glifo da fonte de icones na cor escolhida.
    function icon(dc as Dc, x, y, bmp, glyph) as Void {
        if (cIcon < 0 || iconFont == null) {
            dc.drawBitmap(x, y, bmp);
            return;
        }
        dc.setColor(cIcon, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, iconFont, glyph, Graphics.TEXT_JUSTIFY_LEFT);
    }

    function label(dc as Dc, x, y, value, color) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, Graphics.FONT_XTINY, value,
                    Graphics.TEXT_JUSTIFY_CENTER);
    }

    function labelLeft(dc as Dc, x, y, value, color) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, Graphics.FONT_XTINY, value,
                    Graphics.TEXT_JUSTIFY_LEFT);
    }

    function progressArc(dc as Dc, cx, cy, r, first, last, fraction) as Void {
        dc.setPenWidth(4);
        dc.setColor(TRACK, Graphics.COLOR_TRANSPARENT);
        dc.drawArc(cx, cy, r, Graphics.ARC_COUNTER_CLOCKWISE, first, last);
        if (fraction != null) {
            var p = fraction.toFloat();
            if (p < 0.0) { p = 0.0; }
            if (p > 1.0) { p = 1.0; }
            if (p > 0.0) {
                dc.setColor(cArc, Graphics.COLOR_TRANSPARENT);
                dc.drawArc(cx, cy, r, Graphics.ARC_COUNTER_CLOCKWISE,
                           first, first + ((last - first) * p));
            }
        }
    }

    // Arco esquerdo: preenchimento de baixo para cima, sem alterar geometria.
    function waterArcBottomUp(dc as Dc, cx, cy, r, fraction) as Void {
        dc.setPenWidth(4);
        dc.setColor(TRACK, Graphics.COLOR_TRANSPARENT);
        dc.drawArc(cx, cy, r, Graphics.ARC_COUNTER_CLOCKWISE, 145, 215);
        if (fraction != null) {
            var p = fraction.toFloat();
            if (p < 0.0) { p = 0.0; }
            if (p > 1.0) { p = 1.0; }
            if (p > 0.0) {
                dc.setColor(cArc, Graphics.COLOR_TRANSPARENT);
                dc.drawArc(cx, cy, r, Graphics.ARC_COUNTER_CLOCKWISE,
                    215 - (70 * p), 215);
            }
        }
    }

    // Natacao: segunda a domingo, somente sessoes armazenadas no relogio.
    function weeklySwimMeters() {
        var now = Time.now();
        var day = Gregorian.info(now, Time.FORMAT_SHORT);
        var weekOffset = (day.day_of_week + 5) % 7;
        var weekStart = Time.today().subtract(new Time.Duration(weekOffset * 86400));
        var weekKey = weekStart.value().toString();
        var minuteKey = (now.value() / 60).toNumber();
        if (sportsLastMinute == minuteKey && sportsWeekKey.equals(weekKey)) { return swimMetersCached; }
        sportsLastMinute = minuteKey;
        sportsWeekKey = weekKey;
        var total = 0;
        try {
            var iterator = UserProfile.getUserActivityHistory();
            if (iterator == null) { return null; }
            var item = iterator.next();
            while (item != null) {
                if (item.startTime != null && item.startTime.compare(weekStart) >= 0 &&
                    item.startTime.compare(now) <= 0 && item.type == Activity.SPORT_SWIMMING &&
                    item.distance != null && item.distance >= 0) {
                    total += item.distance;
                }
                item = iterator.next();
            }
            swimMetersCached = total;
        } catch (e) { swimMetersCached = null; }
        return swimMetersCached;
    }

    function arcSpan(dc as Dc, x, y, r, a0, a1) as Void {
        if (a1 <= 360) {
            dc.drawArc(x, y, r, Graphics.ARC_COUNTER_CLOCKWISE, a0, a1);
        } else {
            dc.drawArc(x, y, r, Graphics.ARC_COUNTER_CLOCKWISE, a0, 360);
            dc.drawArc(x, y, r, Graphics.ARC_COUNTER_CLOCKWISE, 0, a1 - 360);
        }
    }

    function compactGoal(goal) {
        if (goal < 1000) { return goal.toString(); }
        var tenths = ((goal + 50) / 100).toNumber();
        var whole = tenths / 10;
        var dec = tenths % 10;
        if (dec == 0) { return whole.toString() + "k"; }
        return whole.toString() + "," + dec.toString() + "k";
    }

    function readComplication(type) {
        try {
            var c = Complications.getComplication(new Complications.Id(type));
            return (c == null) ? null : c.value;
        } catch (e) { return null; }
    }

    function secondsToHHMM(sec) {
        var m = (sec / 60).toNumber();
        return (m / 60).format("%02d") + ":" + (m % 60).format("%02d");
    }

    function computeWakeBB(profile) {
        if (profile == null || profile.wakeTime == null) { return null; }
        var wakeMoment = Time.today().add(profile.wakeTime);
        var now = Time.now();
        if (now.compare(wakeMoment) < 0) { return null; }
        var span = now.subtract(wakeMoment).value() + 1800;
        var it = SensorHistory.getBodyBatteryHistory({
            :period => new Time.Duration(span)
        });
        var best = null;
        var bestDiff = 999999;
        var sample = it.next();
        while (sample != null) {
            if (sample.data != null && sample.when != null) {
                var diff = (sample.when.value() - wakeMoment.value()).abs();
                if (diff < bestDiff) { bestDiff = diff; best = sample.data; }
            }
            sample = it.next();
        }
        return best;
    }

    function onUpdate(dc as Dc) as Void {
        loadStyle();
        var w = dc.getWidth();
        var cx = w / 2;
        var cy = dc.getHeight() / 2;
        var radius = (w / 2) - 5;
        dc.setColor(BLACK, BLACK);
        dc.clear();

        var activity = ActivityMonitor.getInfo();
        var steps = activity.steps;
        var goal = activity.stepGoal;
        if (steps == null) { steps = 0; }
        if (goal == null || goal <= 0) { goal = 1; }
        var stepFraction = steps.toFloat() / goal;

        var hc = Application.Storage.getValue("hc_data");
        var waterMl = null;
        var waterGoal = null;
        var sleepScore = null;
        var strengthSeconds = null;
        if (hc != null && hc instanceof Dictionary) {
            var todayKey = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
            var dateKey = todayKey.year.format("%04d") + "-" + todayKey.month.format("%02d") + "-" + todayKey.day.format("%02d");
            if (hc["date"] != null && hc["date"].equals(dateKey)) {
                waterMl = hc["water_ml"];
                waterGoal = hc["water_goal_ml"];
            }
            sleepScore = hc["sleep_score"];
            strengthSeconds = hc["strength_elapsed_seconds"];
        }

        var bb = null;
        var samples = SensorHistory.getBodyBatteryHistory({ :period => 1 });
        if (samples != null) {
            var sample = samples.next();
            if (sample != null) { bb = sample.data; }
        }
        var battery = "--d";
        var stats = System.getSystemStats();
        if (stats.batteryInDays != null) {
            battery = stats.batteryInDays.format("%.0f") + "d";
        }
        var stress = (activity.stressScore == null) ?
                     "--" : activity.stressScore.toString();
        var intensity = "--";
        if (activity.activeMinutesWeek != null) {
            intensity = activity.activeMinutesWeek.total.toString();
        }
        var recovery = "--";
        if (activity.timeToRecovery != null) {
            recovery = activity.timeToRecovery.toString() + "h";
        }
        var profile = UserProfile.getProfile();
        var vo2 = "--";
        if (profile != null && profile.vo2maxRunning != null) {
            vo2 = profile.vo2maxRunning.toString();
        }

        var clock = System.getClockTime();
        var hourText = clock.hour.format("%02d") + ":" + clock.min.format("%02d");
        var today = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        var days = ["DOM", "SEG", "TER", "QUA", "QUI", "SEX", "SAB"];
        var months = ["JAN", "FEV", "MAR", "ABR", "MAI", "JUN",
                      "JUL", "AGO", "SET", "OUT", "NOV", "DEZ"];
        var dateText = days[today.day_of_week - 1] + " " +
                       today.day.format("%02d") + " " +
                       months[today.month - 1];

        var solar = "--:--";
        var rising = false;
        var sunrise = readComplication(Complications.COMPLICATION_TYPE_SUNRISE);
        var sunset = readComplication(Complications.COMPLICATION_TYPE_SUNSET);
        var nowSec = clock.hour * 3600 + clock.min * 60;
        if (sunrise instanceof Number && sunset instanceof Number) {
            if (nowSec >= sunrise && nowSec < sunset) {
                solar = secondsToHHMM(sunset);
            } else {
                solar = secondsToHHMM(sunrise);
                rising = true;
            }
        }

        if (wakeBBDay != today.day) {
            var wakeReading = computeWakeBB(profile);
            if (wakeReading != null) {
                wakeBB = wakeReading;
                wakeBBDay = today.day;
            }
        }

        // Complication nativa tipo 19: distancia semanal de corrida, em metros.
        var weeklyRunKm = "--";
        var weeklyRunMeters = readComplication(19);
        if (weeklyRunMeters != null &&
            (weeklyRunMeters instanceof Number || weeklyRunMeters instanceof Float) &&
            weeklyRunMeters >= 0) {
            weeklyRunKm = (weeklyRunMeters.toFloat() / 1000.0).format("%.1f");
        }
        var swimMeters = weeklySwimMeters();
        var swimKm = (swimMeters == null) ? "--" : (swimMeters.toFloat() / 1000.0).format("%.1f");
        var strengthText = "--";
        if (strengthSeconds instanceof Number || strengthSeconds instanceof Float) {
            strengthText = (strengthSeconds / 3600).toNumber().toString() + ":" +
                           ((strengthSeconds.toNumber() % 3600) / 60).format("%02d");
        }
        var trainingStatus = readComplication(
            Complications.COMPLICATION_TYPE_TRAINING_STATUS);

        // Arcos (geometria aprovada).
        progressArc(dc, cx, cy, radius, 55, 125,
                    (bb == null) ? null : bb.toFloat() / 100.0);
        if (wakeBB != null) {
            var a = Math.toRadians(55 + 70 * wakeBB.toFloat() / 100.0);
            dc.setPenWidth(2);
            dc.setColor(WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawLine(cx + (radius - 6) * Math.cos(a),
                        cy - (radius - 6) * Math.sin(a),
                        cx + (radius + 3) * Math.cos(a),
                        cy - (radius + 3) * Math.sin(a));
        }
        progressArc(dc, cx, cy, radius, 235, 305, stepFraction);
        waterArcBottomUp(dc, cx, cy, radius,
                    (waterMl != null && waterGoal != null && waterGoal > 0) ?
                    waterMl.toFloat() / waterGoal : null);

        // Arco direito: minutos de intensidade / meta semanal Garmin.
        var weeklyGoal = activity.activeMinutesWeekGoal;
        var intensityProgress = null;
        if (weeklyGoal != null && weeklyGoal > 0 && activity.activeMinutesWeek != null) {
            intensityProgress = activity.activeMinutesWeek.total.toFloat() / weeklyGoal;
            if (intensityProgress < 0.0) { intensityProgress = 0.0; }
            if (intensityProgress > 1.0) { intensityProgress = 1.0; }
        }
        dc.setPenWidth(4);
        dc.setColor(TRACK, Graphics.COLOR_TRANSPARENT);
        arcSpan(dc, cx, cy, radius, 325, 395);
        if (intensityProgress != null && intensityProgress > 0.0) {
            dc.setColor(cArc, Graphics.COLOR_TRANSPARENT);
            arcSpan(dc, cx, cy, radius, 325, 325 + 70 * intensityProgress);
        }

        // Topo: Body Battery; bateria e sol (valor acima); estresse e sono (laterais).
        icon(dc, 108, 11, iconBB, "A");
        label(dc, 144, 11, (bb == null) ? "--" : bb.format("%.0f"), cVal);
        label(dc, 66, 33, battery, cVal);
        icon(dc, 56, 52, iconBattery, "B");
        icon(dc, 83, 44, iconStress, "C");
        labelLeft(dc, 106, 44, stress, cVal);
        icon(dc, 133, 44, iconSleep, "F");
        labelLeft(dc, 156, 44, (sleepScore == null) ? "--" : sleepScore.toString(), cVal);
        label(dc, 194, 33, solar, cVal);
        icon(dc, 184, 52, rising ? iconSunrise : iconSunset, rising ? "D" : "E");

        // Data e hora.
        label(dc, cx, 70, dateText, cDate);
        dc.setColor(cTime, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, 70, Graphics.FONT_NUMBER_THAI_HOT,
                    hourText, Graphics.TEXT_JUSTIFY_CENTER);

        // Laterais: agua (meta no topo do arco) e minutos de intensidade.
        icon(dc, 8, 112, iconWater, "I");
        label(dc, 18, 132,
              (waterMl == null) ? "--" : (waterMl / 1000.0).format("%.1f"), cVal);
        label(dc, 39, 44,
              (waterGoal == null || waterGoal <= 0) ? "--" :
              (waterGoal.toFloat() / 1000.0).format("%.1f") + "L", cVal);
        icon(dc, 232, 112, iconIntensity, "G");
        label(dc, 244, 132, intensity, cVal);

        // Faixa inferior.
        label(dc, 135, 166,
              (trainingStatus == null) ? "--" : trainingStatus.toString(), cVal);
        label(dc, 40, 166, "VO2", cVal);
        label(dc, 65, 166, vo2, cVal);
        icon(dc, 190, 166, iconRecovery, "H");
        label(dc, 223, 166, recovery, cVal);

        // Esportes: corrida, natacao, forca.
        icon(dc, 35, 192, iconRunner, "K");
        label(dc, 72, 192, weeklyRunKm + "km", cVal);
        icon(dc, 106, 192, iconSwim, "L");
        labelLeft(dc, 129, 192, swimKm + "km", cVal);
        icon(dc, 180, 192, iconStrength, "M");
        labelLeft(dc, 203, 192, strengthText, cVal);

        // Passos e meta compacta.
        icon(dc, 104, 230, iconSteps, "J");
        labelLeft(dc, 128, 230, steps.toString(), cVal);
        label(dc, 207, 212, compactGoal(goal), cVal);
    }
}