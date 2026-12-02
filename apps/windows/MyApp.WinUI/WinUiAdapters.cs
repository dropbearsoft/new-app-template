using System;
using Microsoft.UI.Dispatching;
using Microsoft.Windows.ApplicationModel.Resources;

namespace MyApp.WinUI;

/// <summary><see cref="IUiDispatcher"/> backed by a WinUI <see cref="DispatcherQueue"/>.</summary>
internal sealed class DispatcherQueueUiDispatcher : IUiDispatcher
{
    private readonly DispatcherQueue _queue;

    /// <summary>Wraps <paramref name="queue"/>; capture it on the UI thread.</summary>
    public DispatcherQueueUiDispatcher(DispatcherQueue queue) => _queue = queue;

    /// <inheritdoc />
    public bool TryEnqueue(Action action) => _queue.TryEnqueue(() => action());
}

/// <summary><see cref="ILocalizer"/> backed by MRT Core (Strings/*/Resources.resw).</summary>
internal sealed class ResourceLocalizer : ILocalizer
{
    private readonly ResourceLoader _loader = new();

    /// <inheritdoc />
    public string GetString(string key) => _loader.GetString(key);
}
