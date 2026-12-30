package com.ahmeddwaellll.ivoryrush;

import android.app.Activity;
import android.content.*;
import android.database.Cursor;
import android.net.Uri;
import android.provider.DocumentsContract;
import android.provider.DocumentsContract.Document;
import android.media.MediaMetadataRetriever;
import android.graphics.*;
import androidx.activity.result.ActivityResult;
import com.getcapacitor.*;
import com.getcapacitor.annotation.ActivityCallback;
import com.getcapacitor.annotation.CapacitorPlugin;
import java.io.*;
import java.util.*;

@CapacitorPlugin(name="MusicFolder")
public class MusicFolder extends Plugin {
    private final Map<String,Uri> tracks = new HashMap<>();
    private SharedPreferences prefs() {
        return getContext().getSharedPreferences("songs",Context.MODE_PRIVATE);
    }
    @PluginMethod public void pick(PluginCall call) {
        Intent i = new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE);
        i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION);
        startActivityForResult(call,i,"picked");
    }
    @ActivityCallback private void picked(PluginCall call,ActivityResult result) {
        if(call==null) return;
        if(result.getResultCode()!=Activity.RESULT_OK || result.getData()==null){
            call.resolve(new JSObject().put("cancelled",true)); return;
        }
        Uri tree=result.getData().getData();
        try {
            getContext().getContentResolver().takePersistableUriPermission(tree,Intent.FLAG_GRANT_READ_URI_PERMISSION);
            prefs().edit().putString("tree",tree.toString()).apply();
            execute(()->scan(call));
        } catch(Exception e){call.reject("Select a readable local folder.");}
    }
    @PluginMethod public void scan(PluginCall call) {
        String saved=prefs().getString("tree",null);
        JSArray items=new JSArray();
        if(saved==null){call.resolve(new JSObject().put("items",items));return;}
        Uri root=Uri.parse(saved);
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
                try(Cursor c=getContext().getContentResolver().query(children,cols,null,null,null)){
                    if(c==null) continue;
                    while(c.moveToNext()){
                        String id=c.getString(0),name=c.getString(1);
                        if(Document.MIME_TYPE_DIR.equals(c.getString(2))){dirs.add(id);continue;}
                        if(name==null || !name.matches("(?i).+[.](mp3|flac|wav|ogg|m4a|opus|aac)")) continue;
                        Uri track=DocumentsContract.buildDocumentUriUsingTree(root,id);
                        String key=track.toString();
                        tracks.put(key,track);
                        items.put(new JSObject().put("id",key).put("name",name));
                    }
                }
            }
            call.resolve(new JSObject().put("items",items));
        } catch(Exception e){call.reject("Choose the folder again to restore access.");}
    }
    @PluginMethod public void prepare(PluginCall call){
        Uri track=tracks.get(call.getString("id"));
        if(track==null){call.reject("Rescan this folder.");return;}
        File file=new File(getContext().getCacheDir(),"current.audio");
        try(InputStream in=getContext().getContentResolver().openInputStream(track);
            OutputStream out=new FileOutputStream(file)){
            byte[] chunk=new byte[65536];
            long total=0;
            for(int n;(n=in.read(chunk))!=-1;){
                total+=n;
                if(total>96L*1024*1024) throw new IOException();
                out.write(chunk,0,n);
            }
        } catch(Exception e){file.delete();call.reject("File unreadable or larger than 96 MB.");return;}
        JSObject data=new JSObject().put("path",Uri.fromFile(file).toString());
        MediaMetadataRetriever meta=new MediaMetadataRetriever();
        try {
            meta.setDataSource(file.getAbsolutePath());
            String duration=meta.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION);
            if(duration!=null && Long.parseLong(duration)>600000){
                call.reject("Select a song under ten minutes.");return;
            }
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
        } catch(Exception ignored){} finally {try{meta.release();}catch(Exception ignored){}}
        call.resolve(data);
    }
}
