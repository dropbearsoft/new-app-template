using System;
using System.Globalization;
using System.Threading.Tasks;
using AppCore;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using Microsoft.UI.Dispatching;

namespace MyApp.WinUI;

/// <summary>
/// MVVM bridge between the Rust <see cref="IAppEngine"/> and the WinUI view.
/// </summary>
/// <remarks>
/// <c>internal</c> because uniffi-bindgen-cs emits <c>internal</c> types and
/// this class implements the generated <see cref="StateObserver"/>.
/// Record properties are PascalCase in uniffi-bindgen-cs v0.12
/// (<c>snapshot.TickCount</c>, <c>snapshot.StatusMessage</c>, ...).
/// </remarks>
internal sealed partial class MainViewModel : ObservableObject, StateObserver, IDisposable
{
    private readonly IAppEngine _engine;
    private readonly DispatcherQueue _dispatcherQueue;
    private bool _disposed;

    /// <summary>Creates the ViewModel.</summary>
    /// <param name="engine">Rust engine (or a fake implementing the generated interface).</param>
    /// <param name="userId">Shown until the engine's first snapshot arrives.</param>
    /// <param name="dispatcherQueue">UI-thread queue; Rust callbacks are marshalled onto it.</param>
    public MainViewModel(IAppEngine engine, string userId, DispatcherQueue dispatcherQueue)
    {
        _engine = engine;
        _dispatcherQueue = dispatcherQueue;
        UserId = userId;
        StatusMessage = string.Empty;
    }

    /// <summary>User the session belongs to.</summary>
    [ObservableProperty]
    public partial string UserId { get; set; }

    /// <summary>Short status code from the Rust core.</summary>
    [ObservableProperty]
    public partial string StatusMessage { get; set; }

    /// <summary>Whether the heartbeat loop is running.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(ConnectionText))]
    [NotifyCanExecuteChangedFor(nameof(ConnectCommand), nameof(DisconnectCommand))]
    public partial bool IsConnected { get; set; }

    /// <summary>Heartbeats since the last connect.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(TickCountText))]
    public partial ulong TickCount { get; set; }

    /// <summary>True while connect/disconnect is in flight.</summary>
    [ObservableProperty]
    [NotifyCanExecuteChangedFor(nameof(ConnectCommand), nameof(DisconnectCommand))]
    public partial bool IsBusy { get; set; }

    /// <summary>Generic, user-safe error text for the last failed action, if any.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasError))]
    public partial string? ErrorMessage { get; set; }

    /// <summary>Text (not just color) describing the connection state.</summary>
    public string ConnectionText => IsConnected ? "Connected" : "Disconnected";

    /// <summary><see cref="TickCount"/> formatted for display.</summary>
    public string TickCountText => TickCount.ToString("N0", CultureInfo.CurrentCulture);

    /// <summary>Whether <see cref="ErrorMessage"/> should be shown.</summary>
    public bool HasError => ErrorMessage is not null;

    /// <summary>Registers for Rust state pushes; the engine pushes its current snapshot at once.</summary>
    public void Start() => _engine.SetObserver(this);

    /// <summary>
    /// Called by Rust on a Tokio worker thread. Marshals onto the UI thread;
    /// <see cref="DispatcherQueue"/> is FIFO, so snapshot order is preserved.
    /// </summary>
    public void OnStateChanged(SessionSnapshot snapshot)
    {
        // Intentionally ignored: TryEnqueue returns false only once the window's
        // queue has shut down, when there is no UI left to update.
        _ = _dispatcherQueue.TryEnqueue(() => Apply(snapshot));
    }

    /// <summary>
    /// Clears the observer (Rust holds a strong handle to this object) and
    /// frees the native engine, whose Drop aborts any heartbeat task.
    /// </summary>
    public void Dispose()
    {
        if (_disposed)
        {
            return;
        }
        _disposed = true;
        _engine.ClearObserver();
        (_engine as IDisposable)?.Dispose();
    }

    /// <summary>Copies a snapshot into bindable properties. UI thread only.</summary>
    private void Apply(SessionSnapshot snapshot)
    {
        UserId = snapshot.UserId;
        StatusMessage = snapshot.StatusMessage;
        IsConnected = snapshot.IsConnected;
        TickCount = snapshot.TickCount;
    }

    /// <summary>Connects; the resulting snapshot arrives via <see cref="OnStateChanged"/>.</summary>
    [RelayCommand(CanExecute = nameof(CanConnect))]
    private Task ConnectAsync() => RunAsync(() => _engine.Connect());

    /// <summary>Disconnects; the resulting snapshot arrives via <see cref="OnStateChanged"/>.</summary>
    [RelayCommand(CanExecute = nameof(CanDisconnect))]
    private Task DisconnectAsync() => RunAsync(() => _engine.Disconnect());

    /// <summary>Connect is allowed when idle and disconnected.</summary>
    private bool CanConnect() => !IsBusy && !IsConnected;

    /// <summary>Disconnect is allowed when idle and connected.</summary>
    private bool CanDisconnect() => !IsBusy && IsConnected;

    /// <summary>
    /// Runs an engine call with busy/error bookkeeping. Typed core errors map
    /// to a generic message; their details are diagnostics and are not shown or logged.
    /// </summary>
    private async Task RunAsync(Func<Task> action)
    {
        IsBusy = true;
        ErrorMessage = null;
        try
        {
            await action();
        }
        catch (CoreException)
        {
            ErrorMessage = "Something went wrong. Please try again.";
        }
        finally
        {
            IsBusy = false;
        }
    }
}
