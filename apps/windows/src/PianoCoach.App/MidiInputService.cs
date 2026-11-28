using System.Runtime.InteropServices.WindowsRuntime;
using PianoCoach.Input;
using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.Advertisement;
using Windows.Devices.Bluetooth.GenericAttributeProfile;
using Windows.Devices.Enumeration;
using Windows.Devices.Midi;

namespace PianoCoach.App;

public enum MidiDeviceKind { Usb, Bluetooth }

public sealed record MidiDeviceEntry(MidiDeviceKind Kind, string Id, string Name, ulong BluetoothAddress = 0)
{
    public override string ToString() => (Kind == MidiDeviceKind.Usb ? "USB · " : "Bluetooth · ") + Name;
}

/// <summary>
/// Input context, Windows side: discovery and explicit connection (D5).
/// USB/OS MIDI via WinRT Windows.Devices.Midi; Bluetooth LE MIDI over GATT directly (no system pairing step).
/// Never opens a device by itself and never swaps a lost device for another one.
/// Events are raised on background threads.
/// </summary>
public sealed class MidiInputService : IDisposable
{
    private MidiInPort? _usbPort;
    private DeviceWatcher? _usbWatcher;
    private BluetoothLEDevice? _bleDevice;
    private GattSession? _bleSession;
    private GattCharacteristic? _bleCharacteristic;
    private BleMidiParser? _bleParser;

    public event Action<NoteMessage>? NoteReceived;
    public event Action<MidiDeviceEntry>? ConnectionLost;

    public MidiDeviceEntry? Connected { get; private set; }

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
                    seen[a.BluetoothAddress] = name;
            }
        };
        watcher.Start();
        try { await Task.Delay(duration); }
        finally { watcher.Stop(); }
        lock (seen)
        {
            return [.. seen.Select(kv => new MidiDeviceEntry(MidiDeviceKind.Bluetooth, kv.Key.ToString("X12"),
                string.IsNullOrEmpty(kv.Value) ? $"BLE MIDI {kv.Key:X12}" : kv.Value, kv.Key))];
        }
    }

    public async Task ConnectAsync(MidiDeviceEntry device)
    {
        Disconnect();
        if (device.Kind == MidiDeviceKind.Usb) await ConnectUsbAsync(device);
        else await ConnectBluetoothAsync(device);
        Connected = device;
    }

    private async Task ConnectUsbAsync(MidiDeviceEntry device)
    {
        _usbPort = await MidiInPort.FromIdAsync(device.Id)
            ?? throw new InvalidOperationException($"Could not open {device.Name}. Another app may be using it.");
        _usbPort.MessageReceived += (_, a) =>
        {
            var note = MidiParser.ParseMidi1(a.Message.RawData.ToArray());
            if (note is { } n) NoteReceived?.Invoke(n);
        };
        _usbWatcher = DeviceInformation.CreateWatcher(MidiInPort.GetDeviceSelector());
        _usbWatcher.Added += (_, _) => { };
        _usbWatcher.Removed += (_, u) => { if (u.Id == device.Id) Lost(device); };
        _usbWatcher.Start();
    }

    private async Task ConnectBluetoothAsync(MidiDeviceEntry device)
    {
        _bleDevice = await BluetoothLEDevice.FromBluetoothAddressAsync(device.BluetoothAddress)
            ?? throw new InvalidOperationException($"{device.Name} is not reachable.");
        _bleSession = await GattSession.FromDeviceIdAsync(_bleDevice.BluetoothDeviceId);
        _bleSession.MaintainConnection = true;

        var services = await _bleDevice.GetGattServicesForUuidAsync(BleMidiParser.ServiceUuid, BluetoothCacheMode.Uncached);
        if (services.Status != GattCommunicationStatus.Success || services.Services.Count == 0)
            throw new InvalidOperationException($"{device.Name} has no MIDI service ({services.Status}).");
        var characteristics = await services.Services[0].GetCharacteristicsForUuidAsync(BleMidiParser.CharacteristicUuid, BluetoothCacheMode.Uncached);
        if (characteristics.Status != GattCommunicationStatus.Success || characteristics.Characteristics.Count == 0)
            throw new InvalidOperationException($"{device.Name} has no MIDI I/O characteristic ({characteristics.Status}).");

        _bleCharacteristic = characteristics.Characteristics[0];
        _bleParser = new BleMidiParser();
        _bleCharacteristic.ValueChanged += (_, a) =>
        {
            var parser = _bleParser;
            if (parser is null) return;
            foreach (var message in parser.Feed(a.CharacteristicValue.ToArray()))
                if (MidiParser.ParseMidi1(message) is { } n) NoteReceived?.Invoke(n);
        };
        var status = await _bleCharacteristic.WriteClientCharacteristicConfigurationDescriptorAsync(GattClientCharacteristicConfigurationDescriptorValue.Notify);
        if (status != GattCommunicationStatus.Success)
            throw new InvalidOperationException($"{device.Name} refused MIDI notifications ({status}).");
        _bleDevice.ConnectionStatusChanged += (d, _) =>
        {
            if (d.ConnectionStatus == BluetoothConnectionStatus.Disconnected) Lost(device);
        };
    }

    private void Lost(MidiDeviceEntry device)
    {
        if (Connected != device) return;
        Disconnect();
        ConnectionLost?.Invoke(device);
    }

    public void Disconnect()
    {
        Connected = null;
        _usbWatcher?.Stop();
        _usbWatcher = null;
        _usbPort?.Dispose();
        _usbPort = null;
        _bleParser = null;
        _bleCharacteristic = null;
        _bleSession?.Dispose();
        _bleSession = null;
        _bleDevice?.Dispose();
        _bleDevice = null;
    }

    public void Dispose() => Disconnect();
}
