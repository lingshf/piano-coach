using PianoCoach.Practice;
using PianoCoach.Score;

namespace PianoCoach.Tests;

/// <summary>Switching scores (W8): only the latest selection commits, the current score keeps practising until then, and input waits while loading.</summary>
public class ScoreSelectionTests
{
    private sealed record Doc(string Name);

    // How the app routes a played note: graded only when a score is loaded and no other is loading.
    private static GradeResult? Play(ScoreSelection<Doc> selection, PracticeSession session, int pitch) =>
        selection.Loading ? null : session.Play(pitch, 0);

    private static PracticeSession Session() => new([new PracticeEvent(1, 1, [60]), new PracticeEvent(1, 2, [62])]);

    [Fact]
    public async Task ADelayedLoadHoldsInputAndKeepsTheCurrentScore()
    {
        var selection = new ScoreSelection<Doc>();
        Assert.Equal(SelectOutcome.Loaded, await selection.SelectAsync("a", () => Task.FromResult(new Doc("A"))));
        var session = Session();

        var slow = new TaskCompletionSource<Doc>();
        var loading = selection.SelectAsync("b", () => slow.Task);
        Assert.True(selection.Loading);
        Assert.Null(Play(selection, session, 60));
        Assert.Equal(0, session.CurrentIndex);
        Assert.Equal("A", selection.Current!.Name);

        slow.SetResult(new Doc("B"));
        Assert.Equal(SelectOutcome.Loaded, await loading);
        Assert.Equal(("B", "b"), (selection.Current!.Name, selection.CurrentKey));
        Assert.False(selection.Loading);
    }

    [Fact]
    public async Task AFailedLoadKeepsTheCurrentScoreAndPractice()
    {
        var selection = new ScoreSelection<Doc>();
        await selection.SelectAsync("a", () => Task.FromResult(new Doc("A")));
        var session = Session();
        Assert.Equal(GradeResult.EventCompleted, Play(selection, session, 60));

        var failing = new TaskCompletionSource<Doc>();
        var loading = selection.SelectAsync("b", () => failing.Task);
        Assert.Null(Play(selection, session, 62));
        failing.SetException(new IOException("gone"));
        await Assert.ThrowsAsync<IOException>(() => loading);

        Assert.Equal(("A", "a"), (selection.Current!.Name, selection.CurrentKey));
        Assert.False(selection.Loading);
        Assert.Equal(GradeResult.PassCompleted, Play(selection, session, 62));

        // Putting the selection back to the loaded score changes nothing.
        Assert.Equal(SelectOutcome.Unchanged, await selection.SelectAsync("a", () => throw new InvalidOperationException()));
    }

    [Fact]
    public async Task OnlyTheLatestSelectionCommits()
    {
        var selection = new ScoreSelection<Doc>();
        var first = new TaskCompletionSource<Doc>();
        var second = new TaskCompletionSource<Doc>();
        var b = selection.SelectAsync("b", () => first.Task);
        var c = selection.SelectAsync("c", () => second.Task);

        second.SetResult(new Doc("C"));
        Assert.Equal(SelectOutcome.Loaded, await c);
        first.SetResult(new Doc("B"));
        Assert.Equal(SelectOutcome.Stale, await b);
        Assert.Equal("C", selection.Current!.Name);

        // A stale load's error is dropped too.
        var third = new TaskCompletionSource<Doc>();
        var d = selection.SelectAsync("d", () => third.Task);
        Assert.Equal(SelectOutcome.Unchanged, await selection.SelectAsync("c", () => throw new InvalidOperationException()));
        Assert.False(selection.Loading);
        third.SetException(new IOException("late"));
        Assert.Equal(SelectOutcome.Stale, await d);
        Assert.Equal("C", selection.Current!.Name);
    }

    [Fact]
    public async Task ClosingDiscardsLoadsInFlight()
    {
        var selection = new ScoreSelection<Doc>();
        var slow = new TaskCompletionSource<Doc>();
        var loading = selection.SelectAsync("a", () => slow.Task);
        selection.Close();
        Assert.False(selection.Loading);
        slow.SetResult(new Doc("A"));
        Assert.Equal(SelectOutcome.Stale, await loading);
        Assert.Null(selection.Current);
        Assert.Equal(SelectOutcome.Stale, await selection.SelectAsync("b", () => Task.FromResult(new Doc("B"))));
    }
}
