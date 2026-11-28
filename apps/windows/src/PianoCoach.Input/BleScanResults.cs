namespace PianoCoach.Input;

/// <summary>
/// Collects BLE advertisements during a scan. A device is listed if any of its packets offers the BLE-MIDI service;
/// its name may come from another packet (the Roland FP-10 sends the service UUID in the scan response and its
/// name only in the plain advertisement). The address stays the identity (D5); the name is only for display.
/// Thread-safe.
/// </summary>
public sealed class BleScanResults
{
    private readonly object _lock = new();
    private readonly Dictionary<ulong, string> _names = [];
    private readonly List<ulong> _midi = [];

    public void Observe(ulong address, string? localName, bool offersMidiService)
    {
        lock (_lock)
        {
            if (!string.IsNullOrWhiteSpace(localName))
            {
                _names[address] = localName.Trim();
            }
            if (offersMidiService && !_midi.Contains(address))
            {
                _midi.Add(address);
            }
        }
    }

    /// <summary>MIDI devices in discovery order, with their advertised name or null.</summary>
    public IReadOnlyList<(ulong Address, string? Name)> MidiDevices()
    {
        lock (_lock)
        {
            return [.. _midi.Select(a => (a, _names.TryGetValue(a, out var n) ? n : null))];
        }
    }
}
