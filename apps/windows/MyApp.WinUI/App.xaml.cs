using AppCore;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;

namespace MyApp.WinUI;

/// <summary>Application entry point and composition root.</summary>
public partial class App : Application
{
    /// <summary>Keeps the main window alive for the app's lifetime.</summary>
    private Window? _window;

    /// <summary>Initializes XAML resources declared in App.xaml.</summary>
    public App()
    {
        InitializeComponent();
    }

    /// <summary>
    /// Composes the object graph (engine → ViewModel → window) via constructor
    /// injection and shows the main window.
    /// </summary>
    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        // Captured on the UI thread: the ViewModel marshals Rust callbacks here.
        var dispatcher = new DispatcherQueueUiDispatcher(DispatcherQueue.GetForCurrentThread());
        // Empty in Release builds (see AppConfig).
        var viewModel = new MainViewModel(
            new AppEngine(AppConfig.DemoUserId), AppConfig.DemoUserId, dispatcher, new ResourceLocalizer());
        _window = new MainWindow(viewModel);
        _window.Activate();
    }
}
