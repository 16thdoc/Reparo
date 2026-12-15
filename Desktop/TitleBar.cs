using System;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Shell;
using System.Windows.Shapes;

namespace Reparo.Desktop;

internal static class TitleBar
{
    private static SolidColorBrush Ink(byte r,byte g,byte b)=>new(Color.FromRgb(r,g,b));
    internal static Window StyleWindow(Window window)
    {
        // Leave high contrast caption settings to Windows.
        if (SystemParameters.HighContrast) return window;
        const int height=46;
        window.WindowStyle=WindowStyle.None;
        var parchment=Ink(255,238,202);
        var gilt=Ink(199,157,87);
        var body=(UIElement)window.Content;
        window.Content=null;
        var frame=new DockPanel();
        var ribbon=new DockPanel {Height=height,Background=new LinearGradientBrush(
            Color.FromRgb(59,12,27),Color.FromRgb(111,30,48),90)};
        var caption=new Border {Child=ribbon, BorderBrush=gilt,BorderThickness=new Thickness(0,0,0,2)};
        DockPanel.SetDock(caption,Dock.Top);
        frame.Children.Add(caption);
        frame.Children.Add(body);
        window.Content=frame;
        window.Height+=height+2;
        window.MinHeight+=height+2;
        WindowChrome.SetWindowChrome(window,new WindowChrome {
            CaptionHeight=height,ResizeBorderThickness=new Thickness(5),GlassFrameThickness=new Thickness(0),
            CornerRadius=new CornerRadius(0),UseAeroCaptionButtons=false
        });
        var cluster=new StackPanel {Orientation=Orientation.Horizontal};
        DockPanel.SetDock(cluster,Dock.Right);
        ribbon.Children.Add(cluster);
        Path Mark(string lines)=>new Path { Data=Geometry.Parse(lines),Stroke=parchment,StrokeThickness=1.35,
            Width=16,Height=16,StrokeLineJoin=PenLineJoin.Round,StrokeEndLineCap=PenLineCap.Round,
            StrokeStartLineCap=PenLineCap.Round };
        const string square="M2,2 H14 V14 H2 Z";
        Button Control(string name,string glyph,Action action)
        {
            var button=new Button {Style=null,Content=Mark(glyph),ToolTip=name,FontFamily=new FontFamily("Segoe MDL2 Assets"),
                Width=46,FontSize=12,Foreground=parchment,Background=Brushes.Transparent,
                BorderThickness=new Thickness(0),Padding=new Thickness(0),Focusable=true};
            var template=new ControlTemplate(typeof(Button));
            var box=new FrameworkElementFactory(typeof(Border));
            box.SetValue(Border.BackgroundProperty,new TemplateBindingExtension(System.Windows.Controls.Control.BackgroundProperty));
            var text=new FrameworkElementFactory(typeof(ContentPresenter));
            text.SetValue(FrameworkElement.HorizontalAlignmentProperty,HorizontalAlignment.Center);
            text.SetValue(FrameworkElement.VerticalAlignmentProperty,VerticalAlignment.Center);
            box.AppendChild(text);
            template.VisualTree=box;
            button.Template=template;
            AutomationProperties.SetName(button,name);
            WindowChrome.SetIsHitTestVisibleInChrome(button,true);
            button.MouseEnter+=(_,_)=>button.Background=name=="Close"?Ink(161,44,44):Ink(140,62,65);
            button.MouseLeave+=(_,_)=>button.Background=Brushes.Transparent;
            button.Click+=(_,_)=>action();
            cluster.Children.Add(button);
            return button;
        }
        Control("Minimize","M2,11 H14",()=>SystemCommands.MinimizeWindow(window));
        var maximize=Control("Maximize",square,()=>{
            if (window.WindowState==WindowState.Maximized) SystemCommands.RestoreWindow(window);
            else SystemCommands.MaximizeWindow(window);
        });
        Control("Close","M2,2 L14,14 M14,2 L2,14",window.Close);
        window.StateChanged+=(_,_)=>{
            bool full=window.WindowState==WindowState.Maximized;
            frame.Margin=full?SystemParameters.WindowResizeBorderThickness:new Thickness(0);
            maximize.Content=Mark(full?"M1,5 H11 V15 H1 Z M5,4 V1 H15 V11 H12":square);
            maximize.ToolTip=full?"Restore":"Maximize";
            AutomationProperties.SetName(maximize,(string)maximize.ToolTip);
        };
        var seal=new Image {Width=33,Height=33,Margin=new Thickness(14,0,10,0),Source=
            new System.Windows.Media.Imaging.BitmapImage(new Uri("pack://application:,,,/Reparo.Desktop;component/Artwork/Reparo.png"))};
        RenderOptions.SetBitmapScalingMode(seal,BitmapScalingMode.HighQuality);
        ribbon.Children.Add(seal);
        ribbon.Children.Add(new TextBlock {Text=window.Title,FontFamily=new FontFamily("Georgia"),FontSize=17,
            FontStyle=FontStyles.Italic,Foreground=parchment,VerticalAlignment=VerticalAlignment.Center,
            TextTrimming=TextTrimming.CharacterEllipsis,MaxWidth=390});
        var rule=new Grid {Margin=new Thickness(21,0,14,0)};
        rule.Children.Add(new Border {Height=1,Background=gilt,Opacity=.64});
        var flourish=new Path {Data=Geometry.Parse("M0,10 C18,11 22,0 33,7 C39,12 29,16 30,10 Q28,17 19,13 M36,10 L46,2 56,10 46,18 Z M41,10 L46,6 51,10 46,14 Z M56,10 C67,20 73,9 92,10 M62,10 C63,4 55,8 59,12 Q68,20 78,9"),
            Stroke=gilt,Fill=Ink(85,19,35),StrokeThickness=1.2,Width=93,Height=20,VerticalAlignment=VerticalAlignment.Center};
        rule.Children.Add(flourish);
        ribbon.Children.Add(rule);
        return window;
    }
}
