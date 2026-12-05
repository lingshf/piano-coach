using PianoCoach.Practice;

namespace PianoCoach.Tests;

/// <summary>Report and history times keep their hours (m:ss under an hour, h:mm:ss from one hour on).</summary>
public sealed class DurationsTests
{
    [Theory]
    [InlineData(0L, "0:00")]
    [InlineData(7_999L, "0:07")]
    [InlineData(442_000L, "7:22")]
    [InlineData(3_599_999L, "59:59")]
    [InlineData(3_600_000L, "1:00:00")]
    [InlineData(4_042_391L, "1:07:22")]
    [InlineData(36_000_000L, "10:00:00")]
    [InlineData(45_296_000L, "12:34:56")]
    [InlineData(-5_000L, "0:00")]
    public void ADurationIsShownWithItsHours(long ms, string expected) => Assert.Equal(expected, Durations.Clock(ms));
}
