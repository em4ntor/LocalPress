// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using Avalonia.Data.Converters;
using LocalPress.Core;

namespace LocalPress.App;

public static class Converters
{
    public static readonly IValueConverter SortName = new FuncValueConverter<TrackSort, string>(s => s.Name());
    public static readonly IValueConverter AfterName = new FuncValueConverter<AfterConversion, string>(a => a.Name());
    public static readonly IValueConverter KindName = new FuncValueConverter<ReleaseKind, string>(k => k.Name());
    public static readonly IValueConverter Strike = new FuncValueConverter<bool, Avalonia.Media.TextDecorationCollection?>(on => on ? Avalonia.Media.TextDecorations.Strikethrough : null);
    public static readonly IValueConverter PatternName = new FuncValueConverter<FilenamePattern, string>(p => p.Name());
}
