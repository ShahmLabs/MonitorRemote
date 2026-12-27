package local.monitorremote;

import android.app.*;
import android.app.job.*;
import android.content.*;
import org.json.*;

public final class MonitorJob extends JobService {
    private static final int JOB=9444;
    private JobParameters active;

    static void schedule(Context context) {
        JobScheduler jobs=context.getSystemService(JobScheduler.class);
        if(jobs.getPendingJob(JOB)==null) {
            jobs.schedule(new JobInfo.Builder(JOB,new ComponentName(context,MonitorJob.class))
                .setPersisted(true).setPeriodic(15*60*1000L).build());
        }
    }

    @Override public boolean onStartJob(JobParameters params) {
        active=params;
        new Thread(()->{
            Remote.Status status=Remote.check(this);
            new android.os.Handler(getMainLooper()).post(()->{
                if(active!=params) return;
                active=null;
                observe(this,status);
                jobFinished(params,false);
            });
        },"Monitor check").start();
        return true;
    }

    @Override public boolean onStopJob(JobParameters params) {
        active=null;
        return false;
    }

    // Both callers post to the main thread. A delayed poll must not undo a newer result.
    private static Remote.Status latest;
    static Remote.Status observe(Context c, Remote.Status status) {
        if(latest!=null && status.started-latest.started<=0) return latest;
        latest=status;
        SharedPreferences prefs=c.getSharedPreferences("monitor",MODE_PRIVATE);
        boolean online=status.connected();
        if(prefs.contains("online") && prefs.getBoolean("online",false)!=online)
            notify(c,1,online?"PC reconnected":status.message);
        SharedPreferences.Editor edit=prefs.edit().putBoolean("online",online);
        if(online && status.changes!=null) {
            long last=prefs.getLong("last",0);
            String power=prefs.getString("power","unknown");
            StringBuilder transitions=new StringBuilder();
            for(int i=0;i<status.changes.length();i++) {
                JSONObject change=status.changes.optJSONObject(i);
                if(change==null || change.optLong("time")<=last) continue;
                last=change.optLong("time");
                String next=change.optString("power");
                if(!next.equals(power) && prefs.contains("last")) {
                    if(transitions.length()>0) transitions.append(" → ");
                    transitions.append(next);
                }
                power=next;
            }
            if(transitions.length()>0) notify(c,2,"Display "+transitions);
            edit.putLong("last",last).putString("power",power);
        }
        if(status.version>BuildConfig.VERSION_CODE && status.version>prefs.getInt("notified",0)) {
            if(notify(c,3,"An update is ready to install")) edit.putInt("notified",status.version);
        }
        edit.apply();
        return status;
    }

    private static boolean notify(Context c,int id,String message) {
        NotificationManager manager=c.getSystemService(NotificationManager.class);
        if(!manager.areNotificationsEnabled()) return false;
        manager.createNotificationChannel(new NotificationChannel("monitor","Monitor changes",NotificationManager.IMPORTANCE_LOW));
        PendingIntent open=PendingIntent.getActivity(c,0,new Intent(c,MainActivity.class),PendingIntent.FLAG_IMMUTABLE);
        manager.notify(id,new Notification.Builder(c,"monitor").setSmallIcon(R.drawable.monitor)
            .setContentTitle(c.getString(R.string.app_name)).setContentText(message)
            .setStyle(new Notification.BigTextStyle().bigText(message)).setAutoCancel(true).setContentIntent(open).build());
        return true;
    }
}
