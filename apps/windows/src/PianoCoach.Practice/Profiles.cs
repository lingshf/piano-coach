using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;

namespace PianoCoach.Practice;

public enum ProfileMode
{
    Kid,
    Adult,
}

/// <summary>
/// A local player profile (W16): a nickname, a preset avatar and a mode. No real name, birthday or contact details are kept.
/// Each profile has its own history file, and with it its own stars, streak and daily-goal progress.
/// <see cref="HiddenLevels"/> are the levels (1..6) the parent hid from the kid's shelves (docs/ux.md); null or empty hides none.
/// </summary>
public sealed record Profile(string Id, string Name, string Avatar, ProfileMode Mode, int DailyGoalMinutes, IReadOnlyList<int>? HiddenLevels = null)
{
    /// <summary>The hidden levels, ascending; empty when none are hidden.</summary>
    [System.Text.Json.Serialization.JsonIgnore]
    public IReadOnlyList<int> Hidden => HiddenLevels ?? [];

    public bool Equals(Profile? other) =>
        other is not null && (Id, Name, Avatar, Mode, DailyGoalMinutes) == (other.Id, other.Name, other.Avatar, other.Mode, other.DailyGoalMinutes)
        && Hidden.SequenceEqual(other.Hidden);

    public override int GetHashCode() => HashCode.Combine(Id, Name, Avatar, Mode, DailyGoalMinutes, Hidden.Count);
}

/// <summary>Profile rules: at most <see cref="MaxProfiles"/> on this PC, unique nicknames, avatars from <see cref="Avatars"/>.</summary>
public static partial class Profiles
{
    public const int MaxProfiles = 6;
    public const int MaxNameLength = 20;
    public const int KidGoalMinutes = 10;
    public const int AdultGoalMinutes = 20;

    /// <summary>The profile that keeps the history from before profiles existed.</summary>
    public const string DefaultId = "default";
    public const string DefaultName = "Me";

    /// <summary>Preset avatars (animals and faces); a profile cannot use anything else.</summary>
    public static readonly IReadOnlyList<string> Avatars = ["🐱", "🐶", "🐰", "🐼", "🦊", "🐸", "🐯", "🐵", "🐧", "🐨", "🙂", "😎"];

    public static int DefaultGoal(ProfileMode mode) => mode == ProfileMode.Kid ? KidGoalMinutes : AdultGoalMinutes;

    private const int Version = 1;

    private static readonly JsonSerializerOptions Json = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        Converters = { new JsonStringEnumConverter() },
        RespectNullableAnnotations = true,
        RespectRequiredConstructorParameters = true,
    };

    [GeneratedRegex("^[a-z0-9]{1,32}$")]
    private static partial Regex IdPattern();

    /// <summary>The nickname as kept: trimmed; throws <see cref="ArgumentException"/> if it is empty, too long or has control characters.</summary>
    public static string CleanName(string? name)
    {
        var clean = name?.Trim() ?? "";
        if (clean.Length == 0)
        {
            throw new ArgumentException("Give the profile a nickname.", nameof(name));
        }

        if (clean.Length > MaxNameLength || clean.Any(char.IsControl))
        {
            throw new ArgumentException($"A nickname has at most {MaxNameLength} letters.", nameof(name));
        }

        return clean;
    }

    public static bool IsValid(Profile p) =>
        IdPattern().IsMatch(p.Id) && p.Name is not null && p.Name == p.Name.Trim() && p.Name.Length is >= 1 and <= MaxNameLength
        && !p.Name.Any(char.IsControl) && Avatars.Contains(p.Avatar) && Enum.IsDefined(p.Mode) && p.DailyGoalMinutes is >= 1 and <= 240
        && p.Hidden.All(l => l is >= 1 and <= 6) && p.Hidden.SequenceEqual(p.Hidden.Distinct().Order());

    /// <summary>A list the app can keep: 1 to <see cref="MaxProfiles"/> valid profiles with unique ids and nicknames.</summary>
    public static bool IsValidList(IReadOnlyList<Profile> list) =>
        list.Count is >= 1 and <= MaxProfiles && list.All(IsValid)
        && list.Select(p => p.Id).Distinct().Count() == list.Count
        && list.Select(p => p.Name).Distinct(StringComparer.CurrentCultureIgnoreCase).Count() == list.Count;

    /// <summary><paramref name="list"/> plus a new profile; throws <see cref="ArgumentException"/> if it is full or the nickname is taken or invalid.</summary>
    public static IReadOnlyList<Profile> Add(IReadOnlyList<Profile> list, string id, string name, string avatar, ProfileMode mode)
    {
        if (list.Count >= MaxProfiles)
        {
            throw new ArgumentException($"This PC already has {MaxProfiles} profiles. Delete one first.", nameof(list));
        }

        return Checked([.. list, new Profile(id, CleanName(name), avatar, mode, DefaultGoal(mode))], name);
    }

    /// <summary>The list with profile <paramref name="id"/> renamed, given a new avatar or mode (its daily goal follows a mode change).</summary>
    public static IReadOnlyList<Profile> Change(IReadOnlyList<Profile> list, string id, string name, string avatar, ProfileMode mode)
    {
        var old = list.SingleOrDefault(p => p.Id == id) ?? throw new ArgumentException("That profile no longer exists.", nameof(id));
        var goal = old.Mode == mode ? old.DailyGoalMinutes : DefaultGoal(mode);
        return Checked([.. list.Select(p => p.Id == id ? p with { Name = CleanName(name), Avatar = avatar, Mode = mode, DailyGoalMinutes = goal } : p)], name);
    }

    /// <summary>The list with the levels (1..6) profile <paramref name="id"/> keeps off the kid shelves set to <paramref name="levels"/>.</summary>
    public static IReadOnlyList<Profile> HideLevels(IReadOnlyList<Profile> list, string id, IEnumerable<int> levels)
    {
        var old = list.SingleOrDefault(p => p.Id == id) ?? throw new ArgumentException("That profile no longer exists.", nameof(id));
        var hidden = levels.Distinct().Order().ToList();
        if (hidden.Any(l => l is < 1 or > 6))
        {
            throw new ArgumentException("Levels are 1 to 6.", nameof(levels));
        }

        return Checked([.. list.Select(p => p.Id == id ? p with { HiddenLevels = hidden.Count > 0 ? hidden : null } : p)], old.Name);
    }

    /// <summary>The list without profile <paramref name="id"/>; the last profile cannot be deleted.</summary>
    public static IReadOnlyList<Profile> Remove(IReadOnlyList<Profile> list, string id)
    {
        if (list.All(p => p.Id != id))
        {
            throw new ArgumentException("That profile no longer exists.", nameof(id));
        }

        if (list.Count == 1)
        {
            throw new ArgumentException("The last profile cannot be deleted.", nameof(id));
        }

        return [.. list.Where(p => p.Id != id)];
    }

    private static IReadOnlyList<Profile> Checked(IReadOnlyList<Profile> list, string name)
    {
        var bad = list.FirstOrDefault(p => !IsValid(p));
        if (bad is not null)
        {
            throw new ArgumentException(Avatars.Contains(bad.Avatar) ? "That profile cannot be saved." : "Pick one of the avatars.", nameof(list));
        }

        if (!IsValidList(list))
        {
            throw new ArgumentException($"Another profile is already called \"{name.Trim()}\".", nameof(name));
        }

        return list;
    }

    public static string Encode(IReadOnlyList<Profile> list) => JsonSerializer.Serialize(new ProfilesDocument(Version, list), Json);

    /// <summary>The profiles in <paramref name="text"/>; throws <see cref="FormatException"/> if it is not a profiles file of this version.</summary>
    public static IReadOnlyList<Profile> Decode(string text)
    {
        ProfilesDocument? doc;
        try
        {
            doc = JsonSerializer.Deserialize<ProfilesDocument>(text, Json);
        }
        catch (JsonException e)
        {
            throw new FormatException("Not a profiles file.", e);
        }

        if (doc is null || doc.Version != Version || doc.Profiles is null || doc.Profiles.Any(p => p is null) || !IsValidList(doc.Profiles))
        {
            throw new FormatException("Not a profiles file of a known version.");
        }

        return doc.Profiles;
    }

    private sealed record ProfilesDocument(int Version, IReadOnlyList<Profile> Profiles);
}
