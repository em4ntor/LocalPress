// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using System.Collections.Specialized;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Media;
using LocalPress.Core;

namespace LocalPress.App;

/// Draws a recording's peaks with the chosen ranges and the playhead. Dragging adds a range; clicking plays from there.
public sealed class WaveformView : Control
{
    public static readonly StyledProperty<Waveform?> WaveformProperty = AvaloniaProperty.Register<WaveformView, Waveform?>(nameof(Waveform));
    public static readonly StyledProperty<IEnumerable<RangeItem>?> RangesProperty = AvaloniaProperty.Register<WaveformView, IEnumerable<RangeItem>?>(nameof(Ranges));
    public static readonly StyledProperty<double> PositionProperty = AvaloniaProperty.Register<WaveformView, double>(nameof(Position));
    public static readonly StyledProperty<bool> ShowPositionProperty = AvaloniaProperty.Register<WaveformView, bool>(nameof(ShowPosition));

    public Waveform? Waveform { get => GetValue(WaveformProperty); set => SetValue(WaveformProperty, value); }
    public IEnumerable<RangeItem>? Ranges { get => GetValue(RangesProperty); set => SetValue(RangesProperty, value); }
    public double Position { get => GetValue(PositionProperty); set => SetValue(PositionProperty, value); }
    public bool ShowPosition { get => GetValue(ShowPositionProperty); set => SetValue(ShowPositionProperty, value); }

    /// Seconds where a drag started, and where it is now.
    double? dragStart;
    double dragEnd;
    public event Action<double, double>? RangeDrawn;
    public event Action<double>? Clicked;

    static WaveformView()
    {
        AffectsRender<WaveformView>(WaveformProperty, RangesProperty, PositionProperty, ShowPositionProperty);
        RangesProperty.Changed.AddClassHandler<WaveformView>((view, e) =>
        {
            if (e.OldValue is INotifyCollectionChanged old) old.CollectionChanged -= view.RangesChanged;
            if (e.NewValue is INotifyCollectionChanged now) now.CollectionChanged += view.RangesChanged;
        });
    }

    public WaveformView()
    {
        ClipToBounds = true;
        Cursor = new Cursor(StandardCursorType.Ibeam);
    }

    void RangesChanged(object? sender, NotifyCollectionChangedEventArgs e) => InvalidateVisual();

    double Seconds(Point point) => Waveform is { } w ? Math.Clamp(point.X / Math.Max(1, Bounds.Width), 0, 1) * w.Duration : 0;
    double X(double seconds) => Waveform is { Duration: > 0 } w ? seconds / w.Duration * Bounds.Width : 0;

    protected override void OnPointerPressed(PointerPressedEventArgs e)
    {
        base.OnPointerPressed(e);
        if (Waveform is null || !e.GetCurrentPoint(this).Properties.IsLeftButtonPressed) return;
        dragStart = dragEnd = Seconds(e.GetPosition(this));
        e.Pointer.Capture(this);
        InvalidateVisual();
    }

    protected override void OnPointerMoved(PointerEventArgs e)
    {
        base.OnPointerMoved(e);
        if (dragStart is null) return;
        dragEnd = Seconds(e.GetPosition(this));
        InvalidateVisual();
    }

    protected override void OnPointerReleased(PointerReleasedEventArgs e)
    {
        base.OnPointerReleased(e);
        if (dragStart is not { } start) return;
        dragStart = null;
        e.Pointer.Capture(null);
        if (Math.Abs(X(dragEnd) - X(start)) < 4) Clicked?.Invoke(start);
        else RangeDrawn?.Invoke(start, dragEnd);
        InvalidateVisual();
    }

    public override void Render(DrawingContext context)
    {
        var bounds = Bounds;
        var accent = Application.Current?.FindResource("BrandBrush") as IBrush ?? Brushes.SlateBlue;
        var muted = (Application.Current?.TryGetResource("SecondaryTextBrush", Application.Current.ActualThemeVariant, out var m) == true ? m as IBrush : null) ?? Brushes.Gray;
        context.FillRectangle(Brushes.Transparent, new Rect(bounds.Size));
        if (Waveform is not { Peaks.Length: > 0 } waveform) return;

        // Ranges behind the peaks.
        var fill = new SolidColorBrush(Color.FromArgb(70, 0x5C, 0x4D, 0xDB));
        foreach (var range in Ranges ?? [])
            context.FillRectangle(fill, new Rect(X(range.Range.Start), 0, Math.Max(1, X(range.Range.End) - X(range.Range.Start)), bounds.Height));
        if (dragStart is { } start)
        {
            var (a, b) = (Math.Min(start, dragEnd), Math.Max(start, dragEnd));
            context.FillRectangle(new SolidColorBrush(Color.FromArgb(110, 0x33, 0x9E, 0xB3)), new Rect(X(a), 0, Math.Max(1, X(b) - X(a)), bounds.Height));
        }

        var mid = bounds.Height / 2;
        var count = waveform.Peaks.Length;
        var step = bounds.Width / count;
        var bar = Math.Max(1, step * 0.7);
        var ranges = (Ranges ?? []).Select(r => r.Range).ToList();
        for (var i = 0; i < count; i++)
        {
            var height = Math.Max(1.5, waveform.Peaks[i] * (bounds.Height - 8));
            var x = i * step;
            var seconds = (i + 0.5) / count * waveform.Duration;
            var inside = ranges.Count == 0 || ranges.Any(r => seconds >= r.Start && seconds <= r.End);
            context.FillRectangle(inside ? accent : muted, new Rect(x, mid - height / 2, bar, height));
        }

        foreach (var range in ranges)
        {
            var pen = new Pen(accent, 2);
            context.DrawLine(pen, new Point(X(range.Start), 0), new Point(X(range.Start), bounds.Height));
            context.DrawLine(pen, new Point(X(range.End), 0), new Point(X(range.End), bounds.Height));
        }
        if (ShowPosition)
            context.DrawLine(new Pen(Brushes.OrangeRed, 1.5), new Point(X(Position), 0), new Point(X(Position), bounds.Height));
    }
}
