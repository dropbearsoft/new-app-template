using System;
using System.Globalization;
using System.Threading.Tasks;
using AppCore;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;

namespace MyApp.WinUI;

/// <summary>
/// MVVM bridge between the Rust <see cref="IAppEngine"/> and the WinUI view.
/// </summary>
/// <remarks>
/// <c>internal</c> because uniffi-bindgen-cs emits <c>internal</c> types and
/// this class implements the generated <see cref="StateObserver"/>.
/// Record properties are PascalCase in uniffi-bindgen-cs v0.12
/// (<c>snapshot.TickCount</c>, <c>snapshot.Status</c>, ...).
/// Depends only on <see cref="IUiDispatcher"/> and <see cref="ILocalizer"/>,
/// not on WinUI, so it is unit-tested cross-platform in MyApp.WinUI.Tests.
/// </remarks>
internal sealed partial class MainViewModel : ObservableObject, StateObserver, IDisposable
{
    private readonly IAppEngine _engine;
    private readonly IUiDispatcher _dispatcher;
    private readonly ILocalizer _localizer;
    private bool _disposed;

    /// <summary>Creates the ViewModel.</summary>
    /// <param name="engine">Rust engine (or a fake implementing the generated interface).</param>
    /// <param name="userId">Shown until the engine's first snapshot arrives.</param>
    /// <param name="dispatcher">UI-thread queue; Rust callbacks are marshalled onto it.</param>
    /// <param name="localizer">Source of all user-facing text.</param>
    public MainViewModel(IAppEngine engine, string userId, IUiDispatcher dispatcher, ILocalizer localizer)
    {
        _engine = engine;
        _dispatcher = dispatcher;
        _localizer = localizer;
        UserId = userId;
        Status = SessionStatus.Idle;
    }

    /// <summary>User the session belongs to.</summary>
    [ObservableProperty]
    public partial string UserId { get; set; }

    /// <summary>Typed lifecycle state from the Rust core.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(StatusText))]
    public partial SessionStatus Status { get; set; }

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
    public string ConnectionText =>
        _localizer.GetString(IsConnected ? ResourceKeys.ConnectionConnected : ResourceKeys.ConnectionDisconnected);

    /// <summary>Localized label for <see cref="Status"/>; the core sends codes, never copy.</summary>
    public string StatusText => _localizer.GetString(Status switch
    {
        SessionStatus.Connected => ResourceKeys.StatusConnected,
        SessionStatus.Disconnected => ResourceKeys.StatusDisconnected,
        _ => ResourceKeys.StatusIdle,
    });

    /// <summary>Localized window title.</summary>
    public string WindowTitle => _localizer.GetString(ResourceKeys.WindowTitle);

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
        _ = _dispatcher.TryEnqueue(() => Apply(snapshot));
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
        Status = snapshot.Status;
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
    /// Runs an engine call with busy/error bookkeeping. Typed core errors and
    /// unexpected internal errors both map to a generic localized message;
    /// details are diagnostics and are not shown or logged (may hold user data).
    /// </summary>
    private async Task RunAsync(Func<Task> action)
    {
        IsBusy = true;
        ErrorMessage = null;
        try
        {
            await action();
        }
        // UI boundary: any failure, typed or not, must become the generic
        // message rather than crash the app from an async command.
#pragma warning disable CA1031 // allow: catch-all is intentional here (see above)
        catch (Exception)
        {
            ErrorMessage = _localizer.GetString(ResourceKeys.GenericError);
        }
#pragma warning restore CA1031
        finally
        {
            IsBusy = false;
        }
    }
}
