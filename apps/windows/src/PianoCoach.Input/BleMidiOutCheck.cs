namespace PianoCoach.Input;

/// <summary>
/// Whether a BLE-MIDI piano takes MIDI from this PC. Some pianos (the Roland FP-10) send notes to any connected PC
/// but drop every write from a PC they are not paired with: a write without response "succeeds" locally and nothing
/// sounds; only a write with response shows the refusal (ATT Insufficient Authentication/Encryption). The app pairs
/// the piano itself and then checks the output with one acknowledged, harmless write (All Notes Off on channel 1).
/// </summary>
public static class BleMidiOutCheck
{
    /// <summary>ATT error codes meaning the piano wants a paired (encrypted) link.</summary>
    public const byte InsufficientAuthentication = 0x05;
    public const byte InsufficientEncryption = 0x0F;

    /// <summary>
    /// The problem shown for the check write's outcome, or null if the demo can play on the piano. A piano that does not
    /// support writes with response at all (any other ATT error) is given the benefit of the doubt.
    /// </summary>
    public static string? Problem(bool success, bool reachable, byte? protocolError, bool paired) =>
        success ? null
        : !reachable ? "it did not answer a test MIDI write"
        : protocolError is InsufficientAuthentication or InsufficientEncryption
            ? paired ? "it refuses MIDI from this PC even though it is paired" : "it only takes MIDI from a paired PC and pairing did not succeed"
        : null;
}
