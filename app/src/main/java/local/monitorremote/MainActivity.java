package local.monitorremote;

import android.app.Activity;
import android.os.Bundle;
import android.widget.Button;
import android.widget.TextView;
import java.io.IOException;
import java.net.URL;
import javax.net.ssl.HttpsURLConnection;

public class MainActivity extends Activity {
    private Button on, off;
    private TextView status;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        setContentView(R.layout.main);
        on = findViewById(R.id.on);
        off = findViewById(R.id.off);
        status = findViewById(R.id.status);
        on.setOnClickListener(v -> request("on"));
        off.setOnClickListener(v -> request("off"));
        request("");
    }

    private void request(String action) {
        on.setEnabled(false);
        off.setEnabled(false);
        status.setText(R.string.connecting);
        new Thread(() -> {
            String result = send(action);
            runOnUiThread(() -> {
                status.setText(result);
                on.setEnabled(true);
                off.setEnabled(true);
            });
        }).start();
    }

    private String send(String action) {
        HttpsURLConnection connection = null;
        try {
            URL url = new URL("https://pc.example.invalid:9444/" + action);
            connection = (HttpsURLConnection) url.openConnection();
            connection.setInstanceFollowRedirects(false);
            connection.setConnectTimeout(5000);
            connection.setReadTimeout(10000);
            connection.setRequestProperty("Authorization", "Bearer " + BuildConfig.KEY);
            if (!action.isEmpty()) connection.setRequestMethod("POST");
            if (connection.getResponseCode() != 200) return getString(R.string.failed);
            if (action.isEmpty()) return getString(R.string.ready);
            return getString(R.string.sent, getString(action.equals("on") ? R.string.on : R.string.off));
        } catch (IOException e) {
            return getString(R.string.offline);
        } finally {
            if (connection != null) connection.disconnect();
        }
    }
}
