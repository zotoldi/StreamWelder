using System.Diagnostics;
using System.Text.RegularExpressions;

namespace StreamWelder;

internal static class DownloadEngine
{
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
            if (!File.Exists(curl)) throw new FileNotFoundException("Windows curl.exe was not found.", curl);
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
            startInfo.ArgumentList.Add(item.Url);
        }
        else
        {
            var downloader = Path.Combine(appDirectory, "N_m3u8DL-RE.exe");
            if (!File.Exists(downloader))
                throw new FileNotFoundException("N_m3u8DL-RE.exe is missing. Place it next to StreamWelder.exe.", downloader);
            startInfo.FileName = downloader;
            foreach (var arg in new[] { item.Url, "--thread-count", item.Threads.ToString(), "--auto-select", "--save-dir", saveDirectory, "--save-name", item.Name })
                startInfo.ArgumentList.Add(arg);
            AddHeader(startInfo, "Referer", item.Referer);
            AddHeader(startInfo, "Origin", item.Origin);
            AddHeader(startInfo, "User-Agent", item.UserAgent);
        }

        var process = new Process { StartInfo = startInfo, EnableRaisingEvents = true };
        if (item.Type == "M3U8")
        {
            process.OutputDataReceived += (_, e) => AppendLog(item.LogPath!, e.Data);
            process.ErrorDataReceived += (_, e) => AppendLog(item.LogPath!, e.Data);
        }
        if (!process.Start()) throw new InvalidOperationException("The download process could not be started.");
        if (item.Type == "M3U8")
        {
            process.BeginOutputReadLine();
            process.BeginErrorReadLine();
        }
        item.Process = process;
        item.State = "Downloading";
        item.ProgressText = "Starting…";
        return process;
    }

    public static long GetOutputBytes(DownloadItem item, string saveDirectory)
    {
        try
        {
            if (!string.IsNullOrWhiteSpace(item.OutputFile) && File.Exists(item.OutputFile))
                return new FileInfo(item.OutputFile).Length;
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
        name = Regex.Replace(name, "[<>:\"/\\\\|?*\\x00-\\x1F]", "_").Trim().TrimEnd('.');
        if (name.Length > 140) name = name[..140].Trim();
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

    private static void AppendLog(string path, string? line)
    {
        if (line is null) return;
        try { File.AppendAllText(path, line + Environment.NewLine); } catch { }
    }
}
