namespace PianoCoach.App;

/// <summary>A component the app uses, for the About / open-source licenses screen.</summary>
/// <param name="Package">The NuGet package id when it comes from a PackageReference, so tests can check the version.</param>
public sealed record ThirdPartyComponent(string Name, string Version, string License, string Use, string SourceUrl, string? LicenseUrl = null, string? Package = null);

/// <summary>
/// What the app ships or relies on, and under which terms. Plain data without WinUI types, so the tests compile it in
/// and check the versions against the project file and the Verovio build script.
/// </summary>
public static class ThirdPartyNotices
{
    public const string VerovioTag = "version-6.4.1";

    /// <summary>License texts shipped next to verovio.dll in the app's <c>verovio</c> folder.</summary>
    public static readonly string[] VerovioLicenseFiles = ["verovio-COPYING.LESSER", "verovio-COPYING", "verovio-source.txt"];

    public static readonly ThirdPartyComponent[] Components =
    [
        new("Verovio", "6.4.1", "GNU LGPL-3.0-or-later",
            "Music engraving: draws the score and its timing. Unmodified upstream source, built as a separate "
            + "verovio.dll that the app loads dynamically. You may replace verovio.dll with your own build of Verovio "
            + "(for example a modified one); the app's README explains how. The LGPL and GPL texts and the source "
            + "location ship in the app's verovio folder.",
            $"https://github.com/rism-digital/verovio/tree/{VerovioTag}",
            "https://www.gnu.org/licenses/lgpl-3.0.html"),
        new("Windows App SDK (WinUI 3)", "2.7.0", "Microsoft Software License Terms",
            "Windows UI and app runtime, shipped with the app (self-contained).",
            "https://github.com/microsoft/WindowsAppSDK",
            "https://www.nuget.org/packages/Microsoft.WindowsAppSDK/2.7.0/License",
            Package: "Microsoft.WindowsAppSDK"),
        new("Win2D", "1.4.0", "Microsoft Software License Terms (NuGet package)",
            "Draws the score's SVG with Direct2D.",
            "https://github.com/microsoft/Win2D",
            "http://www.microsoft.com/web/webpi/eula/eula_win2d_10012014.htm",
            Package: "Microsoft.Graphics.Win2D"),
        new(".NET runtime", "10", "MIT",
            "Runtime and base libraries, shipped with the app (self-contained). Its third-party notices are in "
            + "THIRD-PARTY-NOTICES.TXT in the source repository.",
            "https://github.com/dotnet/runtime",
            "https://github.com/dotnet/runtime/blob/main/LICENSE.TXT"),
        new("Microsoft GS Wavetable Synth", "Windows", "Part of Windows",
            "Plays the demo through Windows MIDI. Not shipped with the app.",
            "https://learn.microsoft.com/uwp/api/windows.devices.midi.midisynthesizer"),
        new("Bundled example scores", "", "Public domain",
            "Public-domain melodies in simple arrangements made for Piano Coach.",
            "https://github.com/lingshf/piano-coach/tree/main/fixtures/scores"),
    ];
}
