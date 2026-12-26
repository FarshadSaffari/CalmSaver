using System.Text.Json;

namespace CalmSaver.Services;

public enum UpdateStatus
{
    UpToDate,
    Available,
    Failed
}

public sealed record UpdateResult(UpdateStatus Status, string? Version = null);

/// <summary>Asks GitHub for a newer release. Runs only when the user clicks "Check for updates".</summary>
public static class UpdateService
{
    private const string ReleasesApi = "https://api.github.com/repos/FarshadSaffari/CalmSaver/releases?per_page=20";

    private static readonly HttpClient Http = CreateClient();

    public static Version CurrentVersion { get; } =
        typeof(UpdateService).Assembly.GetName().Version is { } v ? new Version(v.Major, v.Minor, v.Build) : new Version(0, 0, 0);

    public static async Task<UpdateResult> CheckAsync()
    {
        try
        {
            string json = await Http.GetStringAsync(ReleasesApi);
            Version? newer = FindNewer(json, CurrentVersion);
            return newer is null
                ? new UpdateResult(UpdateStatus.UpToDate)
                : new UpdateResult(UpdateStatus.Available, newer.ToString());
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException or JsonException or InvalidOperationException)
        {
            return new UpdateResult(UpdateStatus.Failed);
        }
    }

    /// <summary>Returns the highest published version above <paramref name="current"/>, pre-releases included.</summary>
    public static Version? FindNewer(string releasesJson, Version current)
    {
        using var doc = JsonDocument.Parse(releasesJson);
        Version? best = null;
        foreach (var release in doc.RootElement.EnumerateArray())
        {
            if (release.TryGetProperty("draft", out var draft) && draft.ValueKind == JsonValueKind.True)
            {
                continue;
            }
            if (release.TryGetProperty("tag_name", out var tag)
                && Version.TryParse(tag.GetString()?.TrimStart('v'), out var version)
                && version > (best ?? current))
            {
                best = version;
            }
        }
        return best;
    }

    private static HttpClient CreateClient()
    {
        var client = new HttpClient
        {
            Timeout = TimeSpan.FromSeconds(10),
            MaxResponseContentBufferSize = 2 * 1024 * 1024
        };
        client.DefaultRequestHeaders.UserAgent.ParseAdd("CalmSaver"); // GitHub rejects requests without one.
        return client;
    }
}
