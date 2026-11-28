using System.Text.RegularExpressions;
using System.Xml.Linq;
using PianoCoach.App;

namespace PianoCoach.Tests;

/// <summary>The About / licenses screen states what the app really ships (W9).</summary>
public partial class NoticesTests
{
    private static readonly string WindowsDir = Path.Combine(Path.GetDirectoryName(FixtureTests.FixturesDir)!, "apps", "windows");

    [Fact]
    public void PackageVersionsMatchTheAppProject()
    {
        var refs = XDocument.Load(Path.Combine(WindowsDir, "src", "PianoCoach.App", "PianoCoach.App.csproj"))
            .Descendants("PackageReference")
            .ToDictionary(r => (string)r.Attribute("Include")!, r => (string)r.Attribute("Version")!);

        Assert.All(refs, r => Assert.Contains(ThirdPartyNotices.Components, c => c.Package == r.Key));
        Assert.All(ThirdPartyNotices.Components.Where(c => c.Package is not null), c => Assert.Equal(refs[c.Package!], c.Version));
    }

    [Fact]
    public void VerovioMatchesTheBuildScript()
    {
        var script = File.ReadAllText(Path.Combine(WindowsDir, "native", "build-verovio.ps1"));
        var tag = TagDefault().Match(script).Groups[1].Value;

        Assert.Equal(ThirdPartyNotices.VerovioTag, tag);
        var verovio = Assert.Single(ThirdPartyNotices.Components, c => c.Name == "Verovio");
        Assert.Equal("version-" + verovio.Version, tag);
        Assert.EndsWith("/tree/" + tag, verovio.SourceUrl, StringComparison.Ordinal);
        Assert.StartsWith("GNU LGPL-3.0", verovio.License, StringComparison.Ordinal);
    }

    [Fact]
    public void BuiltVerovioShipsItsLicenseFiles()
    {
        var dir = Environment.GetEnvironmentVariable("VEROVIO_DIR");
        if (string.IsNullOrEmpty(dir))
        {
            return; // not configured locally; CI always sets VEROVIO_DIR
        }

        Assert.All(ThirdPartyNotices.VerovioLicenseFiles, f => Assert.True(File.Exists(Path.Combine(dir, f)), f));
        Assert.Contains(ThirdPartyNotices.VerovioTag, File.ReadAllText(Path.Combine(dir, "verovio-source.txt")), StringComparison.Ordinal);
    }

    [GeneratedRegex(@"\[string\]\$Tag\s*=\s*""([^""]+)""")]
    private static partial Regex TagDefault();
}
