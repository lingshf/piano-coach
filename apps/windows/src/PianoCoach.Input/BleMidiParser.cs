namespace PianoCoach.Input;

/// <summary>
/// Decodes BLE-MIDI characteristic notifications (Bluetooth LE MIDI spec 1.0) into complete MIDI 1.0 messages.
/// Handles header/timestamp bytes, running status, interleaved system real-time bytes and SysEx spanning packets.
/// One instance per connection; not thread-safe.
/// </summary>
public sealed class BleMidiParser
{
    /// <summary>The standard MIDI-over-BLE service and I/O characteristic.</summary>
    public static readonly Guid ServiceUuid = new("03B80E5A-EDE8-4B33-A751-6CE34EC4C700");
    public static readonly Guid CharacteristicUuid = new("7772E5DB-3868-4112-A1A9-F2669D106BF3");

    private byte _runningStatus;
    private readonly List<byte> _pending = [];
    private bool _inSysEx;

    /// <summary>Feeds one notification; returns the complete messages it finished, in order.</summary>
    public IReadOnlyList<byte[]> Feed(ReadOnlySpan<byte> packet)
    {
        var output = new List<byte[]>();
        if (packet.Length < 2 || (packet[0] & 0xC0) != 0x80)
        {
            return output; // not a valid header
        }

        for (var i = 1; i < packet.Length; i++)
        {
            var b = packet[i];
            if ((b & 0x80) != 0)
            {
                // A timestamp byte precedes every status byte; data bytes never have bit 7 set.
                if (i + 1 < packet.Length && (packet[i + 1] & 0x80) != 0)
                {
                    i++;
                    HandleStatus(packet[i], output);
                }
                // else: a lone timestamp byte before running-status data; skip it.
                continue;
            }
            HandleData(b, output);
        }
        return output;
    }

    private void HandleStatus(byte status, List<byte[]> output)
    {
        if (status >= 0xF8)
        {
            output.Add([status]); // real-time: does not affect running status or SysEx
            return;
        }
        if (status == 0xF7)
        {
            if (_inSysEx)
            {
                _pending.Add(0xF7);
                output.Add([.. _pending]);
            }
            _inSysEx = false;
            _pending.Clear();
            return;
        }
        _inSysEx = status == 0xF0;
        _pending.Clear();
        _pending.Add(status);
        _runningStatus = status < 0xF0 ? status : (byte)0;
        if (DataLength(status) == 0 && !_inSysEx)
        {
            output.Add([status]);
            _pending.Clear();
        }
    }

    private void HandleData(byte data, List<byte[]> output)
    {
        if (_inSysEx)
        {
            _pending.Add(data);
            return;
        }
        if (_pending.Count == 0)
        {
            if (_runningStatus == 0)
            {
                return;
            }

            _pending.Add(_runningStatus);
        }
        _pending.Add(data);
        if (_pending.Count - 1 >= DataLength(_pending[0]))
        {
            output.Add([.. _pending]);
            _pending.Clear();
        }
    }

    /// <summary>
    /// One BLE-MIDI packet carrying one MIDI 1.0 channel message (not SysEx): header byte, timestamp byte, then the
    /// message. <paramref name="timeMs"/> is any millisecond clock; only its low 13 bits are sent, as the spec says.
    /// </summary>
    public static byte[] Encode(ReadOnlySpan<byte> message, long timeMs)
    {
        if (message.Length == 0 || (message[0] & 0x80) == 0 || message[0] == 0xF0)
        {
            throw new ArgumentException("A MIDI message starting with a status byte (not SysEx) is required.", nameof(message));
        }

        var ts = (int)(timeMs & 0x1FFF);
        var packet = new byte[message.Length + 2];
        packet[0] = (byte)(0x80 | (ts >> 7));
        packet[1] = (byte)(0x80 | (ts & 0x7F));
        message.CopyTo(packet.AsSpan(2));
        return packet;
    }

    private static int DataLength(byte status) => (status & 0xF0) switch
    {
        0xC0 or 0xD0 => 1,
        0xF0 => status switch { 0xF1 or 0xF3 => 1, 0xF2 => 2, _ => 0 },
        _ => 2,
    };
}
