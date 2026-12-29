using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;

namespace Reparo.Desktop;

internal enum SealState { Ready, Available, Checking, Updating, Reboot, Attention, Unknown }

// Acknowledging the tray affects this run's badge only. Results and the last
// scan still belong to the dashboard, including any outstanding reboot.
internal sealed class TrayStatus
{
    internal bool NeedsReview {get;private set;}
    internal bool ShowAlert {get;private set;}
    internal void Record(bool needsReview)=>ShowAlert=NeedsReview=needsReview;
    internal void Clear()=>ShowAlert=false;

    internal (SealState State,string Text) Describe(Scan? scan,bool updating=false,bool checking=false,
        bool catchUp=false,string timing="")
    {
        var state=Seal.State(scan,updating || catchUp,checking,ShowAlert);
        string prefix=catchUp?"Catch Up · ":state switch {
            SealState.Updating=>"Updating · ",SealState.Checking=>"Checking · ",
            SealState.Attention=>"Review results · ",_=>""
        };
        var text=(timing.Length==0?"":timing+"\n")+prefix+(scan?.Tooltip??"Reparo · Updates and reboot unknown");
        return (state,text[..Math.Min(127,text.Length)]);
    }
}

internal static class Seal
{
    [DllImport("user32.dll")]
    private static extern bool DestroyIcon(IntPtr handle);

    internal static SealState State(Scan? scan, bool updating,bool checking,bool failed)
    {
        if (updating) return SealState.Updating;
        if (checking) return SealState.Checking;
        if (failed) return SealState.Attention;
        if (scan?.Reboot==true) return SealState.Reboot;
        if (scan==null) return SealState.Unknown;
        if (scan.Eligible>0 || scan.Windows>0) return SealState.Available;
        return scan.Issues.Length>0 ? SealState.Unknown : SealState.Ready;
    }

    internal static Icon Draw(SealState state, int frame=0,int size=32)
    {
        using var surface=new Bitmap(size,size);
        using var g=Graphics.FromImage(surface);
        g.SmoothingMode=SmoothingMode.AntiAlias;
        g.ScaleTransform(size/32f,size/32f);
        using var edge=new Pen(Color.FromArgb(245,211,143),1);
        using var gleam=new SolidBrush(Color.FromArgb(255,248,207));
        using var mark=new SolidBrush(state==SealState.Available ? Color.FromArgb(77,34,11) : gleam.Color);
        var (light,dark)=state switch {
            SealState.Available=>(0xFFDC68,0xCB7F12),
            SealState.Reboot=>(0xEE8832,0xAB390F),
            SealState.Attention=>(0xED2331,0x88051E),
            SealState.Unknown=>(0x80645B,0x463238),
            _=>(0xA52F40,0x590F25)
        };
        using var fill=new LinearGradientBrush(new Rectangle(0,0,32,32),Color.FromArgb(light|(-1<<24)),Color.FromArgb(dark|(-1<<24)),55);
        using var wax=new GraphicsPath();
        wax.AddClosedCurve(new PointF[]{ new(3,9),new(9,4),new(17,1),new(22,3),new(28,5),new(29,10),new(31,16),
            new(29,21),new(27,27),new(21,29),new(15,31),new(9,29),new(4,26),new(3,21),new(1,16) },.5f);
        g.FillPath(fill,wax);
        g.DrawPath(edge,wax);
        if (size>=24) g.DrawEllipse(edge,4,4,24,24);
        using var bold=new Pen(gleam,3.4f) { StartCap=LineCap.Round,EndCap=LineCap.Round };
        if (state==SealState.Reboot)
        {
            g.DrawArc(bold,8.5f,8.5f,15,15,-25,277);
            g.FillPolygon(gleam,new PointF[]{new(13,3),new(21,9),new(12,13)});
        }
        else if (state==SealState.Updating)
        {
            g.DrawLines(bold,new PointF[]{new(16,5),new(12,12),new(20,16),new(12,19),new(17,27)});
            g.FillRectangle(fill,8,4,15,frame%9*3);
            g.DrawLine(edge,11,5+frame%9*2,20,5+frame%9*2);
        }
        else
        {
            using var family=new FontFamily("Georgia");
            using var letter=new GraphicsPath();
            letter.AddString(state switch {SealState.Attention=>"!",SealState.Unknown=>"?",_=>"R"},family,
                (int)FontStyle.Bold,24,new PointF(),StringFormat.GenericTypographic);
            var bounds=letter.GetBounds();
            using var move=new Matrix();
            move.Translate(16-bounds.X-bounds.Width/2,16-bounds.Y-bounds.Height/2);
            letter.Transform(move);
            g.FillPath(mark,letter);
            if (state==SealState.Checking)
            {
                float x=5+(frame%10)*2.4f;
                float y=9+Math.Abs(5-frame%10);
                g.FillPolygon(gleam,new PointF[]{new(x,y-6),new(x+2,y-2),new(x+6,y),new(x+2,y+2),
                    new(x,y+6),new(x-2,y+2),new(x-6,y),new(x-2,y-2)});
            }
        }
        var handle=surface.GetHicon();
        try { using var borrowed=Icon.FromHandle(handle); return (Icon)borrowed.Clone(); }
        finally { DestroyIcon(handle); }
    }
}
