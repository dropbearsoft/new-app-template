using System;
using System.Threading.Tasks;
using AppCore;

namespace MyApp.WinUI;

/// <summary>Runs queued actions synchronously, as if already on the UI thread.</summary>
internal sealed class ImmediateDispatcher : IUiDispatcher
{
    /// <inheritdoc />
    public bool TryEnqueue(Action action)
    {
        action();
        return true;
    }
}

/// <summary>Returns the resource key itself, so tests can assert which string was chosen.</summary>
internal sealed class KeyLocalizer : ILocalizer
{
    /// <inheritdoc />
    public string GetString(string key) => key;
}

/// <summary>
/// Test double for the generated <see cref="IAppEngine"/>, so ViewModel tests
/// run without the Rust library or its background heartbeat.
/// </summary>
internal sealed class FakeEngine : IAppEngine
{
    private SessionSnapshot _snapshot;

    /// <summary>Creates an idle fake for <paramref name="userId"/>.</summary>
    public FakeEngine(string userId = "tester") =>
        _snapshot = new SessionSnapshot(userId, false, 0, SessionStatus.Idle);

    /// <summary>Thrown by <see cref="Connect"/> when set.</summary>
    public Exception? ConnectFailure { get; set; }

    /// <summary>Currently registered observer, if any.</summary>
    public StateObserver? Observer { get; private set; }

    /// <summary>Number of <see cref="ClearObserver"/> calls.</summary>
    public int ClearObserverCount { get; private set; }

    /// <summary>Stores the observer and pushes the current snapshot, like the real engine.</summary>
    public void SetObserver(StateObserver observer)
    {
        Observer = observer;
        observer.OnStateChanged(_snapshot);
    }

    /// <summary>Drops the observer.</summary>
    public void ClearObserver()
    {
        ClearObserverCount++;
        Observer = null;
    }

    /// <summary>Marks the fake connected and notifies, or throws <see cref="ConnectFailure"/>.</summary>
    public Task<SessionSnapshot> Connect()
    {
        if (ConnectFailure is not null)
        {
            return Task.FromException<SessionSnapshot>(ConnectFailure);
        }
        return Task.FromResult(Update(_snapshot with { IsConnected = true, TickCount = 0, Status = SessionStatus.Connected }));
    }

    /// <summary>Marks the fake disconnected and notifies.</summary>
    public Task Disconnect()
    {
        Update(_snapshot with { IsConnected = false, Status = SessionStatus.Disconnected });
        return Task.CompletedTask;
    }

    /// <summary>Stores <paramref name="next"/> and pushes it to the observer.</summary>
    private SessionSnapshot Update(SessionSnapshot next)
    {
        _snapshot = next;
        Observer?.OnStateChanged(next);
        return next;
    }
}
