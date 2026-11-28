using System.Globalization;
using System.Runtime.InteropServices.WindowsRuntime;
using PianoCoach.Input;
using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.Advertisement;
using Windows.Devices.Bluetooth.GenericAttributeProfile;
using Windows.Devices.Enumeration;
using Windows.Devices.Midi;
using Windows.Foundation;

namespace PianoCoach.App;

public enum MidiDeviceKind { Usb, Bluetooth, Fake }

public sealed record MidiDeviceEntry(MidiDeviceKind Kind, string Id, string Name, ulong BluetoothAddress = 0)
{
    public override string ToString() => $"{Name} ({Kind switch { MidiDeviceKind.Usb => "USB", MidiDeviceKind.Bluetooth => "Bluetooth", _ => "test" }})";
}

/// <summary>
/// Input context, Windows side: discovery and explicit connection (D5, R2.3).
/// USB/OS MIDI via WinRT Windows.Devices.Midi; Bluetooth LE MIDI over GATT directly (no system pairing step).
/// Never opens a device by itself and never swaps a lost device for another one.
/// Every note carries the connection it arrived on; the consumer must check <see cref="IsCurrent"/> right before
/// grading, so notes queued from an old, switched or lost connection are dropped.
/// Events are raised on background threads.
/// </summary>
public sealed class MidiInputService : IDisposable
{
    private const int ServiceAttempts = 4;
    private static readonly TimeSpan ServiceRetryDelay = TimeSpan.FromSeconds(1.5);

    private readonly object _lock = new();
    private readonly ConnectionGate _gate = new();
    private Link? _link;
    private bool _disposed;

    /// <summary>A note and the connection it arrived on.</summary>
    public event Action<int, NoteMessage>? NoteReceived;

    public event Action<MidiDeviceEntry>? ConnectionLost;

    public MidiDeviceEntry? Connected
    {
        get
        {
            lock (_lock)
            {
                return _link?.Device;
            }
        }
    }

    public bool IsCurrent(int connection) => _gate.IsCurrent(connection);

    public static async Task<IReadOnlyList<MidiDeviceEntry>> FindUsbAsync()
    {
        var found = await DeviceInformation.FindAllAsync(MidiInPort.GetDeviceSelector());
        return [.. found.Select(d => new MidiDeviceEntry(MidiDeviceKind.Usb, d.Id, d.Name))];
    }

    /// <summary>
    /// Scans BLE advertisements for <paramref name="duration"/> and lists devices offering the MIDI service (03B80E5A-…).
    /// Unfiltered on purpose: the name can arrive in a packet without the service UUID (see <see cref="BleScanResults"/>).
    /// </summary>
    public static async Task<IReadOnlyList<MidiDeviceEntry>> ScanBluetoothAsync(TimeSpan duration)
    {
        var results = new BleScanResults();
        var watcher = new BluetoothLEAdvertisementWatcher { ScanningMode = BluetoothLEScanningMode.Active };
        watcher.Received += (_, a) =>
            results.Observe(a.BluetoothAddress, a.Advertisement.LocalName, a.Advertisement.ServiceUuids.Contains(BleMidiParser.ServiceUuid));
        watcher.Start();
        try
        {
            await Task.Delay(duration);
        }
        finally
        {
            watcher.Stop();
        }
        var found = new List<MidiDeviceEntry>();
        foreach (var (address, advertised) in results.MidiDevices())
        {
            var name = advertised ?? await CachedNameAsync(address);
            found.Add(new MidiDeviceEntry(MidiDeviceKind.Bluetooth, address.ToString("X12", CultureInfo.InvariantCulture),
                string.IsNullOrEmpty(name) ? $"MIDI device {address:X12}" : name, address));
        }
        return found;
    }

    /// <summary>The name Windows already knows for an address, without connecting; null if none.</summary>
    private static async Task<string?> CachedNameAsync(ulong address)
    {
        try
        {
            using var device = await BluetoothLEDevice.FromBluetoothAddressAsync(address);
            return string.IsNullOrWhiteSpace(device?.Name) ? null : device.Name;
        }
        catch (Exception e) when (e is System.Runtime.InteropServices.COMException or UnauthorizedAccessException)
        {
            return null;
        }
    }

    /// <summary>
    /// Closes the current connection and opens <paramref name="device"/> as a new one. Returns false if a later
    /// connect, a disconnect or disposal replaced this attempt while it was waiting; its resources are then released.
    /// </summary>
    public async Task<bool> ConnectAsync(MidiDeviceEntry device)
    {
        int connection;
        lock (_lock)
        {
            ObjectDisposedException.ThrowIf(_disposed, this);
            CloseLink();
            connection = _gate.Connect();
        }
        var link = new Link(device, connection);
        try
        {
            if (device.Kind == MidiDeviceKind.Fake)
            {
                OpenFake(link);
            }
            else if (device.Kind == MidiDeviceKind.Usb)
            {
                await OpenUsbAsync(link);
            }
            else
            {
                await OpenBluetoothAsync(link);
            }
        }
        catch (OperationCanceledException)
        {
            link.Dispose();
            return false;
        }
        catch
        {
            link.Dispose();
            lock (_lock)
            {
                if (_gate.IsCurrent(connection))
                {
                    _gate.Close();
                }
            }
            throw;
        }
        lock (_lock)
        {
            if (_disposed || !_gate.IsCurrent(connection))
            {
                link.Dispose();
                return false;
            }
            _link = link;
            if (link.Fake is { } fake)
            {
                var token = link.FakeStop.Token;
                _ = Task.Run(async () =>
                {
                    try
                    {
                        await fake.PlayAsync(token).ConfigureAwait(false);
                    }
                    catch (OperationCanceledException)
                    {
                    }
                }, CancellationToken.None);
            }
            return true;
        }
    }

    /// <summary>The fake piano is offered only when the environment variable PIANOCOACH_FAKE_PIANO is 1 (testing without hardware).</summary>
    public static bool FakePianoEnabled => Environment.GetEnvironmentVariable("PIANOCOACH_FAKE_PIANO") == "1";

    /// <summary>Fake pianos for testing: one that stays connected, one that drops the connection after playing.</summary>
    public static IReadOnlyList<MidiDeviceEntry> FakeDevices() =>
    [
        new(MidiDeviceKind.Fake, FakeId, "Fake piano"),
        new(MidiDeviceKind.Fake, FakeDropsId, "Fake piano, drops after playing"),
    ];

    private const string FakeId = "fake";
    private const string FakeDropsId = "fake-drops";

    /// <summary>The script a fake piano plays when connected; the argument tells whether it should drop the connection at the end.</summary>
    public Func<bool, IReadOnlyList<FakeStep>>? FakeScript { get; set; }

    /// <summary>The connected fake piano, if the current device is one.</summary>
    public FakePiano? ConnectedFakePiano
    {
        get
        {
            lock (_lock)
            {
                return _link?.Fake;
            }
        }
    }

    private void OpenFake(Link link)
    {
        var fake = new FakePiano(FakeScript?.Invoke(link.Device.Id == FakeDropsId) ?? []);
        link.Fake = fake;
        link.FakeMessage = message => Emit(link.Connection, message);
        link.FakeLost = () => Lost(link.Connection);
        fake.MessageSent += link.FakeMessage;
        fake.ConnectionLost += link.FakeLost;
    }

    private void Emit(int connection, byte[] message)
    {
        if (MidiParser.ParseMidi1(message) is { } note && _gate.IsCurrent(connection))
        {
            NoteReceived?.Invoke(connection, note);
        }
    }

    /// <summary>Throws <see cref="OperationCanceledException"/> if the attempt was replaced during an await.</summary>
    private void EnsureCurrent(Link link)
    {
        if (!_gate.IsCurrent(link.Connection))
        {
            throw new OperationCanceledException();
        }
    }

    private async Task OpenUsbAsync(Link link)
    {
        var device = link.Device;
        link.UsbPort = await MidiInPort.FromIdAsync(device.Id)
            ?? throw new InvalidOperationException($"Could not open {device.Name}. Another app may be using it.");
        EnsureCurrent(link);
        link.UsbMessage = (_, a) => Emit(link.Connection, a.Message.RawData.ToArray());
        link.UsbPort.MessageReceived += link.UsbMessage;
        link.UsbWatcher = DeviceInformation.CreateWatcher(MidiInPort.GetDeviceSelector());
        link.UsbAdded = (_, _) => { };
        link.UsbRemoved = (_, u) =>
        {
            if (u.Id == device.Id)
            {
                Lost(link.Connection);
            }
        };
        link.UsbWatcher.Added += link.UsbAdded;
        link.UsbWatcher.Removed += link.UsbRemoved;
        link.UsbWatcher.Start();
    }

    private async Task OpenBluetoothAsync(Link link)
    {
        var device = link.Device;
        link.BleDevice = await BluetoothLEDevice.FromBluetoothAddressAsync(device.BluetoothAddress)
            ?? throw new InvalidOperationException($"{device.Name} is not reachable.");
        EnsureCurrent(link);
        link.BleSession = await GattSession.FromDeviceIdAsync(link.BleDevice.BluetoothDeviceId);
        EnsureCurrent(link);
        link.BleSession.MaintainConnection = true;

        // Right after a previous connection to the same piano closes, Windows reconnects in a flapping state for a
        // couple of seconds and reports no services (seen on the FP-10). Retry briefly before giving up.
        GattDeviceServicesResult services;
        for (var attempt = 1; ; attempt++)
        {
            services = await link.BleDevice.GetGattServicesForUuidAsync(BleMidiParser.ServiceUuid, BluetoothCacheMode.Uncached);
            // Every service object handed out is ours to dispose, used or not, whatever happens next.
            foreach (var service in services.Services)
            {
                link.BleServices.Add(service);
            }
            EnsureCurrent(link);
            if ((services.Status == GattCommunicationStatus.Success && services.Services.Count > 0) || attempt == ServiceAttempts)
            {
                break;
            }
            await Task.Delay(ServiceRetryDelay);
            EnsureCurrent(link);
        }
        if (services.Status != GattCommunicationStatus.Success || services.Services.Count == 0)
        {
            throw new InvalidOperationException($"{device.Name} has no MIDI service ({services.Status}).");
        }
        var characteristics = await services.Services[0].GetCharacteristicsForUuidAsync(BleMidiParser.CharacteristicUuid, BluetoothCacheMode.Uncached);
        EnsureCurrent(link);
        if (characteristics.Status != GattCommunicationStatus.Success || characteristics.Characteristics.Count == 0)
        {
            throw new InvalidOperationException($"{device.Name} has no MIDI I/O characteristic ({characteristics.Status}).");
        }

        var characteristic = characteristics.Characteristics[0];
        var parser = new BleMidiParser();
        link.BleCharacteristic = characteristic;
        link.BleValueChanged = (_, a) =>
        {
            List<byte[]> messages;
            lock (parser)
            {
                messages = [.. parser.Feed(a.CharacteristicValue.ToArray())];
            }
            foreach (var message in messages)
            {
                Emit(link.Connection, message);
            }
        };
        characteristic.ValueChanged += link.BleValueChanged;
        var status = await characteristic.WriteClientCharacteristicConfigurationDescriptorAsync(GattClientCharacteristicConfigurationDescriptorValue.Notify);
        EnsureCurrent(link);
        if (status != GattCommunicationStatus.Success)
        {
            throw new InvalidOperationException($"{device.Name} refused MIDI notifications ({status}).");
        }
        link.BleStatusChanged = (d, _) =>
        {
            if (d.ConnectionStatus == BluetoothConnectionStatus.Disconnected)
            {
                Lost(link.Connection);
            }
        };
        link.BleDevice.ConnectionStatusChanged += link.BleStatusChanged;
    }

    private void Lost(int connection)
    {
        MidiDeviceEntry device;
        lock (_lock)
        {
            if (_link is not { } link || link.Connection != connection || !_gate.Lose(connection))
            {
                return;
            }
            device = link.Device;
            _link = null;
            link.Dispose();
        }
        ConnectionLost?.Invoke(device);
    }

    public void Disconnect()
    {
        lock (_lock)
        {
            CloseLink();
        }
    }

    private void CloseLink()
    {
        _gate.Close();
        _link?.Dispose();
        _link = null;
    }

    public void Dispose()
    {
        lock (_lock)
        {
            _disposed = true;
            CloseLink();
        }
    }

    /// <summary>The resources and callbacks of one connection; released together, at most once.</summary>
    private sealed class Link(MidiDeviceEntry device, int connection) : IDisposable
    {
        private bool _disposed;

        public MidiDeviceEntry Device { get; } = device;
        public int Connection { get; } = connection;
        public MidiInPort? UsbPort { get; set; }
        public TypedEventHandler<MidiInPort, MidiMessageReceivedEventArgs>? UsbMessage { get; set; }
        public DeviceWatcher? UsbWatcher { get; set; }
        public TypedEventHandler<DeviceWatcher, DeviceInformation>? UsbAdded { get; set; }
        public TypedEventHandler<DeviceWatcher, DeviceInformationUpdate>? UsbRemoved { get; set; }
        public BluetoothLEDevice? BleDevice { get; set; }
        public TypedEventHandler<BluetoothLEDevice, object>? BleStatusChanged { get; set; }
        public GattSession? BleSession { get; set; }
        public List<GattDeviceService> BleServices { get; } = [];
        public GattCharacteristic? BleCharacteristic { get; set; }
        public TypedEventHandler<GattCharacteristic, GattValueChangedEventArgs>? BleValueChanged { get; set; }
        public FakePiano? Fake { get; set; }
        public Action<byte[]>? FakeMessage { get; set; }
        public Action? FakeLost { get; set; }
        public CancellationTokenSource FakeStop { get; } = new();

        public void Dispose()
        {
            if (_disposed)
            {
                return;
            }
            _disposed = true;
            FakeStop.Cancel();
            FakeStop.Dispose();
            if (Fake is not null)
            {
                Fake.MessageSent -= FakeMessage;
                Fake.ConnectionLost -= FakeLost;
            }
            if (UsbWatcher is not null)
            {
                if (UsbAdded is not null)
                {
                    UsbWatcher.Added -= UsbAdded;
                }
                if (UsbRemoved is not null)
                {
                    UsbWatcher.Removed -= UsbRemoved;
                }
                if (UsbWatcher.Status is DeviceWatcherStatus.Started or DeviceWatcherStatus.EnumerationCompleted)
                {
                    UsbWatcher.Stop();
                }
            }
            if (UsbPort is not null)
            {
                if (UsbMessage is not null)
                {
                    UsbPort.MessageReceived -= UsbMessage;
                }
                UsbPort.Dispose();
            }
            if (BleCharacteristic is not null && BleValueChanged is not null)
            {
                BleCharacteristic.ValueChanged -= BleValueChanged;
            }
            BleCharacteristic = null;
            if (BleDevice is not null && BleStatusChanged is not null)
            {
                BleDevice.ConnectionStatusChanged -= BleStatusChanged;
            }
            foreach (var service in BleServices)
            {
                service.Dispose();
            }
            BleServices.Clear();
            BleSession?.Dispose();
            BleDevice?.Dispose();
        }
    }
}
