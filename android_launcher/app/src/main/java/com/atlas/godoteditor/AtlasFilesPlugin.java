package com.atlas.godoteditor;
import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import java.io.*;
import java.util.*;
import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.*;
public final class AtlasFilesPlugin extends GodotPlugin {
 private static final int OPEN=7101, SAVE=7102;
 private volatile boolean pending=false;
 private File output;
 private static final long IMPORT_LIMIT=64L*1024*1024;
 public AtlasFilesPlugin(Godot godot) { super(godot); }
 @Override public String getPluginName() { return "AtlasFiles"; }
 @Override public Set<SignalInfo> getPluginSignals() { return Collections.singleton(new SignalInfo("document_result",String.class,String.class,Boolean.class,String.class)); }
 @UsedByGodot public boolean openDocument() {
  Activity a=getActivity();if(a==null || pending)return false;pending=true;
  a.runOnUiThread(()->{try {Intent i=new Intent(Intent.ACTION_OPEN_DOCUMENT);i.setType("*/*");i.addCategory(Intent.CATEGORY_OPENABLE);a.startActivityForResult(i,OPEN);}catch(Exception e){pending=false;emitSignal("document_result","open","",false,"Không mở được trình chọn tệp");}});return true;
 }
 @UsedByGodot public boolean saveDocument(String path,String name,String mime) {
  Activity a=getActivity();if(a==null || pending)return false;
  try {File f=new File(path).getCanonicalFile();if(!f.isFile() || !f.getPath().startsWith(a.getFilesDir().getCanonicalPath()+File.separator))return false;output=f;}catch(IOException e){return false;}
  pending=true;a.runOnUiThread(()->{try {Intent i=new Intent(Intent.ACTION_CREATE_DOCUMENT);i.setType(mime);i.addCategory(Intent.CATEGORY_OPENABLE);i.putExtra(Intent.EXTRA_TITLE,name);a.startActivityForResult(i,SAVE);}catch(Exception e){pending=false;emitSignal("document_result","save","",false,"Không mở được nơi lưu");}});return true;
 }
 @Override public void onMainActivityResult(int request,int result,Intent data) {
  if(request!=OPEN && request!=SAVE)return;
  Activity a=getActivity();if(a==null)return;
  if(result!=Activity.RESULT_OK || data==null || data.getData()==null){pending=false;emitSignal("document_result","cancel","",false,"");return;}
  Uri uri=data.getData();new Thread(()->{File imported=null;try {
   if(request==OPEN){imported=new File(a.getFilesDir(),"atlas-import.atlasmap");try(InputStream in=a.getContentResolver().openInputStream(uri);OutputStream out=new FileOutputStream(imported)){copy(in,out,IMPORT_LIMIT);}emitSignal("document_result","open",imported.getAbsolutePath(),true,"");}
   else {try(InputStream in=new FileInputStream(output);OutputStream out=a.getContentResolver().openOutputStream(uri,"wt")){copy(in,out,Long.MAX_VALUE);}emitSignal("document_result","save","",true,"");}
  }catch(Exception e){if(imported!=null)imported.delete();emitSignal("document_result",request==OPEN?"open":"save","",false,"Không đọc/ghi được tệp");}finally{pending=false;}},"AtlasDocuments").start();
 }
 private static void copy(InputStream in,OutputStream out,long limit)throws IOException {if(in==null || out==null)throw new IOException();byte[] b=new byte[16384];long count=0;int n;while((n=in.read(b))!=-1){count+=n;if(count>limit)throw new IOException("Too large");out.write(b,0,n);}out.flush();}
}
