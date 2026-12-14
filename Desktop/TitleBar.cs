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
        const int height=37;
        var parchment=Ink(255,238,202);
        var gilt=Ink(199,157,87);
        var body=(UIElement)window.Content;
        window.Content=null;
        var frame=new DockPanel();
        var ribbon=new DockPanel {Height=height,Background=new LinearGradientBrush(
            Color.FromRgb(71,12,29),Color.FromRgb(117,30,44),0)};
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
        Button Control(string name,string glyph,Action action)
        {
            var button=new Button {Style=null,Content=glyph,ToolTip=name,FontFamily=new FontFamily("Segoe MDL2 Assets"),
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
        Control("Minimize","\uE921",()=>SystemCommands.MinimizeWindow(window));
        var maximize=Control("Maximize","\uE922",()=>{
            if (window.WindowState==WindowState.Maximized) SystemCommands.RestoreWindow(window);
            else SystemCommands.MaximizeWindow(window);
        });
        Control("Close","\uE8BB",window.Close);
        window.StateChanged+=(_,_)=>{
            bool full=window.WindowState==WindowState.Maximized;
            frame.Margin=full?SystemParameters.WindowResizeBorderThickness:new Thickness(0);
            maximize.Content=full?"\uE923":"\uE922";
            maximize.ToolTip=full?"Restore":"Maximize";
            AutomationProperties.SetName(maximize,(string)maximize.ToolTip);
        };
        var ornament=new Path {Data=Geometry.Parse("M0,9 L12,9 17,4 22,9 17,14 12,9 M22,9 L34,9 M0,6 Q8,2 11,7 M23,11 Q27,16 34,12"),
            Stroke=gilt,StrokeThickness=1,Width=35,Height=18,VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(16,0,10,0)};
        ribbon.Children.Add(ornament);
        ribbon.Children.Add(new TextBlock {Text=window.Title,FontFamily=new FontFamily("Georgia"),FontSize=15,
            Foreground=parchment,VerticalAlignment=VerticalAlignment.Center,TextTrimming=TextTrimming.CharacterEllipsis});
        return window;
    }
}
