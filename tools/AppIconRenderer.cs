using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
public static class AppIconRenderer {
  static GraphicsPath Diamond(float cx, float cy, float r) {
    var p = new GraphicsPath();
    p.AddPolygon(new PointF[]{new PointF(cx,cy-r),new PointF(cx+r*.24f,cy-r*.24f),new PointF(cx+r,cy),new PointF(cx+r*.24f,cy+r*.24f),new PointF(cx,cy+r),new PointF(cx-r*.24f,cy+r*.24f),new PointF(cx-r,cy),new PointF(cx-r*.24f,cy-r*.24f)});
    return p;
  }
  public static void Save(string path, int size) {
    using(var bmp = new Bitmap(size,size,PixelFormat.Format32bppArgb))
    using(var g = Graphics.FromImage(bmp)) {
      g.SmoothingMode=SmoothingMode.AntiAlias; g.InterpolationMode=InterpolationMode.HighQualityBicubic; g.PixelOffsetMode=PixelOffsetMode.HighQuality;
      g.ScaleTransform(size/1024f,size/1024f);
      using(var bg = new LinearGradientBrush(new Rectangle(0,0,1024,1024),Color.FromArgb(255,16,43,64),Color.FromArgb(255,6,17,29),48f)) g.FillRectangle(bg,0,0,1024,1024);
      using(var glow = new GraphicsPath()) { glow.AddEllipse(70,48,884,884); using(var halo=new PathGradientBrush(glow)) { halo.CenterColor=Color.FromArgb(75,27,143,128); halo.SurroundColors=new[]{Color.FromArgb(0,7,21,34)}; g.FillPath(halo,glow); } }
      for(int i=0;i<3;i++){ float r=235+i*67.5f; using(var pen=new Pen(Color.FromArgb(43-i*4,130,235,216), i==0?3f:2.4f)) g.DrawEllipse(pen,512-r,512-r,2*r,2*r); }
      using(var corePath=new GraphicsPath()) { corePath.AddEllipse(338,338,348,348); using(var core=new PathGradientBrush(corePath)){ core.CenterColor=Color.FromArgb(255,164,255,231); core.SurroundColors=new[]{Color.FromArgb(255,25,122,131)}; g.FillPath(core,corePath); } }
      using(var brush=new SolidBrush(Color.FromArgb(255,6,32,42))) using(var shape=Diamond(512,512,175)) g.FillPath(brush,shape);
      using(var brush=new SolidBrush(Color.FromArgb(255,168,255,235))) using(var shape=Diamond(696,364,78)) g.FillPath(brush,shape);
      using(var brush=new SolidBrush(Color.FromArgb(255,119,232,210))) using(var shape=Diamond(336,649,61)) g.FillPath(brush,shape);
      using(var brush=new SolidBrush(Color.FromArgb(255,180,255,237))) g.FillEllipse(765,611,20,20);
      using(var brush=new SolidBrush(Color.FromArgb(255,131,238,217))) g.FillEllipse(263,358,14,14);
      bmp.Save(path,ImageFormat.Png);
    }
  }
}
