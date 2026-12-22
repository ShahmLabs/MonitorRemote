package local.monitorremote;

import android.content.Context;
import android.content.pm.*;
import android.os.Build;
import org.json.*;
import java.io.*;
import java.net.URL;
import java.util.Arrays;
import javax.net.ssl.HttpsURLConnection;

final class Remote {
    private static HttpsURLConnection open(String path, boolean post) throws IOException {
        URL url=new URL("https://pc.example.invalid:9444/"+path);
        HttpsURLConnection c=(HttpsURLConnection)url.openConnection();
        c.setInstanceFollowRedirects(false);
        c.setUseCaches(false);
        c.setConnectTimeout(4500);
        c.setReadTimeout(6500);
        c.setRequestProperty("Authorization","Bearer "+BuildConfig.KEY);
        if (post) {
            c.setRequestMethod("POST");
            c.setDoOutput(true);
            c.setFixedLengthStreamingMode(0);
        }
        return c;
    }

    static final class Status {
        final String power, message;
        final int version;
        final JSONArray changes;
        Status(String power, String message, int version, JSONArray changes) {
            this.power=power;
            this.message=message;
            this.version=version;
            this.changes=changes;
        }
        boolean connected() { return power!=null; }
    }

    static Status check() {
        HttpsURLConnection c=null;
        try {
            c=open("status",false);
            int code=c.getResponseCode();
            if (code==404) return new Status("unknown","PC connected · host update required",0,null);
            if (code!=200) return new Status(null,error(code),0,null);
            try (BufferedReader r=new BufferedReader(new InputStreamReader(c.getInputStream(),"UTF-8"))) {
                String json=r.readLine();
                if(json==null) throw new IOException("Empty response");
                JSONObject data=new JSONObject(json);
                return new Status(data.getString("power"),"PC connected",data.getInt("version"),data.getJSONArray("changes"));
            }
        } catch (IOException | JSONException e) {
            return new Status(null,"PC unreachable · check Tailscale",0,null);
        } finally { if(c!=null) c.disconnect(); }
    }

    private static String error(int code) {
        if(code==401 || code==403) return "Access denied · check the pairing key";
        if(code==502 || code==503) return "PC host unavailable";
        return "PC returned HTTP "+code;
    }

    static String command(boolean on) {
        HttpsURLConnection c=null;
        try {
            c=open(on?"on":"off",true);
            c.getOutputStream().close();
            int code=c.getResponseCode();
            return code==200 ? null : error(code);
        } catch(IOException e) {
            return "Command unconfirmed · check the display state";
        } finally { if(c!=null) c.disconnect(); }
    }

    static File download(Context context,int expected) throws Exception {
        File dir=new File(context.getCacheDir(),"updates");
        if (!dir.isDirectory() && !dir.mkdirs()) throw new IOException();
        File target=new File(dir,"MonitorRemote.apk");
        HttpsURLConnection c=open("app.apk",false);
        try {
            if(c.getResponseCode()!=200) throw new IOException();
            try(InputStream in=c.getInputStream(); OutputStream out=new FileOutputStream(target)) {
                byte[] buf=new byte[16384];
                int total=0,n;
                while((n=in.read(buf))!=-1) {
                    if((total+=n)>16*1024*1024) throw new IOException();
                    out.write(buf,0,n);
                }
            }
            PackageManager pm=context.getPackageManager();
            int flags=Build.VERSION.SDK_INT>=28 ? PackageManager.GET_SIGNING_CERTIFICATES : PackageManager.GET_SIGNATURES;
            PackageInfo candidate=pm.getPackageArchiveInfo(target.getAbsolutePath(),flags);
            PackageInfo self=pm.getPackageInfo(context.getPackageName(),flags);
            if(candidate==null || !self.packageName.equals(candidate.packageName) ||
                code(candidate)!=expected || expected<=code(self) || !Arrays.equals(signers(self),signers(candidate)))
                throw new SecurityException();
            return target;
        } catch(Exception e) {
            target.delete();
            throw e;
        } finally { c.disconnect(); }
    }

    private static long code(PackageInfo info) {
        return Build.VERSION.SDK_INT>=28 ? info.getLongVersionCode() : info.versionCode;
    }

    private static Signature[] signers(PackageInfo info) {
        Signature[] signatures=Build.VERSION.SDK_INT>=28 ? info.signingInfo.getApkContentsSigners() : info.signatures;
        if(signatures==null || signatures.length!=1) throw new SecurityException();
        return signatures;
    }
}
