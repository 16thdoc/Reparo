using System;
using System.Windows;
using System.Windows.Media;

namespace Reparo.Desktop;

// Map ink stays crisp at any system DPI. Use a fixed seed so the grain doesn't flicker.
public sealed class Chart : FrameworkElement
{
    protected override void OnRender(DrawingContext dc)
    {
        double w = ActualWidth, h = ActualHeight;
        var rand = new Random(1717);
        var ink = new SolidColorBrush(Color.FromRgb(97,53,31));
        var paper = new SolidColorBrush(Color.FromRgb(253,235,196));
        var pen = new Pen(ink, 1);
        var hair = new Pen(ink, .55);
        dc.DrawRectangle(new LinearGradientBrush(Color.FromRgb(255,246,219), Color.FromRgb(216,183,124), 13),null,new Rect(0,0,w,h));
        dc.PushOpacity(.12);
        for (int i=0; i < w*h/10; ++i)
            dc.DrawEllipse(i%2==0 ? ink : paper,null,new Point(rand.NextDouble()*w, rand.NextDouble()*h),rand.NextDouble(),.44);
        dc.Pop();
        dc.PushTransform(new TranslateTransform(w-490,0));
        dc.PushTransform(new RotateTransform(-14,130,52));
        dc.PushOpacity(.28);
        foreach (var (x,y,wide,high) in new[] {(-75,-45,176,80), (110,-74,84,110), (260,-47,137,91),
                    (-12,68,140,100),(135,68,92,85),(240,85,113,60),(365,50,167,100) })
        {
            dc.DrawRectangle(null,pen,new Rect(x,y,wide,high));
            dc.DrawRectangle(null,hair,new Rect(x+4,y+4,wide-8,high-8));
            for (int j=12; j<wide-16; j+=27)
            {
                dc.DrawRectangle(null,hair,new Rect(x+j,y+5,22,24));
                dc.DrawRectangle(null,hair,new Rect(x+j+4,y+high-10,10,10));
                dc.DrawLine(hair,new Point(x+j,y+31),new Point(x+j+4,y+35));
            }
        }
        for(int i=0;i<24;i++) dc.DrawLine(hair,new Point(202+i*2,1),new Point(202+i*2,28));
        foreach (var point in new[] { new Point(0,36), new Point(253,55),new Point(364,34) })
            foreach (var radius in new[] {18,21,26}) dc.DrawEllipse(paper,pen,point,radius,radius);
        dc.Pop();
        dc.Pop();
        dc.PushOpacity(.72);
        for(int i=0;i<16;i++)
        {
            var x=i*25-68;
            double y = 70 + 24*Math.Sin(x/57d) + (i%2==0 ? 6 : -6);
            dc.PushTransform(new RotateTransform(23*Math.Cos(x/57d)+(i%2==0?7:-7),x,y));
            dc.DrawEllipse(ink,null,new Point(x,y),4.9,2.55);
            dc.DrawRoundedRectangle(ink,null,new Rect(x-9,y-2.1,3.5,4.2),.7,.7);
            dc.Pop();
        }
        dc.Pop();
        dc.Pop();
        dc.PushTransform(new TranslateTransform(w-89,h/2));
        dc.PushOpacity(.82);
        foreach (int r in new[] { 32,37,39,48 }) dc.DrawEllipse(null,hair,new Point(),r,r);
        for (int i=0;i<64;i++)
        {
            dc.PushTransform(new RotateTransform(i*360d/64));
            dc.DrawLine(hair,new Point(0,39),new Point(0,i%4==0 ? 47 : 42));
            dc.Pop();
        }
        for (int i=0;i<8;i++)
        {
            dc.PushTransform(new RotateTransform(i*45));
            double r = i%2==0 ? 57 : 31;
            foreach(int side in new[] {1,-1})
            {
                var shape = new StreamGeometry();
                using(var g = shape.Open())
                {
                    g.BeginFigure(new Point(0,-r), true,true);
                    g.LineTo(new Point(side*7,-7),true,false);
                    g.LineTo(new Point(),true,false);
                }
                dc.DrawGeometry(side==1 ? ink : paper,hair,shape);
            }
            dc.Pop();
        }
        dc.DrawEllipse(paper, pen, new Point(), 5,5);
        dc.DrawEllipse(ink, null, new Point(), 2,2);
        dc.Pop();
        dc.Pop();
        foreach (int y in new[] {4,(int)h-5}) dc.DrawLine(hair,new Point(0,y),new Point(w,y));
    }
}
