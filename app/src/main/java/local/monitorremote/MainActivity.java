package local.monitorremote;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.*;
import android.provider.Settings;
import android.view.View;
import android.widget.*;
import androidx.core.content.FileProvider;
import java.io.File;
import java.util.concurrent.*;

public class MainActivity extends Activity {
    private final Handler main=new Handler(Looper.getMainLooper());
    private final ExecutorService io=Executors.newSingleThreadExecutor();
    private final Runnable poll=()->refresh(null);
    private Button on,off,refresh,update;
    private TextView status,power;
    private boolean visible,busy;
    private Boolean queued;
    private int version,failures;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        setContentView(R.layout.main);
        on=findViewById(R.id.on);
        off=findViewById(R.id.off);
        status=findViewById(R.id.status);
        power=findViewById(R.id.power);
        refresh=findViewById(R.id.refresh);
        update=findViewById(R.id.update);
        status.setText(R.string.connecting);
        on.setOnClickListener(v->refresh(true));
        off.setOnClickListener(v->refresh(false));
        refresh.setOnClickListener(v->refresh(null));
        update.setOnClickListener(v->install());
        MonitorJob.schedule(this);
        if(Build.VERSION.SDK_INT>=33 && !getPreferences(MODE_PRIVATE).getBoolean("asked",false)) {
            getPreferences(MODE_PRIVATE).edit().putBoolean("asked",true).apply();
            requestPermissions(new String[]{android.Manifest.permission.POST_NOTIFICATIONS},1);
        }
    }

    @Override protected void onResume() {
        super.onResume();
        visible=true;
        refresh(null);
    }

    @Override protected void onPause() {
        visible=false;
        queued=null;
        main.removeCallbacks(poll);
        super.onPause();
    }

    @Override protected void onDestroy() {
        io.shutdown();
        super.onDestroy();
    }

    private void controls(boolean enabled) {
        on.setEnabled(enabled);
        off.setEnabled(enabled);
        refresh.setEnabled(enabled);
        update.setEnabled(enabled);
    }

    private void refresh(Boolean command) {
        if(!visible) return;
        if(busy) {
            if(command!=null && on.isEnabled()) {
                queued=command;
                controls(false);
            }
            return;
        }
        busy=true;
        main.removeCallbacks(poll);
        if(command!=null) {
            controls(false);
            status.setText(command?"Turning on…":"Turning off…");
        }
        io.execute(()->{
            String error=command==null?null:Remote.command(command);
            if(command!=null && error==null) SystemClock.sleep(550);
            Remote.Status s=Remote.check();
            main.post(()->{
                busy=false;
                if(isDestroyed()) return;
                MonitorJob.observe(this,s);
                controls(true);
                Boolean next=queued;
                queued=null;
                if(next!=null && visible && s.connected()) {
                    refresh(next);
                    return;
                }
                on.setEnabled(s.connected());
                off.setEnabled(s.connected());
                failures=s.connected()?0:Math.min(failures+1,4);
                int delay=failures==0?4:Math.min(30,2<<failures);
                power.setText(!s.connected()?"Offline":"on".equals(s.power)?"Display on":
                    "off".equals(s.power)?"Display off":"dim".equals(s.power)?"Display dimmed":"Power unknown");
                status.setText(error!=null?error:s.connected()?s.message:s.message+"\nRetrying in "+delay+"s");
                version=s.version;
                update.setVisibility(version>BuildConfig.VERSION_CODE?View.VISIBLE:View.GONE);
                if(visible) main.postDelayed(poll,delay*1000L);
            });
        });
    }

    private void install() {
        if(busy) return;
        if(!getPackageManager().canRequestPackageInstalls()) {
            Toast.makeText(this,"Allow this source, then tap Install update again.",Toast.LENGTH_LONG).show();
            startActivity(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,Uri.parse("package:"+getPackageName())));
            return;
        }
        busy=true;
        controls(false);
        main.removeCallbacks(poll);
        status.setText("Verifying update…");
        io.execute(()->{
            try {
                File apk=Remote.download(this,version);
                Uri uri=FileProvider.getUriForFile(this,"local.monitorremote.updates",apk);
                main.post(()->{
                    busy=false;
                    if(!visible) return;
                    controls(true);
                    startActivity(new Intent(Intent.ACTION_VIEW).setDataAndType(uri,"application/vnd.android.package-archive")
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION));
                });
            } catch(Exception e) {
                main.post(()->{
                    busy=false;
                    if(!visible) return;
                    controls(true);
                    status.setText(e instanceof SecurityException?"Update rejected · invalid app or signer":"Download failed · try again");
                    main.postDelayed(poll,8000);
                });
            }
        });
    }
}
