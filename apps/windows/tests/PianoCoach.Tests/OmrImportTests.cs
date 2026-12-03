using System.Diagnostics;
using System.Text;
using System.Text.Json;
using PianoCoach.Score;

namespace PianoCoach.Tests;

/// <summary>Import from image/PDF: the omr.py JSON Lines contract, the runner (Python and Audiveris faked) and the library sidecar.</summary>
public sealed class OmrImportTests : IDisposable
{
    private static readonly string[] TwoMovementLog =
    [
        "INFO  [{stem}] Book 100 | 2 sheets in {stem}",
        "INFO  [{stem}#1] StepMonitoring 50 | HEADS",
        "INFO  [{stem}#2] StepMonitoring 50 | PAGE",
        "WARN  [{stem}#2] OcrUtil 70 | No installed OCR languages",
        "INFO  [{stem}] BookExporter 90 | Score {stem}.mvt2 exported to {out}\\{stem}.mvt2.mxl",
        "INFO  [{stem}] BookExporter 90 | Score {stem}.mvt1 exported to {out}\\{stem}.mvt1.mxl",
    ];

    private static readonly string[] NoStaffLog = ["WARN  [{stem}] Sheet 10 | Error processing stub {stem}: No regularly spaced lines found"];
    private static readonly string[] LoadLog = ["INFO  [{stem}] StepMonitoring 50 | LOAD"];
    private readonly string _dir = Directory.CreateTempSubdirectory("pc-omr-").FullName;

    internal static string ToolsDir => Path.Combine(Path.GetDirectoryName(FixtureTests.FixturesDir)!, "tools", "omr");

    public void Dispose()
    {
        try
        {
            Directory.Delete(_dir, true);
        }
        catch (IOException)
        {
            // A killed process may still hold a file for a moment.
        }
    }

    [Fact]
    public void ParsesProgressAndResultLinesAndIgnoresEverythingElse()
    {
        var p = Assert.IsType<OmrProgress>(OmrJson.Parse("""{"event": "progress", "fraction": 0.5, "sheet": 2, "sheets": 3, "step": "HEADS"}"""));
        Assert.Equal(new OmrProgress(0.5, 2, 3, "HEADS"), p);
        Assert.Equal(1.0, Assert.IsType<OmrProgress>(OmrJson.Parse("""{"event":"progress","fraction":7}""")).Fraction);

        var r = Assert.IsType<OmrResult>(OmrJson.Parse("""
            {"event": "result", "ok": true, "code": "ok", "message": "Converted to 2 MusicXML file(s), but some pages failed.",
             "outputs": [{"path": "C:\\o\\a.mvt1.mxl", "movement": 1, "bytes": 10}, {"path": "C:\\o\\a.mvt2.mxl", "movement": 2, "bytes": 20}],
             "book": "C:\\o\\a.omr", "log": null, "outputDir": "C:\\o", "warnings": ["w"], "errors": ["Page 3: no staff lines"],
             "exitCode": 0, "audiveris": "C:\\A\\Audiveris.exe", "sheets": 3, "extra": 1}
            """.ReplaceLineEndings(" ")));
        Assert.True(r.Ok);
        Assert.Equal([new OmrOutput(@"C:\o\a.mvt1.mxl", 1, 10), new OmrOutput(@"C:\o\a.mvt2.mxl", 2, 20)], r.Outputs);
        Assert.Equal(@"C:\o\a.omr", r.Book);
        Assert.Equal(["Page 3: no staff lines"], r.Errors);
        Assert.Equal(3, r.Sheets);
        Assert.Null(r.Interline);

        var low = Assert.IsType<OmrResult>(OmrJson.Parse("""{"event": "result", "ok": false, "code": "low-resolution", "message": "m", "interline": 4}"""));
        Assert.Equal((OmrResult.LowResolution, 4), (low.Code, low.Interline));

        foreach (var line in new[] { "", "  ", "Traceback (most recent call last):", "{not json", """{"event":"locate"}""", "[1]", """{"fraction":1}""" })
        {
            Assert.Null(OmrJson.Parse(line));
        }
    }

    [Fact]
    public async Task AMissingScriptOrPythonIsAFatalResultWithAHint()
    {
        var noScript = await OmrRunner.RunAsync(Path.Combine(_dir, "omr.py"), "x.png", _dir);
        Assert.Equal((false, OmrResult.WrapperFailed), (noScript.Ok, noScript.Code));

        var script = Path.Combine(_dir, "omr.py");
        await File.WriteAllTextAsync(script, "");
        var noPython = await OmrRunner.RunAsync(script, "x.png", _dir, pythons: [new("pc-no-such-python-1", []), new("pc-no-such-python-2", ["-3"])]);
        Assert.Equal((false, OmrResult.PythonMissing), (noPython.Ok, noPython.Code));
        Assert.Contains("python.org", noPython.Message, StringComparison.Ordinal);
    }

    [Fact]
    public async Task AScriptThatDiesWithoutAResultReportsItsLastError()
    {
        var python = await FindPythonAsync();
        if (python is null)
        {
            return;
        }

        var script = Path.Combine(_dir, "broken.py");
        await File.WriteAllTextAsync(script, "import sys\nprint('starting')\nsys.exit('boom: no module named x')\n");
        var r = await OmrRunner.RunAsync(script, "x.png", _dir, pythons: [python]);
        Assert.Equal((false, OmrResult.WrapperFailed), (r.Ok, r.Code));
        Assert.Contains("boom: no module named x", r.Message, StringComparison.Ordinal);
    }

    [Fact]
    public async Task RunsTheWrapperWithAFakeAudiverisAndCollectsEveryMovement()
    {
        var python = await FindPythonAsync();
        if (python is null)
        {
            return;
        }

        var source = Path.Combine(_dir, "song.png");
        await File.WriteAllBytesAsync(source, [0x89, 0x50, 0x4E, 0x47]);
        var output = Path.Combine(_dir, "out");
        var env = FakeAudiveris(python, new
        {
            lines = TwoMovementLog,
            files = new Dictionary<string, string> { ["{stem}.mvt1.mxl"] = "a", ["{stem}.mvt2.mxl"] = "bb", ["{stem}.omr"] = "book" },
        });
        var progress = new List<OmrProgress>();
        var r = await OmrRunner.RunAsync(Path.Combine(ToolsDir, "omr.py"), source, output, new SyncProgress(progress.Add), [python], env);

        Assert.True(r.Ok, r.Message);
        Assert.Equal("ok", r.Code);
        Assert.Equal([1, 2], r.Outputs.Select(o => o.Movement));
        Assert.All(r.Outputs, o => Assert.True(File.Exists(o.Path)));
        Assert.Equal(Path.Combine(output, "song.omr"), r.Book);
        Assert.Equal(2, r.Sheets);
        Assert.Single(r.Warnings);
        Assert.Empty(r.Errors);
        Assert.NotEmpty(progress);
        Assert.Equal(progress.Select(p => p.Fraction).Order(), progress.Select(p => p.Fraction));
    }

    [Fact]
    public async Task AFailedRecognitionIsFatalAndCarriesTheFriendlyError()
    {
        var python = await FindPythonAsync();
        if (python is null)
        {
            return;
        }

        var source = Path.Combine(_dir, "blank.png");
        await File.WriteAllBytesAsync(source, [0x89, 0x50, 0x4E, 0x47]);
        var env = FakeAudiveris(python, new
        {
            lines = NoStaffLog,
            exit = 1,
        });
        var r = await OmrRunner.RunAsync(Path.Combine(ToolsDir, "omr.py"), source, Path.Combine(_dir, "out"), pythons: [python], environment: env);
        Assert.Equal((false, "failed"), (r.Ok, r.Code));
        Assert.Empty(r.Outputs);
        Assert.Contains(r.Errors, e => e.Contains("no staff lines", StringComparison.OrdinalIgnoreCase));
    }

    [Fact]
    public async Task AStepTimeoutIsReportedAndALongerLimitIsPassedToAudiveris()
    {
        var python = await FindPythonAsync();
        if (python is null)
        {
            return;
        }

        var source = Path.Combine(_dir, "page.png");
        await File.WriteAllBytesAsync(source, [0x89, 0x50, 0x4E, 0x47]);
        var env = FakeAudiveris(python, new { step_timeout = 200 });
        var script = Path.Combine(ToolsDir, "omr.py");

        var late = await OmrRunner.RunAsync(script, source, Path.Combine(_dir, "a"), pythons: [python], environment: env, stepTimeout: 180);
        Assert.Equal((false, OmrResult.StepTimeout, new OmrStepTimeout(180, "BEAMS")), (late.Ok, late.Code, late.TimedOut));

        var longer = await OmrRunner.RunAsync(script, source, Path.Combine(_dir, "b"), pythons: [python], environment: env, stepTimeout: 360);
        Assert.NotEqual(OmrResult.StepTimeout, longer.Code);
        Assert.Contains("org.audiveris.omr.Main.sheetStepTimeOut=360", await File.ReadAllTextAsync(Path.Combine(_dir, "b", "argv.json")), StringComparison.Ordinal);
    }

    [Fact]
    public async Task MissingAudiverisComesBackAsAnInstallHint()
    {
        var python = await FindPythonAsync();
        if (python is null)
        {
            return;
        }

        var source = Path.Combine(_dir, "song.pdf");
        await File.WriteAllBytesAsync(source, [0x25, 0x50, 0x44, 0x46]);
        var env = new Dictionary<string, string?> { ["AUDIVERIS"] = Path.Combine(_dir, "nowhere", "Audiveris.exe") };
        var r = await OmrRunner.RunAsync(Path.Combine(ToolsDir, "omr.py"), source, Path.Combine(_dir, "out"), pythons: [python], environment: env);
        Assert.Equal((false, "audiveris-missing"), (r.Ok, r.Code));
        Assert.Contains("github.com/Audiveris/audiveris/releases", r.Message, StringComparison.Ordinal);
    }

    [Fact]
    public async Task CancellingKillsTheRunAndAudiveris()
    {
        var python = await FindPythonAsync();
        if (python is null)
        {
            return;
        }

        var source = Path.Combine(_dir, "slow.png");
        await File.WriteAllBytesAsync(source, [0x89, 0x50, 0x4E, 0x47]);
        var env = FakeAudiveris(python, new { lines = LoadLog, sleep = 60 });
        using var cancel = new CancellationTokenSource();
        var started = new TaskCompletionSource();
        var timer = Stopwatch.StartNew();
        var run = OmrRunner.RunAsync(Path.Combine(ToolsDir, "omr.py"), source, Path.Combine(_dir, "out"), new SyncProgress(_ => started.TrySetResult()), [python], env, cancel: cancel.Token);
        await started.Task.WaitAsync(TimeSpan.FromSeconds(30));
        await cancel.CancelAsync();
        var r = await run.WaitAsync(TimeSpan.FromSeconds(30));
        Assert.Equal((false, OmrResult.Cancelled), (r.Ok, r.Code));
        Assert.True(timer.Elapsed < TimeSpan.FromSeconds(50));
    }

    [Fact]
    public void TheSidecarKeepsCatalogFieldsAndRoundTrips()
    {
        var score = Path.Combine(_dir, "Twinkle.musicxml");
        var meta = new ScoreMeta
        {
            Title = new("小星星", "Twinkle"),
            Level = 1,
            Tags = ScoreMeta.ParseTags("Folk, 儿歌, Hands  Together，kids;folk, -x_y-"),
            Origin = "omr",
            Book = @"C:\o\twinkle.omr",
            Export = @"C:\o\twinkle.mxl",
        };
        meta.Save(score);

        Assert.Equal(Path.Combine(_dir, "Twinkle.meta.json"), ScoreMeta.PathFor(score));
        using var json = JsonDocument.Parse(File.ReadAllText(ScoreMeta.PathFor(score)));
        Assert.Equal("小星星", json.RootElement.GetProperty("title").GetProperty("zh").GetString());
        Assert.Equal("imported", json.RootElement.GetProperty("source").GetString());
        Assert.Equal(["folk", "hands-together", "kids", "x-y"], meta.Tags);

        var loaded = ScoreMeta.Load(score)!;
        Assert.Equal(meta.Title, loaded.Title);
        Assert.Equal(meta.Tags, loaded.Tags);
        Assert.Equal((1, "omr", meta.Book, meta.Export), (loaded.Level!.Value, loaded.Origin, loaded.Book, loaded.Export));

        new ScoreMeta { Title = new("", "") }.Save(score);
        Assert.Null(ScoreMeta.Load(score)!.Level);
        Assert.Throws<ArgumentOutOfRangeException>(() => new ScoreMeta { Level = 7 }.Save(score));
        File.WriteAllText(ScoreMeta.PathFor(score), "{broken");
        Assert.Null(ScoreMeta.Load(score));
        Assert.Null(ScoreMeta.Load(Path.Combine(_dir, "none.musicxml")));

        Assert.Equal("小星星 · Twinkle", new BilingualTitle("小星星", "Twinkle").Display("f"));
        Assert.Equal("Twinkle", new BilingualTitle(" ", "Twinkle").Display("f"));
        Assert.Equal("f", new BilingualTitle("", "").Display("f"));
    }

    [Fact]
    public void FindsExternalEditorsFromTheVariableOrTheUsualInstallFolders()
    {
        var vars = new Dictionary<string, string?> { ["ProgramFiles"] = @"C:\PF", ["LOCALAPPDATA"] = @"C:\L" };
        var files = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        string? Env(string name) => vars.GetValueOrDefault(name);
        bool Exists(string path) => files.Contains(path);

        Assert.Null(ExternalEditors.FindMuseScore(Env, Exists));
        files.Add(@"C:\PF\MuseScore 3\bin\MuseScore3.exe");
        Assert.Equal(@"C:\PF\MuseScore 3\bin\MuseScore3.exe", ExternalEditors.FindMuseScore(Env, Exists));
        files.Add(@"C:\PF\MuseScore 4\bin\MuseScore4.exe");
        Assert.Equal(@"C:\PF\MuseScore 4\bin\MuseScore4.exe", ExternalEditors.FindMuseScore(Env, Exists));

        files.Add(@"C:\L\Programs\Audiveris\Audiveris.exe");
        Assert.Equal(@"C:\L\Programs\Audiveris\Audiveris.exe", ExternalEditors.FindAudiveris(null, Env, Exists));
        files.Add(@"D:\old\Audiveris.exe");
        Assert.Equal(@"D:\old\Audiveris.exe", ExternalEditors.FindAudiveris(@"D:\old\Audiveris.exe", Env, Exists));
        Assert.Equal(@"C:\L\Programs\Audiveris\Audiveris.exe", ExternalEditors.FindAudiveris(@"D:\gone\Audiveris.exe", Env, Exists));

        // An explicit variable wins and may name the folder; one that points nowhere does not fall back.
        files.Add(@"E:\ms\MuseScore4.exe");
        vars["MUSESCORE"] = "\"E:\\ms\"";
        Assert.Equal(@"E:\ms\MuseScore4.exe", ExternalEditors.FindMuseScore(Env, Exists));
        vars["AUDIVERIS"] = @"E:\nowhere";
        Assert.Null(ExternalEditors.FindAudiveris(null, Env, Exists));
    }

    /// <summary>A Python 3.10+ to run the wrapper with, or null (the test is then skipped as passing: CI has one).</summary>
    internal static async Task<PythonCommand?> FindPythonAsync()
    {
        foreach (var python in PythonCommand.Candidates)
        {
            try
            {
                var start = new ProcessStartInfo(python.File) { RedirectStandardOutput = true, RedirectStandardError = true, UseShellExecute = false, CreateNoWindow = true };
                foreach (var a in python.Arguments.Concat(["-c", "import sys; print(sys.executable if sys.version_info >= (3, 10) else '')"]))
                {
                    start.ArgumentList.Add(a);
                }

                using var p = Process.Start(start)!;
                var exe = (await p.StandardOutput.ReadToEndAsync()).Trim();
                await p.WaitForExitAsync();
                if (p.ExitCode == 0 && exe.Length > 0)
                {
                    return new PythonCommand(exe, []);
                }
            }
            catch (System.ComponentModel.Win32Exception)
            {
                // Not this one.
            }
        }

        return null;
    }

    /// <summary>AUDIVERIS pointing at a .cmd that runs tools/omr/tests/fake_audiveris.py with <paramref name="scenario"/>.</summary>
    private Dictionary<string, string?> FakeAudiveris(PythonCommand python, object scenario)
    {
        var shim = Path.Combine(_dir, "Audiveris.cmd");
        File.WriteAllText(shim, $"@\"{python.File}\" \"{Path.Combine(ToolsDir, "tests", "fake_audiveris.py")}\" %*\r\n", Encoding.ASCII);
        return new() { ["AUDIVERIS"] = shim, ["FAKE_AUDIVERIS"] = JsonSerializer.Serialize(scenario) };
    }

    /// <summary>Reports on the calling thread, unlike <see cref="Progress{T}"/>, so the list is complete when the run returns.</summary>
    private sealed class SyncProgress(Action<OmrProgress> report) : IProgress<OmrProgress>
    {
        public void Report(OmrProgress value) => report(value);
    }
}
