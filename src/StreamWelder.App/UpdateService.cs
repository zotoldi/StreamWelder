using System.IO.Compression;
using System.Net.Http.Headers;
using System.Text.Json;
using System.Security.Cryptography;

namespace StreamWelder;

internal sealed record ReleaseInfo(Version Version, string ReleaseUrl, DateTimeOffset? PublishedAt, string Notes, string AssetUrl, string AssetName, string Sha256, long AssetSize);

internal static class UpdateService
{
    private const string LatestReleaseApi = "https://api.github.com/repos/zotoldi/StreamWelder/releases/latest";
    private const long MaximumPackageBytes = 500L * 1024 * 1024;
    private const long MaximumExpandedBytes = 1024L * 1024 * 1024;
    private static readonly HttpClient Client = CreateClient(TimeSpan.FromSeconds(8));
    private static readonly HttpClient DownloadClient = CreateClient(TimeSpan.FromMinutes(15));

    public static Version CurrentVersion =>
        typeof(UpdateService).Assembly.GetName().Version ?? new Version(1, 3, 0);

    private static HttpClient CreateClient(TimeSpan timeout)
    {
        var client = new HttpClient { Timeout = timeout };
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
            uri.Scheme != Uri.UriSchemeHttps || uri.Host != "github.com")
            throw new InvalidDataException("GitHub returned an invalid release URL.");

        DateTimeOffset? publishedAt = null;
        if (root.TryGetProperty("published_at", out var published) &&
            DateTimeOffset.TryParse(published.GetString(), out var parsedDate))
            publishedAt = parsedDate;

        var expectedAssetName = $"StreamWelder-{latestVersion}-Windows-x64.zip";
        if (!root.TryGetProperty("assets", out var assets) || assets.ValueKind != JsonValueKind.Array)
            throw new InvalidDataException("The GitHub release does not contain a package asset list.");
        var asset = assets.EnumerateArray().FirstOrDefault(x =>
            string.Equals(x.TryGetProperty("name", out var name) ? name.GetString() : null, expectedAssetName, StringComparison.Ordinal));
        if (asset.ValueKind == JsonValueKind.Undefined)
            throw new InvalidDataException($"The Windows x64 package {expectedAssetName} is missing from the release.");

        var assetUrl = asset.GetProperty("browser_download_url").GetString();
        var digest = asset.TryGetProperty("digest", out var digestValue) ? digestValue.GetString() : null;
        var size = asset.TryGetProperty("size", out var sizeValue) ? sizeValue.GetInt64() : 0;
        if (string.IsNullOrWhiteSpace(assetUrl) || !Uri.TryCreate(assetUrl, UriKind.Absolute, out var assetUri) ||
            assetUri.Scheme != Uri.UriSchemeHttps || assetUri.Host != "github.com")
            throw new InvalidDataException("GitHub returned an invalid package download URL.");
        if (size <= 0 || size > MaximumPackageBytes)
            throw new InvalidDataException("The release package size is missing or exceeds the safety limit.");
        if (string.IsNullOrWhiteSpace(digest) || !digest.StartsWith("sha256:", StringComparison.OrdinalIgnoreCase) || digest.Length != 71)
            throw new InvalidDataException("The release package does not provide a valid SHA-256 digest.");

        var notes = root.TryGetProperty("body", out var body) ? body.GetString() ?? string.Empty : string.Empty;
        return new ReleaseInfo(latestVersion, uri.ToString(), publishedAt, notes, assetUri.ToString(), expectedAssetName, digest[7..].ToLowerInvariant(), size);
    }

    public static async Task<string> DownloadAndVerifyAsync(ReleaseInfo release, IProgress<long>? progress = null, CancellationToken cancellationToken = default)
    {
        var directory = Path.Combine(Path.GetTempPath(), "StreamWelder", "Updates", release.Version.ToString());
        Directory.CreateDirectory(directory);
        var destination = Path.Combine(directory, release.AssetName);
        var temporary = destination + ".download";
        try
        {
            using var response = await DownloadClient.GetAsync(release.AssetUrl, HttpCompletionOption.ResponseHeadersRead, cancellationToken);
            response.EnsureSuccessStatusCode();
            var contentLength = response.Content.Headers.ContentLength;
            if (!contentLength.HasValue || contentLength.Value != release.AssetSize || contentLength.Value <= 0 || contentLength.Value > MaximumPackageBytes)
                throw new InvalidDataException("The downloaded package size does not match the release metadata.");

            await using (var input = await response.Content.ReadAsStreamAsync(cancellationToken))
            await using (var output = new FileStream(temporary, FileMode.Create, FileAccess.Write, FileShare.None, 81920, useAsync: true))
            {
                var buffer = new byte[81920];
                long total = 0;
                while (true)
                {
                    var read = await input.ReadAsync(buffer, cancellationToken);
                    if (read == 0) break;
                    total += read;
                    if (total > MaximumPackageBytes || total > contentLength.Value)
                        throw new InvalidDataException("The downloaded package exceeded its declared size.");
                    await output.WriteAsync(buffer.AsMemory(0, read), cancellationToken);
                    progress?.Report(total);
                }
                if (total != contentLength.Value)
                    throw new InvalidDataException("The downloaded package is incomplete.");
            }

            await using var verifyStream = File.OpenRead(temporary);
            var actualHash = Convert.ToHexString(await SHA256.HashDataAsync(verifyStream, cancellationToken)).ToLowerInvariant();
            if (!CryptographicOperations.FixedTimeEquals(Convert.FromHexString(actualHash), Convert.FromHexString(release.Sha256)))
                throw new InvalidDataException("The downloaded package SHA-256 does not match the digest published by GitHub.");

            if (File.Exists(destination)) File.Delete(destination);
            File.Move(temporary, destination);
            return destination;
        }
        catch
        {
            try { if (File.Exists(temporary)) File.Delete(temporary); } catch { }
            throw;
        }
    }

    public static string ExtractAndValidate(string packagePath, Version version)
    {
        var staging = Path.Combine(Path.GetTempPath(), "StreamWelder", "Staging", version.ToString());
        if (Directory.Exists(staging)) Directory.Delete(staging, true);
        Directory.CreateDirectory(staging);

        try
        {
            using var archive = ZipFile.OpenRead(packagePath);
            if (archive.Entries.Count == 0 || archive.Entries.Count > 5000)
                throw new InvalidDataException("The update archive has an invalid number of entries.");

            long expandedBytes = 0;
            foreach (var entry in archive.Entries)
            {
                var normalized = entry.FullName.Replace('\\', '/');
                var unixFileType = (entry.ExternalAttributes >> 16) & 0xF000;
                if (unixFileType == 0xA000)
                    throw new InvalidDataException("The update archive contains a symbolic link.");
                if (string.IsNullOrWhiteSpace(normalized) || normalized.StartsWith('/') ||
                    normalized.Split('/').Any(part => part is "." or "..") ||
                    normalized.Contains(':') || normalized.Contains('\0'))
                    throw new InvalidDataException("The update archive contains an unsafe path.");

                expandedBytes = checked(expandedBytes + entry.Length);
                if (expandedBytes > MaximumExpandedBytes)
                    throw new InvalidDataException("The expanded update package exceeds the safety limit.");

                var destination = Path.GetFullPath(Path.Combine(staging, normalized.Replace('/', Path.DirectorySeparatorChar)));
                if (!destination.StartsWith(staging.TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
                    throw new InvalidDataException("The update archive contains a path outside the staging directory.");

                if (normalized.EndsWith('/')) { Directory.CreateDirectory(destination); continue; }
                Directory.CreateDirectory(Path.GetDirectoryName(destination)!);
                using var input = entry.Open();
                using var output = new FileStream(destination, FileMode.CreateNew, FileAccess.Write, FileShare.None);
                input.CopyTo(output);
            }

            if (!File.Exists(Path.Combine(staging, "StreamWelder.exe")))
                throw new InvalidDataException("The update archive does not contain StreamWelder.exe.");
            if (!File.Exists(Path.Combine(staging, "N_m3u8DL-RE.exe")))
                throw new InvalidDataException("The update archive does not contain the M3U8 download engine.");
            if (!File.Exists(Path.Combine(staging, "StreamWelder.Updater.exe")))
                throw new InvalidDataException("The update archive does not contain the updater helper.");
            return staging;
        }
        catch
        {
            try { if (Directory.Exists(staging)) Directory.Delete(staging, true); } catch { }
            throw;
        }
    }
}
