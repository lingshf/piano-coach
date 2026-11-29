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

    private readonly InputConnections<MidiDeviceEntry, Link> _core = new();

    /// <summary>A note and the connection it arrived on.</summary>
    public event Action<int, NoteMessage>? NoteReceived
    {
        add => _core.NoteReceived += value;
        remove => _core.NoteReceived -= value;
    }

    public event Action<MidiDeviceEntry>? ConnectionLost
    {
        add => _core.ConnectionLost += value;
        remove => _core.ConnectionLost -= value;
    }

    public MidiDeviceEntry? Connected => _core.Connected;

    public bool IsCurrent(int connection) => _core.IsCurrent(connection);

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
    public Task<bool> ConnectAsync(MidiDeviceEntry device) => _core.ConnectAsync(
        device,
        attempt => new Link(device, attempt),
        link => device.Kind switch
        {
            MidiDeviceKind.Fake => OpenFake(link),
            MidiDeviceKind.Usb => OpenUsbAsync(link),
            _ => OpenBluetoothAsync(link),
        },
        link => link.Fake?.Start());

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
    public Func<bool, FakePianoScript>? FakeScript { get; set; }

    /// <summary>MIDI out to the connected piano (the demo plays there), or null if none is connected or it has no MIDI in.</summary>
    public PianoOut? ConnectedOut => _core.ConnectedLink?.Out;

    /// <summary>The connected fake piano, if the current device is one.</summary>
    public FakePiano? ConnectedFakePiano => _core.ConnectedLink?.Fake?.Piano;

    private Task OpenFake(Link link)
    {
        link.Fake = new FakePianoLink(new FakePiano(FakeScript?.Invoke(link.Device.Id == FakeDropsId) ?? new FakePianoScript([])), link.Attempt);
        return Task.CompletedTask;
    }

    private static async Task OpenUsbAsync(Link link)
    {
        var device = link.Device;
        link.UsbPort = await MidiInPort.FromIdAsync(device.Id)
            ?? throw new InvalidOperationException($"Could not open {device.Name}. Another app may be using it.");
        link.Attempt.EnsureCurrent();
        link.UsbMessage = (_, a) => link.Attempt.Emit(a.Message.RawData.ToArray());
        link.UsbPort.MessageReceived += link.UsbMessage;
        link.UsbWatcher = DeviceInformation.CreateWatcher(MidiInPort.GetDeviceSelector());
        link.UsbAdded = (_, _) => { };
        link.UsbRemoved = (_, u) =>
        {
            if (u.Id == device.Id)
            {
                link.Attempt.Lost();
            }
        };
        link.UsbOut = await OpenUsbOutAsync(device);
        link.Attempt.EnsureCurrent();
        link.UsbWatcher.Added += link.UsbAdded;
        link.UsbWatcher.Removed += link.UsbRemoved;
        link.UsbWatcher.Start();
    }

    /// <summary>
    /// The MIDI out port of the same device as the input <paramref name="device"/> (same container, else same name), or
    /// null if it has none or it cannot be opened: the demo then plays on this PC. Never the Windows GS synth.
    /// </summary>
    private static async Task<PianoOut?> OpenUsbOutAsync(MidiDeviceEntry device)
    {
        const string container = "System.Devices.ContainerId";
        try
        {
            var input = await DeviceInformation.CreateFromIdAsync(device.Id, [container]);
            var outs = await DeviceInformation.FindAllAsync(MidiOutPort.GetDeviceSelector(), [container]);
            var inContainer = input.Properties.TryGetValue(container, out var c) ? c as Guid? : null;
            var match = outs.FirstOrDefault(o => inContainer is { } id && id != Guid.Empty
                    && o.Properties.TryGetValue(container, out var oc) && oc is Guid g && g == id)
                ?? outs.FirstOrDefault(o => string.Equals(o.Name, input.Name, StringComparison.OrdinalIgnoreCase));
            if (match is null || match.Name.Contains("GS Wavetable", StringComparison.OrdinalIgnoreCase))
            {
                return null;
            }

            return await MidiOutPort.FromIdAsync(match.Id) is { } port ? new UsbPianoOut(port) : null;
        }
        catch (Exception e) when (e is System.Runtime.InteropServices.COMException or UnauthorizedAccessException or ArgumentException)
        {
            return null;
        }
    }

    private static async Task OpenBluetoothAsync(Link link)
    {
        var device = link.Device;
        link.BleDevice = await BluetoothLEDevice.FromBluetoothAddressAsync(device.BluetoothAddress)
            ?? throw new InvalidOperationException($"{device.Name} is not reachable.");
        link.Attempt.EnsureCurrent();
        link.BleSession = await GattSession.FromDeviceIdAsync(link.BleDevice.BluetoothDeviceId);
        link.Attempt.EnsureCurrent();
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
            link.Attempt.EnsureCurrent();
            if ((services.Status == GattCommunicationStatus.Success && services.Services.Count > 0) || attempt == ServiceAttempts)
            {
                break;
            }
            await Task.Delay(ServiceRetryDelay);
            link.Attempt.EnsureCurrent();
        }
        if (services.Status != GattCommunicationStatus.Success || services.Services.Count == 0)
        {
            throw new InvalidOperationException($"{device.Name} has no MIDI service ({services.Status}).");
        }
        var characteristics = await services.Services[0].GetCharacteristicsForUuidAsync(BleMidiParser.CharacteristicUuid, BluetoothCacheMode.Uncached);
        link.Attempt.EnsureCurrent();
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
                link.Attempt.Emit(message);
            }
        };
        characteristic.ValueChanged += link.BleValueChanged;
        var status = await characteristic.WriteClientCharacteristicConfigurationDescriptorAsync(GattClientCharacteristicConfigurationDescriptorValue.Notify);
        link.Attempt.EnsureCurrent();
        if (status != GattCommunicationStatus.Success)
        {
            throw new InvalidOperationException($"{device.Name} refused MIDI notifications ({status}).");
        }
        link.BleStatusChanged = (d, _) =>
        {
            if (d.ConnectionStatus == BluetoothConnectionStatus.Disconnected)
            {
                link.Attempt.Lost();
            }
        };
        link.BleDevice.ConnectionStatusChanged += link.BleStatusChanged;
        link.BleOut = new BlePianoOut(characteristic);
    }

    public void Disconnect() => _core.Disconnect();

    public void Dispose() => _core.Dispose();

    /// <summary>The resources and callbacks of one connection; released together, at most once.</summary>
    private sealed class Link(MidiDeviceEntry device, InputAttempt attempt) : IDisposable
    {
        private bool _disposed;

        public MidiDeviceEntry Device { get; } = device;
        public InputAttempt Attempt { get; } = attempt;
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
        public FakePianoLink? Fake { get; set; }
        public PianoOut? UsbOut { get; set; }
        public PianoOut? BleOut { get; set; }

        public PianoOut? Out => Fake?.Out ?? UsbOut ?? BleOut;

        public void Dispose()
        {
            if (_disposed)
            {
                return;
            }
            _disposed = true;
            // First, while the device is still open: release the piano's notes and send All Notes Off.
            UsbOut?.Dispose();
            BleOut?.Dispose();
            Fake?.Dispose();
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

/// <summary>MIDI out over the piano's USB MIDI port.</summary>
internal sealed class UsbPianoOut(IMidiOutPort port) : PianoOut
{
    protected override void Write(byte[] message) => port.SendBuffer(message.AsBuffer());

    protected override void Release() => port.Dispose();
}

/// <summary>
/// MIDI out over BLE-MIDI: each message is one packet written to the MIDI I/O characteristic (without response if the
/// piano allows it). GATT writes are asynchronous, so they are queued and written in order by one worker; closing waits
/// briefly for the queue (ending with All Notes Off) to be written.
/// </summary>
internal sealed class BlePianoOut : PianoOut
{
    private static readonly TimeSpan DrainTimeout = TimeSpan.FromMilliseconds(500);

    private readonly System.Threading.Channels.Channel<byte[]> _queue = System.Threading.Channels.Channel.CreateUnbounded<byte[]>(
        new System.Threading.Channels.UnboundedChannelOptions { SingleReader = true });
    private readonly Task _worker;

    public BlePianoOut(GattCharacteristic characteristic)
    {
        var option = characteristic.CharacteristicProperties.HasFlag(GattCharacteristicProperties.WriteWithoutResponse)
            ? GattWriteOption.WriteWithoutResponse
            : GattWriteOption.WriteWithResponse;
        _worker = Task.Run(async () =>
        {
            await foreach (var message in _queue.Reader.ReadAllAsync().ConfigureAwait(false))
            {
                try
                {
                    await characteristic.WriteValueWithResultAsync(BleMidiParser.Encode(message, Environment.TickCount64).AsBuffer(), option);
                }
                catch (Exception e) when (e is System.Runtime.InteropServices.COMException or ObjectDisposedException or InvalidOperationException)
                {
                    // The piano went away; its loss is reported by the connection, the rest of the queue is dropped.
                    return;
                }
            }
        });
    }

    protected override void Write(byte[] message) => _queue.Writer.TryWrite(message);

    protected override void Release()
    {
        _queue.Writer.TryComplete();
        try
        {
            _worker.Wait(DrainTimeout);
        }
        catch (AggregateException)
        {
            // A write failed unexpectedly; the device is being closed anyway.
        }
    }
}
