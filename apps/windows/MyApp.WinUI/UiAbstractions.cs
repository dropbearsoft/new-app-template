using System;

namespace MyApp.WinUI;

/// <summary>
/// Marshals work onto the UI thread. Abstracted from WinUI's
/// <c>DispatcherQueue</c> so <see cref="MainViewModel"/> is testable off Windows.
/// </summary>
internal interface IUiDispatcher
{
    /// <summary>Queues <paramref name="action"/> on the UI thread, in FIFO order.</summary>
    /// <returns><c>false</c> once the UI thread's queue has shut down.</returns>
    bool TryEnqueue(Action action);
}

/// <summary>Looks up localized UI strings by resource key.</summary>
internal interface ILocalizer
{
    /// <summary>Returns the localized string for <paramref name="key"/> (see <see cref="ResourceKeys"/>).</summary>
    string GetString(string key);
}

/// <summary>Resource keys used from code (keys used by XAML x:Uid live only in Resources.resw).</summary>
internal static class ResourceKeys
{
    /// <summary>Window title.</summary>
    public const string WindowTitle = "WindowTitle";
    /// <summary>Label for <c>SessionStatus.Idle</c>.</summary>
    public const string StatusIdle = "StatusIdle";
    /// <summary>Label for <c>SessionStatus.Connected</c>.</summary>
    public const string StatusConnected = "StatusConnected";
    /// <summary>Label for <c>SessionStatus.Disconnected</c>.</summary>
    public const string StatusDisconnected = "StatusDisconnected";
    /// <summary>Headline when the heartbeat is running.</summary>
    public const string ConnectionConnected = "ConnectionConnected";
    /// <summary>Headline when the heartbeat is stopped.</summary>
    public const string ConnectionDisconnected = "ConnectionDisconnected";
    /// <summary>Safe, generic text for any failed action.</summary>
    public const string GenericError = "GenericError";
}

/// <summary>Build-time configuration read by the composition root.</summary>
internal static class AppConfig
{
    /// <summary>
    /// Placeholder identity until real authentication exists. Debug-only:
    /// Release builds get an empty id, which the Rust core rejects with
    /// <c>CoreException.InvalidInput</c>. <c>AppConfigTests</c> asserts this
    /// in both configurations.
    /// </summary>
#if DEBUG
    public const string DemoUserId = "demo-user";
#else
    public const string DemoUserId = "";
#endif
}
