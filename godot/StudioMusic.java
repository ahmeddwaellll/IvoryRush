package studio;

import android.app.Activity;
import android.view.Display;
import android.view.WindowManager;
import android.os.Build;
import android.content.*;
import android.database.Cursor;
import android.net.Uri;
import android.provider.DocumentsContract;
import android.provider.DocumentsContract.Document;
import android.media.MediaMetadataRetriever;
import android.graphics.*;
import java.io.*;
import java.util.*;
import java.util.concurrent.*;
import org.json.*;
import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.UsedByGodot;

public class StudioMusic extends GodotPlugin {
    private final Map<String,Uri> tracks=new ConcurrentHashMap<>();
    private final ExecutorService worker=Executors.newSingleThreadExecutor();
    private final ExecutorService scanner=Executors.newSingleThreadExecutor();
    private final ExecutorService covers=Executors.newSingleThreadExecutor();
    private final BlockingQueue<String> pages=new ArrayBlockingQueue<>(6);
    private final Queue<String> results=new ConcurrentLinkedQueue<>();
    private final BlockingQueue<String> images=new ArrayBlockingQueue<>(10);
    private final Semaphore slots=new Semaphore(12);
    private volatile int generation;

    @UsedByGodot public float density(){
        return context.getResources().getDisplayMetrics().density;
    }
    @UsedByGodot public void refresh(){
        Activity activity=getActivity();
        if(activity==null)return;
        activity.runOnUiThread(()->{
            try{
                Display screen=activity.getWindowManager().getDefaultDisplay();
                Display.Mode mode=screen.getMode();
                float hz=mode.getRefreshRate();
                for(Display.Mode candidate:screen.getSupportedModes()){
                    if(candidate.getPhysicalWidth()==mode.getPhysicalWidth() &&
                       candidate.getPhysicalHeight()==mode.getPhysicalHeight())
                        hz=Math.max(hz,candidate.getRefreshRate());
                }
                WindowManager.LayoutParams params=activity.getWindow().getAttributes();
                params.preferredRefreshRate=hz;
                activity.getWindow().setAttributes(params);
                if(Build.VERSION.SDK_INT>=35)activity.getWindow().getDecorView().setRequestedFrameRate(hz);
            }catch(RuntimeException ignored){ /* Keep the system-selected refresh rate. */ }
        });
    }
    @Override public void onMainDestroy(){
        generation++;
        scanner.shutdownNow();
        worker.shutdownNow();
        covers.shutdownNow();
        super.onMainDestroy();
    }
    private final Context context;
    public StudioMusic(Godot godot){
        super(godot);
        context=godot.getActivity().getApplicationContext();
    }
    @Override public String getPluginName(){return "StudioMusic";}
    @UsedByGodot public String poll(boolean waitingForTrack){
        String value=results.poll();
        if(value==null && !waitingForTrack)value=pages.poll();
        if(value==null)value=images.poll();
        return value==null?"":value;
    }
    @UsedByGodot public void choose(){
        Activity a=getActivity();
        if(a==null){error();return;}
        a.runOnUiThread(()->{
            Intent i=new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE);
            i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION|Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION);
            try{a.startActivityForResult(i,7192);}catch(Exception e){error();}
        });
    }
    private SharedPreferences prefs(){return context.getSharedPreferences("music",0);}
    private void error(){results.add("{\"error\":true}");}
    private void denied(){
        results.add("{\"denied\":true}");
    }
    @Override public void onMainActivityResult(int request,int code,Intent data){
        if(request!=7192)return;
        if(code!=Activity.RESULT_OK||data==null){results.add("{\"cancelled\":true}");return;}
        try{
            Uri root=data.getData();
            context.getContentResolver().takePersistableUriPermission(root,Intent.FLAG_GRANT_READ_URI_PERMISSION);
            String old=prefs().getString("folder",null);
            prefs().edit().putString("folder",root.toString()).apply();
            if(old!=null&&!old.equals(root.toString())){
                try{context.getContentResolver().releasePersistableUriPermission(Uri.parse(old),Intent.FLAG_GRANT_READ_URI_PERMISSION);}
                catch(SecurityException ignored){}
            }
            restore();
        }catch(Exception e){denied();}
    }
    @UsedByGodot public void restore(){
        String folder=prefs().getString("folder",null);
        if(folder!=null){
            int batch=++generation;
            pages.clear();
            scanner.execute(()->scan(Uri.parse(folder),batch));
        }
    }
    private void scan(Uri root,int batch){
        JSONArray items=new JSONArray();
        ArrayDeque<String> dirs=new ArrayDeque<>();
        Set<String> seen=new HashSet<>();
        try {
            dirs.add(DocumentsContract.getTreeDocumentId(root));
            tracks.clear();
            boolean first=true;
            while(!dirs.isEmpty()){
                String dir=dirs.remove();
                if(!seen.add(dir)) continue;
                Uri children=DocumentsContract.buildChildDocumentsUriUsingTree(root,dir);
                String[] cols={Document.COLUMN_DOCUMENT_ID,Document.COLUMN_DISPLAY_NAME,Document.COLUMN_MIME_TYPE};
                try(Cursor c=context.getContentResolver().query(children,cols,null,null,null)){
                    if(c==null)throw new IOException();
                    while(c.moveToNext()){
                        if(batch!=generation)return;
                        String id=c.getString(0),name=c.getString(1);
                        if(Document.MIME_TYPE_DIR.equals(c.getString(2))){dirs.add(id);continue;}
                        if(name==null || !name.toLowerCase(Locale.ROOT).endsWith(".mp3")) continue;
                        Uri track=DocumentsContract.buildDocumentUriUsingTree(root,id);
                        String key=track.toString();
                        tracks.put(key,track);
                        items.put(new JSONObject().put("id",key).put("name",name));
                        if(items.length()==48){
                            pages.put(new JSONObject().put("items",items).put("first",first).put("more",true).toString());
                            first=false;
                            items=new JSONArray();
                        }
                    }
                }
            }
            if(batch==generation)pages.put(new JSONObject().put("items",items).put("first",first).toString());
        } catch(Exception e){
            if(batch==generation){
                pages.clear();
                if(e instanceof SecurityException)denied();
                else error();
            }
        }
    }
    @UsedByGodot public void prepare(String id){
        worker.execute(()->{
            try{read(tracks.get(id));}catch(SecurityException e){denied();}catch(Exception e){error();}
        });
    }
    @UsedByGodot public boolean thumbnail(String id){
        if(!slots.tryAcquire())return false;
        covers.execute(()->{
            try {
                JSONObject data=new JSONObject().put("thumbnail",id);
                extract(tracks.get(id),data);
                images.put(data.toString());
            } catch(Exception ignored){} finally{slots.release();}
        });
        return true;
    }
    private void read(Uri uri)throws Exception{
        File file=new File(context.getCacheDir(),"studio.mp3");
        try(InputStream in=context.getContentResolver().openInputStream(uri);
            OutputStream out=new FileOutputStream(file)){
            byte[] chunk=new byte[65536];
            long total=0;
            for(int n;(n=in.read(chunk))!=-1;){
                total+=n;
                if(total>96L*1024*1024){
                    results.add("{\"oversize\":true}");
                    return;
                }
                out.write(chunk,0,n);
            }
        }
        JSONObject data=new JSONObject().put("path",file.getAbsolutePath());
        try{extract(Uri.fromFile(file),data);}catch(Exception ignored){}
        results.add(data.toString());
    }
    private void extract(Uri uri,JSONObject data)throws Exception{
        MediaMetadataRetriever meta=new MediaMetadataRetriever();
        try {
            meta.setDataSource(context,uri);

            byte[] art=meta.getEmbeddedPicture();
            if(art!=null){
                BitmapFactory.Options opts=new BitmapFactory.Options();
                opts.inJustDecodeBounds=true;
                BitmapFactory.decodeByteArray(art,0,art.length,opts);
                opts.inJustDecodeBounds=false;
                opts.inSampleSize=1;
                while(Math.max(opts.outWidth,opts.outHeight)/opts.inSampleSize>128) opts.inSampleSize*=2;
                Bitmap bmp=BitmapFactory.decodeByteArray(art,0,art.length,opts);
                if(bmp!=null){
                    ByteArrayOutputStream bytes=new ByteArrayOutputStream();
                    bmp.compress(Bitmap.CompressFormat.JPEG,82,bytes);
                    data.put("cover",android.util.Base64.encodeToString(bytes.toByteArray(),android.util.Base64.NO_WRAP));
                }
            }
        } finally {try{meta.release();}catch(Exception ignored){}}
    }
}
