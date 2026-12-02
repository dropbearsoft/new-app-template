using Microsoft.UI.Xaml;

namespace MyApp.WinUI;

/// <summary>Main window; owns the ViewModel's observer lifecycle.</summary>
public sealed partial class MainWindow : Window
{
    /// <summary>ViewModel bound via x:Bind in MainWindow.xaml.</summary>
    internal MainViewModel ViewModel { get; }

    /// <summary>Creates the window and starts receiving Rust state pushes.</summary>
    /// <param name="viewModel">Constructor-injected ViewModel (see App.OnLaunched).</param>
    internal MainWindow(MainViewModel viewModel)
    {
        ViewModel = viewModel;
        InitializeComponent();
        Title = ViewModel.WindowTitle;
        Closed += OnClosed;
        ViewModel.Start();
    }

    /// <summary>
    /// Clears the Rust observer (breaking the cross-FFI reference to the
    /// ViewModel) and releases the native engine.
    /// </summary>
    private void OnClosed(object sender, WindowEventArgs args)
    {
        Closed -= OnClosed;
        ViewModel.Dispose();
    }
}
