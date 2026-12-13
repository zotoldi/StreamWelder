using System.Diagnostics;
using System.Text.RegularExpressions;

namespace StreamWelder;

public static class DownloadEngine
{
    private static string Tr(string english, string hungarian) => DownloadItem.UseHungarian ? hungarian : english;

    private const string UserAgentFallback = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36";

    public static Process Start(DownloadItem item, string appDirectory, string saveDirectory)
    {
        Directory.CreateDirectory(saveDirectory);
        item.StartedAt = DateTime.Now;
        item.LastSampleAt = item.StartedAt;
        item.LastBytes = 0;
        item.CurrentSpeed = "N/A";
        item.AverageSpeed = "N/A";
        item.LogPath = Path.Combine(appDirectory, "naplo_" + Guid.NewGuid().ToString("N") + ".log");
        item.TempRootDirectory = Path.Combine(Path.GetTempPath(), "StreamWelder", Guid.NewGuid().ToString("N"));
        item.WorkDirectory = Path.Combine(item.TempRootDirectory, item.Name);
        Directory.CreateDirectory(item.TempRootDirectory);

        var startInfo = new ProcessStartInfo
        {
            WorkingDirectory = appDirectory,
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardOutput = item.Type == "M3U8",
            RedirectStandardError = item.Type == "M3U8"
        };

        if (item.Type is "MP4" or "WEBM")
        {
            var curl = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), "curl.exe");
            if (!File.Exists(curl)) throw new FileNotFoundException(Tr("Windows curl.exe was not found.", "A Windows curl.exe nem található."), curl);
            var extension = item.Type == "WEBM" ? ".webm" : ".mp4";
            item.OutputFile = GetUniquePath(saveDirectory, item.Name, extension);
            startInfo.FileName = curl;
            foreach (var arg in new[] { "--location", "--fail", "--silent", "--show-error", "--retry", "2", "--output", item.OutputFile, "--stderr", item.LogPath!, "--user-agent", string.IsNullOrWhiteSpace(item.UserAgent) ? UserAgentFallback : item.UserAgent })
                startInfo.ArgumentList.Add(arg);
            if (!string.IsNullOrWhiteSpace(item.Referer))
            {
                startInfo.ArgumentList.Add("--referer");
                startInfo.ArgumentList.Add(item.Referer);
            }
            if (!string.IsNullOrWhiteSpace(item.Origin))
            {
                startInfo.ArgumentList.Add("--header");
                startInfo.ArgumentList.Add("Origin: " + item.Origin);
            }
            else if (item.Type == "WEBM" && item.Referer.Contains("videa.hu", StringComparison.OrdinalIgnoreCase))
            {
                startInfo.ArgumentList.Add("--header");
                startInfo.ArgumentList.Add("Origin: https://videa.hu");
            }
            if (!string.IsNullOrWhiteSpace(item.CookieHeader) &&
                !item.CookieHeader.Contains('\r') && !item.CookieHeader.Contains('\n'))
            {
                startInfo.ArgumentList.Add("--header");
                startInfo.ArgumentList.Add("Cookie: " + item.CookieHeader);
            }
            else if (item.Type == "WEBM" && item.Referer.Contains("videa.hu", StringComparison.OrdinalIgnoreCase))
            {
                startInfo.ArgumentList.Add("--header");
                startInfo.ArgumentList.Add("Origin: https://videa.hu");
            }
            startInfo.ArgumentList.Add(item.Url);
        }
        else
        {
            var downloader = Path.Combine(appDirectory, "N_m3u8DL-RE.exe");
            if (!File.Exists(downloader))
                throw new FileNotFoundException(Tr("N_m3u8DL-RE.exe is missing. Place it next to StreamWelder.exe.", "Az N_m3u8DL-RE.exe nem található. Helyezd a StreamWelder.exe mellé."), downloader);
            startInfo.FileName = downloader;
            foreach (var arg in new[] { item.Url, "--thread-count", item.Threads.ToString(), "--auto-select", "--tmp-dir", item.TempRootDirectory!, "--save-dir", saveDirectory, "--save-name", item.Name })
                startInfo.ArgumentList.Add(arg);
            AddHeader(startInfo, "Referer", item.Referer);
            AddHeader(startInfo, "Origin", item.Origin);
            AddHeader(startInfo, "User-Agent", item.UserAgent);
            AddHeader(startInfo, "Cookie", item.CookieHeader);
        }

        var process = new Process { StartInfo = startInfo, EnableRaisingEvents = true };
        if (!process.Start()) throw new InvalidOperationException(Tr("The download process could not be started.", "A letöltési folyamatot nem sikerült elindítani."));
        if (item.Type == "M3U8")
        {
            _ = CaptureConsoleOutputAsync(process.StandardOutput, item.LogPath!, item);
            _ = CaptureConsoleOutputAsync(process.StandardError, item.LogPath!, item);
        }
        item.Process = process;
        item.State = "Downloading";
        item.ProgressText = DownloadItem.UseHungarian ? "Indítás…" : "Starting…";
        return process;
    }

    public static async Task ProbeTotalBytesAsync(DownloadItem item)
    {
        // Some video hosts reject HEAD, so fall back to a one-byte range request.
        try
        {
            using var handler = new HttpClientHandler { AllowAutoRedirect = true };
            using var client = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(8) };

            HttpRequestMessage CreateRequest(HttpMethod method)
            {
                var request = new HttpRequestMessage(method, item.Url);
                request.Headers.TryAddWithoutValidation("User-Agent",
                    string.IsNullOrWhiteSpace(item.UserAgent) ? UserAgentFallback : item.UserAgent);
                if (!string.IsNullOrWhiteSpace(item.Referer) && Uri.TryCreate(item.Referer, UriKind.Absolute, out var referer))
                    request.Headers.Referrer = referer;
                if (!string.IsNullOrWhiteSpace(item.Origin))
                    request.Headers.TryAddWithoutValidation("Origin", item.Origin);
                else if (item.Type == "WEBM" && item.Referer.Contains("videa.hu", StringComparison.OrdinalIgnoreCase))
                    request.Headers.TryAddWithoutValidation("Origin", "https://videa.hu");
                if (!string.IsNullOrWhiteSpace(item.CookieHeader))
                    request.Headers.TryAddWithoutValidation("Cookie", item.CookieHeader);
                return request;
            }

            long? total = null;
            using (var head = CreateRequest(HttpMethod.Head))
            using (var response = await client.SendAsync(head, HttpCompletionOption.ResponseHeadersRead))
            {
                if (response.IsSuccessStatusCode)
                    total = response.Content.Headers.ContentRange?.Length ?? response.Content.Headers.ContentLength;
            }

            if (total is null or <= 0)
            {
                using var range = CreateRequest(HttpMethod.Get);
                range.Headers.Range = new System.Net.Http.Headers.RangeHeaderValue(0, 0);
                using var response = await client.SendAsync(range, HttpCompletionOption.ResponseHeadersRead);
                total = response.Content.Headers.ContentRange?.Length;
            }

            if (total is > 0)
                item.TotalBytes = total.Value;
        }
        catch
        {
            // Progress remains byte/speed-only when the host hides its file size.
        }
    }

    public static long GetOutputBytes(DownloadItem item, string saveDirectory)
    {
        try
        {
            if (!string.IsNullOrWhiteSpace(item.OutputFile) && File.Exists(item.OutputFile))
                return new FileInfo(item.OutputFile).Length;
            if (item.Type == "M3U8" && !string.IsNullOrWhiteSpace(item.WorkDirectory) && Directory.Exists(item.WorkDirectory))
                return Directory.EnumerateFiles(item.WorkDirectory, "*", SearchOption.AllDirectories)
                    .Sum(path => { try { return new FileInfo(path).Length; } catch { return 0L; } });
            if (!Directory.Exists(saveDirectory)) return 0;
            return Directory.EnumerateFiles(saveDirectory, "*", SearchOption.AllDirectories)
                .Where(path => Path.GetFileName(path).StartsWith(item.Name, StringComparison.OrdinalIgnoreCase))
                .Where(path => File.GetLastWriteTime(path) >= item.StartedAt.AddSeconds(-3))
                .Sum(path => { try { return new FileInfo(path).Length; } catch { return 0L; } });
        }
        catch { return 0; }
    }

    public static string SafeName(string candidate, string fallback)
    {
        var name = string.IsNullOrWhiteSpace(candidate) ? fallback : candidate.Trim();

        // Strip long hexadecimal request/cache IDs accidentally prefixed to media filenames.
        name = Regex.Replace(name, @"^(?:[a-fA-F0-9]{24,})[_\-. ]+", "", RegexOptions.CultureInvariant);

        // Treat underscores and repeated separators as word spacing, not filename decoration.
        name = name.Replace('_', ' ');
        name = Regex.Replace(name, @"[<>:""/\\|?*\x00-\x1F]", " ");
        name = Regex.Replace(name, @"[. ]{2,}", " ");
        name = Regex.Replace(name, @"\s+", " ").Trim(' ', '.', '-', '_');

        if (name.Length > 140) name = name[..140].TrimEnd(' ', '.', '-', '_');
        return string.IsNullOrWhiteSpace(name) ? fallback : name;
    }

    public static void DeletePartial(DownloadItem item)
    {
        try
        {
            if (!string.IsNullOrWhiteSpace(item.OutputFile) && File.Exists(item.OutputFile))
                File.Delete(item.OutputFile);
        }
        catch { }
    }

    public static string CleanupInterruptedArtifacts(DownloadItem item, string saveDirectory)
    {
        // Remove the per-task diagnostic log from the application directory.
        try
        {
            if (!string.IsNullOrWhiteSpace(item.LogPath) && File.Exists(item.LogPath))
                File.Delete(item.LogPath);
        }
        catch { }

        DeletePartial(item);

        if (item.Type == "M3U8" && !string.IsNullOrWhiteSpace(item.TempRootDirectory))
        {
            var tempRoot = item.TempRootDirectory;
            for (var attempt = 1; attempt <= 10; attempt++)
            {
                try
                {
                    if (Directory.Exists(tempRoot))
                    {
                        foreach (var file in Directory.EnumerateFiles(tempRoot, "*", SearchOption.AllDirectories))
                        {
                            try { File.SetAttributes(file, FileAttributes.Normal); } catch { }
                        }
                        Directory.Delete(tempRoot, recursive: true);
                    }
                    try
                    {
                        var sharedTempParent = Path.GetDirectoryName(tempRoot);
                        if (!string.IsNullOrWhiteSpace(sharedTempParent) &&
                            Path.GetFileName(sharedTempParent) == "StreamWelder" &&
                            Directory.Exists(sharedTempParent) &&
                            !Directory.EnumerateFileSystemEntries(sharedTempParent).Any())
                            Directory.Delete(sharedTempParent);
                    }
                    catch { }
                    return $"Cleanup OK: deleted isolated M3U8 temp directory ({tempRoot})";
                }
                catch (Exception ex)
                {
                    if (attempt == 10)
                        return $"CLEANUP FAILED: {tempRoot} | {ex.GetType().Name}: {ex.Message}";
                    Thread.Sleep(300);
                }
            }
        }

        return "Cleanup finished.";
    }

    private static string GetUniquePath(string directory, string name, string extension)
    {
        var path = Path.Combine(directory, name + extension);
        for (var suffix = 1; File.Exists(path); suffix++)
            path = Path.Combine(directory, $"{name} ({suffix}){extension}");
        return path;
    }

    private static void AddHeader(ProcessStartInfo info, string name, string value)
    {
        if (string.IsNullOrWhiteSpace(value) || value.Contains('\r') || value.Contains('\n')) return;
        info.ArgumentList.Add("-H");
        info.ArgumentList.Add($"{name}: {value}");
    }

    // N_m3u8DL-RE refreshes its console progress using carriage returns.
    // Read raw characters so both CR- and LF-terminated updates reach the progress parser.
    private static async Task CaptureConsoleOutputAsync(StreamReader reader, string path, DownloadItem item)
    {
        var buffer = new char[1024];
        var line = new System.Text.StringBuilder();
        try
        {
            while (true)
            {
                var count = await reader.ReadAsync(buffer.AsMemory(0, buffer.Length));
                if (count == 0) break;

                // Keep raw output even when progress is redrawn without CR/LF.
                var chunk = new string(buffer, 0, count);
                lock (item)
                {
                    var combined = item.ConsoleBuffer + chunk;
                    item.ConsoleBuffer = combined.Length > 8192 ? combined[^8192..] : combined;
                }

                for (var i = 0; i < count; i++)
                {
                    var ch = buffer[i];
                    if (ch is '\r' or '\n')
                    {
                        if (line.Length > 0)
                        {
                            var outputLine = line.ToString();
                            item.LatestConsoleLine = outputLine;
                            lock (item)
                                File.AppendAllText(path, outputLine + Environment.NewLine);
                            line.Clear();
                        }
                    }
                    else
                    {
                        line.Append(ch);
                    }
                }
            }

            if (line.Length > 0)
            {
                item.LatestConsoleLine = line.ToString();
                lock (item)
                    File.AppendAllText(path, line.ToString() + Environment.NewLine);
            }
        }
        catch { }
    }
}