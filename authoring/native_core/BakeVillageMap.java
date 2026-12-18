package com.atlas.cliffeditor;
import java.nio.file.*;
import java.util.*;
import java.util.zip.*;
import java.io.*;
import java.awt.image.BufferedImage;
import javax.imageio.ImageIO;
import org.json.*;

/** Headless adapter: reuses source textures embedded in the shipped native sample bundle. */
public final class BakeVillageMap {
 public static void main(String[] args) throws Exception {
  Path source=Paths.get(args[0]),base=Paths.get(args[1]),output=Paths.get(args[2]);
  Core.State state=MapIO.decode(Files.readString(source),null);
  Map<String,byte[]> assets=new LinkedHashMap<>();int[] land=new int[1024*512];
  try(ZipFile z=new ZipFile(base.toFile())) {
   for(String name:GodotExport.ASSETS)try(InputStream in=z.getInputStream(z.getEntry("terrain_map/"+name))){assets.put(name,in.readAllBytes());}
   JSONObject m;
   try(InputStream in=z.getInputStream(z.getEntry("terrain_map/manifest.json"))){m=new JSONObject(new String(in.readAllBytes(),"UTF-8"));}
   JSONObject t=m.getJSONObject("textures").getJSONObject("tops");
   byte[] raw;try(InputStream in=z.getInputStream(z.getEntry("terrain_map/"+t.getString("path")))){raw=in.readAllBytes();}
   int stride=t.getInt("width");
   for(int y=0;y<512;y++)for(int x=0;x<1024;x++){
    int i=(y*stride+x)*4;land[y*1024+x]=((raw[i+3]&255)<<24)|((raw[i]&255)<<16)|((raw[i+1]&255)<<8)|(raw[i+2]&255);
   }
  }
  BufferedImage grass=ImageIO.read(new ByteArrayInputStream(assets.get("grass-source-atlas.png")));
  int[] soil=grass.getRGB(256,0,128,128,null,0,128);
  BufferedImage water=ImageIO.read(new ByteArrayInputStream(assets.get("water-packed.png")));
  int[] waves=water.getRGB(0,0,768,1152,null,0,768);
  Files.write(output,GodotExport.encode(state,land,soil,waves,assets));
  System.out.println("Baked native terrain "+state.w+"x"+state.h+" -> "+output);
 }
}
