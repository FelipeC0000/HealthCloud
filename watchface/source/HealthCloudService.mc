import Toybox.Application;
import Toybox.Background;
import Toybox.Communications;
import Toybox.System;
import Toybox.Lang;

// Consulta o Worker configurado pelo usuario (URL + chave do relogio).
// A chave da API Garmin fica somente no Worker, nunca no relogio.
(:background)
class HealthCloudService extends System.ServiceDelegate {

    function initialize() {
        ServiceDelegate.initialize();
    }

    function onTemporalEvent() as Void {
        var key = Application.Properties.getValue("WatchAccessToken");
        var url = Application.Properties.getValue("WorkerUrl");
        if (!(key instanceof Lang.String) || key.length() == 0 ||
            !(url instanceof Lang.String) || url.length() < 8) {
            Background.exit(null);
            return;
        }
        var base = url;
        var chars = base.toCharArray();
        if (chars.size() > 0 && chars[chars.size() - 1] == '/') {
            var trimmed = base.substring(0, chars.size() - 1);
            if (trimmed != null) { base = trimmed; }
        }
        try {
            Communications.makeWebRequest(
                base + "/v1/metrics",
                {},
                {
                    :method => Communications.HTTP_REQUEST_METHOD_GET,
                    :headers => { "x-healthcloud-key" => key },
                    :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
                },
                method(:onResponse)
            );
        } catch (e) {
            Background.exit(null);
        }
    }

    function onResponse(
        code as Lang.Number,
        data as Null or Lang.ByteArray or Lang.Dictionary or
                Lang.String or Toybox.PersistedContent.Iterator
    ) as Void {
        if (code == 200 && data != null && data instanceof Lang.Dictionary) {
            Background.exit(data);
            return;
        }
        Background.exit(null);
    }
}