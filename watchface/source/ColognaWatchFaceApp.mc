import Toybox.Application;
import Toybox.Background;
import Toybox.Time;
import Toybox.System;
import Toybox.Lang;
import Toybox.WatchUi;

(:background)
class ColognaWatchFaceApp extends Application.AppBase {

    function initialize() {
        AppBase.initialize();
    }

    function onStart(state as Dictionary?) as Void {
        ensureSchedule();
    }

    function onStop(state as Dictionary?) as Void {
    }

    // Agenda a consulta a nuvem conforme as configuracoes.
    // Sem URL ou chave: nenhuma consulta (economia de bateria).
    function ensureSchedule() as Void {
        try {
            var reg = Background.getTemporalEventRegisteredTime();
            var key = Application.Properties.getValue("WatchAccessToken");
            var url = Application.Properties.getValue("WorkerUrl");
            var configured = (key instanceof String && key.length() > 0 &&
                              url instanceof String && url.length() >= 8);
            if (!configured) {
                if (reg != null) { Background.deleteTemporalEvent(); }
                return;
            }
            var minutes = 5;
            var m = Application.Properties.getValue("UpdateInterval");
            if (m instanceof Number && m >= 5) { minutes = m; }
            var want = minutes * 60;
            if (reg instanceof Time.Duration && reg.value() == want) { return; }
            if (reg != null) { Background.deleteTemporalEvent(); }
            Background.registerForTemporalEvent(new Time.Duration(want));
        } catch (e) {
        }
    }

    function getServiceDelegate() as [System.ServiceDelegate] {
        return [new HealthCloudService()];
    }

    function onBackgroundData(data) as Void {
        if (data == null || !(data instanceof Dictionary)) { return; }
        var old = Application.Storage.getValue("hc_data");
        if (old != null && old instanceof Dictionary) {
            if (data["date"] != null && old["date"] != null && data["date"].equals(old["date"])) {
                if (data["water_ml"] == null) { data["water_ml"] = old["water_ml"]; }
                if (data["water_goal_ml"] == null) { data["water_goal_ml"] = old["water_goal_ml"]; }
            }
            if (data["sleep_score"] == null && old["sleep_score"] != null) {
                data["sleep_score"] = old["sleep_score"];
                data["sleep_date"] = old["sleep_date"];
            }
        }
        Application.Storage.setValue("hc_data", data);
        WatchUi.requestUpdate();
    }

    function onSettingsChanged() as Void {
        ensureSchedule();
        WatchUi.requestUpdate();
    }

    function getInitialView() as [Views] or [Views, InputDelegates] {
        return [new ColognaWatchFaceView()];
    }
}