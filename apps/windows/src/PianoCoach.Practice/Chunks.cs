namespace PianoCoach.Practice;

/// <summary>A contiguous range of the section's events (R12.2); <see cref="From"/> and <see cref="To"/> are the written measures of its first and last event.</summary>
public sealed record Chunk(int FirstEvent, int LastEvent, int From, int To);

/// <summary>One step of a chunked session (R12.3): chunks <see cref="FirstChunk"/>…<see cref="LastChunk"/> (1-based), played as a section of its own.</summary>
public sealed record ChunkStep(int Step, int FirstChunk, int LastChunk, int FirstEvent, int LastEvent, int From, int To);

/// <summary>A reached step as saved (R12.8).</summary>
public sealed record ChunkStepRecord(int Step, int From, int To, int Passes, int CleanPasses);

/// <summary>The chunks of a saved session (R12.8): one entry per step reached; <see cref="Completed"/> is whether the goal was reached on the last step.</summary>
public sealed record ChunksRecord(IReadOnlyList<ChunkStepRecord> Steps, bool Completed);

/// <summary>Practise in chunks (spec/matching-rules.md R12).</summary>
public static class Chunks
{
    /// <summary>R12.1: the played measures as (first, last) event indices: runs of consecutive events with the same written measure and occurrence.</summary>
    public static IReadOnlyList<(int First, int Last)> PlayedMeasures(IReadOnlyList<PracticeEvent> events)
    {
        ArgumentNullException.ThrowIfNull(events);
        List<(int, int)> runs = [];
        for (var k = 0; k < events.Count;)
        {
            var end = k;
            while (end + 1 < events.Count && events[end + 1].Measure == events[k].Measure && events[end + 1].Occurrence == events[k].Occurrence)
            {
                end++;
            }

            runs.Add((k, end));
            k = end + 1;
        }

        return runs;
    }

    /// <summary>R12.2: three played measures or fewer make one chunk; otherwise two at a time, an odd one joining the last chunk.</summary>
    public static IReadOnlyList<Chunk> Of(IReadOnlyList<PracticeEvent> events)
    {
        var played = PlayedMeasures(events);
        if (played.Count == 0)
        {
            return [];
        }

        List<(int First, int Last)> ranges = [];
        if (played.Count <= 3)
        {
            ranges.Add((played[0].First, played[^1].Last));
        }
        else
        {
            for (var k = 0; k + 1 < played.Count; k += 2)
            {
                ranges.Add((played[k].First, played[k + 1].Last));
            }

            if (played.Count % 2 == 1)
            {
                ranges[^1] = (ranges[^1].First, played[^1].Last);
            }
        }

        return [.. ranges.Select(r => new Chunk(r.First, r.Last, events[r.First].Measure, events[r.Last].Measure))];
    }

    /// <summary>R12.3: chunk 1, then for each k from 2 to n chunk k alone and chunks 1…k together; 2n − 1 steps, the last the whole section.</summary>
    public static IReadOnlyList<ChunkStep> Steps(IReadOnlyList<PracticeEvent> events)
    {
        var chunks = Of(events);
        List<ChunkStep> steps = [];
        void Add(int first, int last) => steps.Add(new ChunkStep(steps.Count + 1, first, last,
            chunks[first - 1].FirstEvent, chunks[last - 1].LastEvent, chunks[first - 1].From, chunks[last - 1].To));

        if (chunks.Count > 0)
        {
            Add(1, 1);
        }

        for (var k = 2; k <= chunks.Count; k++)
        {
            Add(k, k);
            Add(1, k);
        }

        return steps;
    }

    /// <summary>R12.4: the consecutive clean passes a step needs to move on (the last step needs the goal).</summary>
    public static int Needed(int step, int stepCount, int goal) => step == stepCount ? goal : Math.Min(2, goal);
}
