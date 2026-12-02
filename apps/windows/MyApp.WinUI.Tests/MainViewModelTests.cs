using System;
using System.Threading.Tasks;
using AppCore;
using Xunit;

namespace MyApp.WinUI;

public sealed class MainViewModelTests
{
    /// <summary>Builds a started ViewModel around <paramref name="engine"/>.</summary>
    private static MainViewModel Create(FakeEngine engine)
    {
        var vm = new MainViewModel(engine, "tester", new ImmediateDispatcher(), new KeyLocalizer());
        vm.Start();
        return vm;
    }

    [Fact]
    public void Start_AppliesInitialPush()
    {
        using var vm = Create(new FakeEngine("alice"));

        Assert.Equal("alice", vm.UserId);
        Assert.Equal(SessionStatus.Idle, vm.Status);
        Assert.Equal(ResourceKeys.StatusIdle, vm.StatusText);
        Assert.Equal(ResourceKeys.ConnectionDisconnected, vm.ConnectionText);
    }

    [Fact]
    public async Task ConnectThenDisconnect_UpdatesStateAndCommands()
    {
        using var vm = Create(new FakeEngine());

        await vm.ConnectCommand.ExecuteAsync(null);
        Assert.True(vm.IsConnected);
        Assert.Equal(ResourceKeys.StatusConnected, vm.StatusText);
        Assert.Equal(ResourceKeys.ConnectionConnected, vm.ConnectionText);
        Assert.False(vm.ConnectCommand.CanExecute(null));
        Assert.True(vm.DisconnectCommand.CanExecute(null));
        Assert.False(vm.IsBusy);

        await vm.DisconnectCommand.ExecuteAsync(null);
        Assert.False(vm.IsConnected);
        Assert.Equal(ResourceKeys.StatusDisconnected, vm.StatusText);
        Assert.True(vm.ConnectCommand.CanExecute(null));
    }

    public static TheoryData<Exception> Failures => new()
    {
        new CoreException.InvalidInput("blank"),
        new InvalidOperationException("internal"),
    };

    [Theory]
    [MemberData(nameof(Failures))]
    public async Task ConnectFailure_ShowsGenericLocalizedError(Exception failure)
    {
        using var vm = Create(new FakeEngine { ConnectFailure = failure });

        await vm.ConnectCommand.ExecuteAsync(null);

        Assert.True(vm.HasError);
        Assert.Equal(ResourceKeys.GenericError, vm.ErrorMessage);
        Assert.False(vm.IsBusy);
        Assert.False(vm.IsConnected);
    }

    [Fact]
    public void Dispose_ClearsObserverOnce()
    {
        var engine = new FakeEngine();
        var vm = Create(engine);

        vm.Dispose();
        vm.Dispose();

        Assert.Null(engine.Observer);
        Assert.Equal(1, engine.ClearObserverCount);
    }

    [Fact]
    public void DemoUserId_IsDebugOnly()
    {
#if DEBUG
        Assert.Equal("demo-user", AppConfig.DemoUserId);
#else
        Assert.Empty(AppConfig.DemoUserId);
#endif
    }
}
