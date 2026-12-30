package studio;

import android.app.Activity;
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
    private final Map<String,Uri> tracks=new HashMap<>();
    private final ExecutorService worker=Executors.newSingleThreadExecutor();
    private final Queue<String> results=new ConcurrentLinkedQueue<>();
    private final Context context;
    public StudioMusic(Godot godot){
        super(godot);
        context=godot.getActivity().getApplicationContext();
    }
    @Override public String getPluginName(){return "StudioMusic";}
    @UsedByGodot public String poll(){
        String value=results.poll();
        return value==null?"":value;
    }
    @UsedByGodot public void choose(){
        Activity a=getActivity();
        a.runOnUiThread(()->{
            Intent i=new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE);
            i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION|Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION);
            try{a.startActivityForResult(i,7192);}catch(Exception e){error();}
        });
    }
    private SharedPreferences prefs(){return context.getSharedPreferences("music",0);}
    private void error(){results.add("{\"error\":true}");}
    @Override public void onMainActivityResult(int request,int code,Intent data){
        if(request!=7192)return;
        if(code!=Activity.RESULT_OK||data==null){results.add("{}");return;}
        try{
            Uri root=data.getData();
            context.getContentResolver().takePersistableUriPermission(root,Intent.FLAG_GRANT_READ_URI_PERMISSION);
            prefs().edit().putString("folder",root.toString()).apply();
            restore();
        }catch(Exception e){error();}
    }
    @UsedByGodot public void restore(){
        String folder=prefs().getString("folder",null);
        if(folder!=null)worker.execute(()->scan(Uri.parse(folder)));
    }
    private void scan(Uri root){
        JSONArray items=new JSONArray();
        ArrayDeque<String> dirs=new ArrayDeque<>();
        Set<String> seen=new HashSet<>();
        dirs.add(DocumentsContract.getTreeDocumentId(root));
        tracks.clear();
        try {
            while(!dirs.isEmpty()){
                String dir=dirs.remove();
                if(!seen.add(dir)) continue;
                Uri children=DocumentsContract.buildChildDocumentsUriUsingTree(root,dir);
                String[] cols={Document.COLUMN_DOCUMENT_ID,Document.COLUMN_DISPLAY_NAME,Document.COLUMN_MIME_TYPE};
                try(Cursor c=context.getContentResolver().query(children,cols,null,null,null)){
                    if(c==null) continue;
                    while(c.moveToNext()){
                        String id=c.getString(0),name=c.getString(1);
                        if(Document.MIME_TYPE_DIR.equals(c.getString(2))){dirs.add(id);continue;}
                        if(name==null || !name.matches("(?i).+[.](mp3)")) continue;
                        Uri track=DocumentsContract.buildDocumentUriUsingTree(root,id);
                        String key=track.toString();
                        tracks.put(key,track);
                        items.put(new JSONObject().put("id",key).put("name",name));
                    }
                }
            }
            results.add(new JSONObject().put("items",items).toString());
        } catch(Exception e){error();}
    }
    @UsedByGodot public void prepare(String id){
        worker.execute(()->{
            try{read(tracks.get(id));}catch(Exception e){error();}
        });
    }
    @UsedByGodot public void thumbnail(String id){
        worker.execute(()->{
            try {
                JSONObject data=new JSONObject().put("thumbnail",id);
                extract(tracks.get(id),data);
                results.add(data.toString());
            } catch(Exception ignored){}
        });
    }
    private void read(Uri uri)throws Exception{
        File file=new File(context.getCacheDir(),"studio.mp3");
        try(InputStream in=context.getContentResolver().openInputStream(uri);
            OutputStream out=new FileOutputStream(file)){
            byte[] chunk=new byte[65536];
            long total=0;
            for(int n;(n=in.read(chunk))!=-1;){
                total+=n;
                if(total>96L*1024*1024)throw new IOException();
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
