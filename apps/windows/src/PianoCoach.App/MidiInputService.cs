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

public enum MidiDeviceKind { Usb, Bluetooth }

public sealed record MidiDeviceEntry(MidiDeviceKind Kind, string Id, string Name, ulong BluetoothAddress = 0)
{
    public override string ToString() => (Kind == MidiDeviceKind.Usb ? "USB · " : "Bluetooth · ") + Name;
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

    /// <summary>Scans for BLE MIDI advertisements (service 03B80E5A-…) for <paramref name="duration"/>.</summary>
    public static async Task<IReadOnlyList<MidiDeviceEntry>> ScanBluetoothAsync(TimeSpan duration)
    {
        var seen = new Dictionary<ulong, string>();
        var watcher = new BluetoothLEAdvertisementWatcher { ScanningMode = BluetoothLEScanningMode.Active };
        watcher.AdvertisementFilter.Advertisement.ServiceUuids.Add(BleMidiParser.ServiceUuid);
        watcher.Received += (_, a) =>
        {
            lock (seen)
            {
                var name = a.Advertisement.LocalName;
                if (!seen.TryGetValue(a.BluetoothAddress, out var known) || (string.IsNullOrEmpty(known) && !string.IsNullOrEmpty(name)))
                {
                    seen[a.BluetoothAddress] = name;
                }
            }
        };
        watcher.Start();
        try
        {
            await Task.Delay(duration);
        }
        finally
        {
            watcher.Stop();
        }
        lock (seen)
        {
            return [.. seen.Select(kv => new MidiDeviceEntry(MidiDeviceKind.Bluetooth, kv.Key.ToString("X12", CultureInfo.InvariantCulture),
                string.IsNullOrEmpty(kv.Value) ? $"BLE MIDI {kv.Key:X12}" : kv.Value, kv.Key))];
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
            if (device.Kind == MidiDeviceKind.Usb)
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
            return true;
        }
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

        var services = await link.BleDevice.GetGattServicesForUuidAsync(BleMidiParser.ServiceUuid, BluetoothCacheMode.Uncached);
        // Every service object handed out is ours to dispose, used or not, whatever happens next.
        foreach (var service in services.Services)
        {
            link.BleServices.Add(service);
        }
        EnsureCurrent(link);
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

        public void Dispose()
        {
            if (_disposed)
            {
                return;
            }
            _disposed = true;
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
