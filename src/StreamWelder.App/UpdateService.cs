using System.Net.Http.Headers;
using System.Text.Json;

namespace StreamWelder;

internal sealed record ReleaseInfo(Version Version, string ReleaseUrl, DateTimeOffset? PublishedAt, string Notes);

internal static class UpdateService
{
    private const string LatestReleaseApi = "https://api.github.com/repos/zotoldi/StreamWelder/releases/latest";
    private static readonly HttpClient Client = CreateClient();

    public static Version CurrentVersion =>
        typeof(UpdateService).Assembly.GetName().Version ?? new Version(1, 3, 0);

    private static HttpClient CreateClient()
    {
        var client = new HttpClient { Timeout = TimeSpan.FromSeconds(8) };
        client.DefaultRequestHeaders.UserAgent.ParseAdd("StreamWelder-UpdateChecker/1.0");
        client.DefaultRequestHeaders.Accept.Add(new MediaTypeWithQualityHeaderValue("application/vnd.github+json"));
        return client;
    }

    public static async Task<ReleaseInfo?> CheckForUpdateAsync(CancellationToken cancellationToken = default)
    {
        using var response = await Client.GetAsync(LatestReleaseApi, HttpCompletionOption.ResponseHeadersRead, cancellationToken);
        response.EnsureSuccessStatusCode();

        await using var stream = await response.Content.ReadAsStreamAsync(cancellationToken);
        using var document = await JsonDocument.ParseAsync(stream, cancellationToken: cancellationToken);
        var root = document.RootElement;

        if (root.TryGetProperty("draft", out var draft) && draft.GetBoolean()) return null;
        if (root.TryGetProperty("prerelease", out var prerelease) && prerelease.GetBoolean()) return null;

        var tag = root.GetProperty("tag_name").GetString()?.Trim();
        if (string.IsNullOrWhiteSpace(tag)) return null;
        tag = tag.TrimStart('v', 'V');
        if (!Version.TryParse(tag, out var parsedVersion)) return null;
        var latestVersion = new Version(parsedVersion.Major, parsedVersion.Minor,
            Math.Max(0, parsedVersion.Build), Math.Max(0, parsedVersion.Revision));
        if (latestVersion <= CurrentVersion) return null;

        var releaseUrl = root.GetProperty("html_url").GetString();
        if (string.IsNullOrWhiteSpace(releaseUrl) ||
            !Uri.TryCreate(releaseUrl, UriKind.Absolute, out var uri) ||
            uri.Host != "github.com")
            throw new InvalidDataException("GitHub returned an invalid release URL.");

        DateTimeOffset? publishedAt = null;
        if (root.TryGetProperty("published_at", out var published) &&
            DateTimeOffset.TryParse(published.GetString(), out var parsedDate))
            publishedAt = parsedDate;

        var notes = root.TryGetProperty("body", out var body) ? body.GetString() ?? string.Empty : string.Empty;
        return new ReleaseInfo(latestVersion, uri.ToString(), publishedAt, notes);
    }
}
