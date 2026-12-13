using System.Diagnostics;
using System.Globalization;
using System.Text.RegularExpressions;

namespace StreamWelder;

/// <summary>
/// Owns the download queue and process lifecycle. UI layers poll Tick() on their
/// dispatcher thread; the legacy engine and its sampling algorithm remain intact.
/// </summary>
public sealed class DownloadService : IDisposable
{
    private readonly string _appDirectory;
    private readonly string _saveDirectory;
    private readonly int _parallelLimit;
    private readonly List<DownloadItem> _queued = [];
    private readonly List<DownloadItem> _active = [];
    private readonly List<DownloadItem> _finished = [];
    private bool _started;
    private bool _disposed;

    public DownloadService(string appDirectory, string saveDirectory, int parallelLimit = 3)
    {
        _appDirectory = appDirectory;
        _saveDirectory = saveDirectory;
        _parallelLimit = Math.Clamp(parallelLimit, 1, 8);
        Directory.CreateDirectory(_saveDirectory);
    }

    public event EventHandler? Changed;
    public IReadOnlyList<DownloadItem> Queued => _queued;
    public IReadOnlyList<DownloadItem> Active => _active;
    public IReadOnlyList<DownloadItem> Finished => _finished;
    public IReadOnlyList<DownloadItem> All => _queued.Concat(_active).Concat(_finished.AsEnumerable().Reverse()).ToArray();
    public bool IsRunning => _started;
    public int FailedCount { get; private set; }

    public void Enqueue(DownloadItem item)
    {
        ThrowIfDisposed();
        ArgumentNullException.ThrowIfNull(item);
        if (_queued.Concat(_active).Concat(_finished).Any(x => x.Url == item.Url))
            throw new InvalidOperationException("This URL is already in the download list.");
        _queued.Add(item);
        Changed?.Invoke(this, EventArgs.Empty);
        if (_started) StartAvailable();
    }

    public void Start()
    {
        ThrowIfDisposed();
        if (_queued.Count == 0) return;
        _started = true;
        StartAvailable();
    }

    public void Tick()
    {
        ThrowIfDisposed();
        foreach (var item in _active.ToArray())
        {
            var bytes = DownloadEngine.GetOutputBytes(item, _saveDirectory);
            var now = DateTime.Now;
            var seconds = (now - item.LastSampleAt).TotalSeconds;
            if (seconds >= 0.5)
            {
                var delta = Math.Max(0, bytes - item.LastBytes);
                SetSmoothedSpeed(item, delta / 1024d / 1024d / seconds);
                item.LastBytes = bytes;
                item.LastSampleAt = now;
            }

            var elapsed = Math.Max(0.1, (now - item.StartedAt).TotalSeconds);
            item.AverageSpeed = $"{bytes / 1024d / 1024d / elapsed:0.00} MB/s";
            string? totalText = null;
            string? percentText = null;

            if (item.Type is "MP4" or "WEBM" && item.TotalBytes > 0)
            {
                totalText = $"{item.TotalBytes / 1024d / 1024d:0.00} MB";
                percentText = $"{Math.Min(100d, bytes * 100d / item.TotalBytes):0.0}%";
            }

            if (item.Type == "M3U8")
                ParseHlsProgress(item, ref bytes, ref totalText, ref percentText);

            var downloadedText = bytes > 0 ? $"{bytes / 1024d / 1024d:0.00} MB" : "0 MB";
            var sizeText = totalText is not null ? $"{downloadedText} / {totalText}" : downloadedText;
            item.ProgressText = percentText is not null
                ? $"{percentText} | {sizeText} | {item.CurrentSpeed}"
                : $"{sizeText} | {item.CurrentSpeed} | Avg {item.AverageSpeed}";

            if (item.Process is { HasExited: true } process)
                CompleteProcess(item, process.ExitCode, bytes);
        }

        StartAvailable();
        Changed?.Invoke(this, EventArgs.Empty);
        if (_queued.Count == 0 && _active.Count == 0) _started = false;
    }

    public void Cancel(DownloadItem item)
    {
        ThrowIfDisposed();
        if (_queued.Remove(item))
        {
            item.State = "Cancelled";
            item.ProgressText = "Cancelled";
            _finished.Add(item);
        }
        else if (_active.Remove(item))
        {
            try
            {
                if (item.Process is { HasExited: false } process)
                {
                    process.Kill(true);
                    process.WaitForExit(3000);
                }
            }
            catch { }
            item.Process?.Dispose();
            item.Process = null;
            DownloadEngine.CleanupInterruptedArtifacts(item, _saveDirectory);
            item.State = "Cancelled";
            item.ProgressText = "Cancelled";
            _finished.Add(item);
            StartAvailable();
        }
        Changed?.Invoke(this, EventArgs.Empty);
    }

    public void Remove(DownloadItem item)
    {
        ThrowIfDisposed();
        if (_active.Contains(item))
            throw new InvalidOperationException("Cancel an active download before removing it.");
        _queued.Remove(item);
        _finished.Remove(item);
        Changed?.Invoke(this, EventArgs.Empty);
    }

    public void Move(DownloadItem item, int offset)
    {
        ThrowIfDisposed();
        var index = _queued.IndexOf(item);
        if (index < 0) return;
        var target = Math.Clamp(index + offset, 0, _queued.Count - 1);
        if (target == index) return;
        _queued.RemoveAt(index);
        _queued.Insert(target, item);
        Changed?.Invoke(this, EventArgs.Empty);
    }

    private void StartAvailable()
    {
        while (_started && _active.Count < _parallelLimit && _queued.Count > 0)
        {
            var item = _queued[0];
            _queued.RemoveAt(0);
            try
            {
                DownloadEngine.Start(item, _appDirectory, _saveDirectory);
                _active.Add(item);
                if (item.Type is "MP4" or "WEBM")
                    _ = DownloadEngine.ProbeTotalBytesAsync(item);
            }
            catch (Exception ex)
            {
                DownloadEngine.CleanupInterruptedArtifacts(item, _saveDirectory);
                item.State = "Failed";
                item.ProgressText = ex.Message;
                item.FailureDetails = ex.ToString();
                _finished.Add(item);
                FailedCount++;
            }
        }
    }

    private void CompleteProcess(DownloadItem item, int exitCode, long bytes)
    {
        item.Process?.Dispose();
        item.Process = null;
        _active.Remove(item);
        if (exitCode == 0 && bytes > 0)
        {
            item.CompletedBytes = bytes;
            item.State = "Completed";
            item.ProgressText = "Completed";
            if (!string.IsNullOrWhiteSpace(item.LogPath))
                try { File.Delete(item.LogPath); } catch { }
        }
        else
        {
            item.State = "Failed";
            item.ProgressText = $"Exit code {exitCode}";
            item.FailureDetails = ReadLogTail(item.LogPath);
            DownloadEngine.CleanupInterruptedArtifacts(item, _saveDirectory);
            FailedCount++;
        }
        _finished.Add(item);
        while (_finished.Count > 50) _finished.RemoveAt(0);
    }

    private static void SetSmoothedSpeed(DownloadItem item, double newSpeedMbps)
    {
        // Preserve the accepted legacy exponential moving average exactly.
        newSpeedMbps = Math.Max(0, newSpeedMbps);
        item.SmoothedSpeedMbps = item.HasSpeedSample
            ? item.SmoothedSpeedMbps * 0.65 + newSpeedMbps * 0.35
            : newSpeedMbps;
        item.HasSpeedSample = true;
        item.CurrentSpeed = $"{item.SmoothedSpeedMbps:0.00} MB/s";
    }

    private static void ParseHlsProgress(DownloadItem item, ref long bytes, ref string? totalText, ref string? percentText)
    {
        string output;
        lock (item) output = item.ConsoleBuffer;

        var speeds = Regex.Matches(output,
            @"(?<value>-?\d+(?:[.,]\d+)?)\s*(?<unit>KiB|MiB|GiB|KB|MB|GB)(?:\s*/\s*s|\s*ps)",
            RegexOptions.IgnoreCase);
        if (speeds.Count > 0)
        {
            var match = speeds[^1];
            if (double.TryParse(match.Groups["value"].Value.Replace(',', '.'), NumberStyles.Float, CultureInfo.InvariantCulture, out var value))
            {
                var unit = match.Groups["unit"].Value.ToUpperInvariant();
                var mb = unit is "KIB" or "KB" ? value / 1024d : unit is "GIB" or "GB" ? value * 1024d : value;
                SetSmoothedSpeed(item, Math.Max(0, mb));
            }
        }

        var sizes = Regex.Matches(output,
            @"(?<done>\d+(?:[.,]\d+)?)\s*(?<doneUnit>MB|GB)\s*/\s*(?<total>\d+(?:[.,]\d+)?)\s*(?<totalUnit>MB|GB)",
            RegexOptions.IgnoreCase);
        if (sizes.Count > 0)
        {
            var match = sizes[^1];
            if (double.TryParse(match.Groups["done"].Value.Replace(',', '.'), NumberStyles.Float, CultureInfo.InvariantCulture, out var done) &&
                double.TryParse(match.Groups["total"].Value.Replace(',', '.'), NumberStyles.Float, CultureInfo.InvariantCulture, out var total))
            {
                var doneUnit = match.Groups["doneUnit"].Value.ToUpperInvariant();
                var totalUnit = match.Groups["totalUnit"].Value.ToUpperInvariant();
                bytes = (long)(done * (doneUnit == "GB" ? 1024d : 1d) * 1024d * 1024d);
                totalText = $"{total * (totalUnit == "GB" ? 1024d : 1d):0.00} MB";
            }
        }

        var percents = Regex.Matches(output, @"(?<![\d.])(?<percent>\d{1,3}(?:[.,]\d+)?)\s*%");
        if (percents.Count > 0) percentText = percents[^1].Groups["percent"].Value + "%";
    }

    private static string ReadLogTail(string? path)
    {
        try
        {
            if (string.IsNullOrWhiteSpace(path) || !File.Exists(path)) return "";
            var lines = File.ReadAllLines(path);
            return string.Join(Environment.NewLine, lines.TakeLast(30));
        }
        catch { return ""; }
    }

    private void ThrowIfDisposed()
    {
        if (_disposed) throw new ObjectDisposedException(nameof(DownloadService));
    }

    public void Dispose()
    {
        if (_disposed) return;
        _started = false;
        foreach (var item in _active.ToArray())
        {
            try
            {
                if (item.Process is { HasExited: false } process)
                {
                    process.Kill(true);
                    process.WaitForExit(3000);
                }
            }
            catch { }
            item.Process?.Dispose();
            item.Process = null;
            DownloadEngine.CleanupInterruptedArtifacts(item, _saveDirectory);
            item.State = "Cancelled";
            item.ProgressText = "Cancelled";
        }
        _active.Clear();
        _disposed = true;
    }
}
