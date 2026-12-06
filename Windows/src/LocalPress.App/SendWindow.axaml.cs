// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using Avalonia.Controls;
using Avalonia.Interactivity;

namespace LocalPress.App;

public partial class SendWindow : Window
{
    public SendWindow() => InitializeComponent();
    void Cancel(object? sender, RoutedEventArgs e) => Close(false);
    void Confirm(object? sender, RoutedEventArgs e) => Close(true);
}
