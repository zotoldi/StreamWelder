using System.Diagnostics;

namespace StreamWelder;

internal sealed class DownloadItem
{
    public required string Url { get; set; }
    public required string Name { get; set; }
    public required string Type { get; set; }
    public string State { get; set; } = "Queued";
    public string ProgressText { get; set; } = "Queued";
    public string Title { get; set; } = "";
    public string Referer { get; set; } = "";
    public string Origin { get; set; } = "";
    public string UserAgent { get; set; } = "";
    public int Threads { get; set; } = 20;
    public Process? Process { get; set; }
    public string? LogPath { get; set; }
    public string? OutputFile { get; set; }
    public string? WorkDirectory { get; set; }
    public string? TempRootDirectory { get; set; }
    public DateTime StartedAt { get; set; }
    public long LastBytes { get; set; }
    public long TotalBytes { get; set; }
    public DateTime LastSampleAt { get; set; }
    public string CurrentSpeed { get; set; } = "N/A";
    public double SmoothedSpeedMbps { get; set; }
    public bool HasSpeedSample { get; set; }
    public string AverageSpeed { get; set; } = "N/A";
    public string FailureDetails { get; set; } = "";
    public string LatestConsoleLine { get; set; } = "";
    public string ConsoleBuffer { get; set; } = "";

    public override string ToString() => State switch
    {
        "Queued" => $"QUEUED | {Type} | {Name}",
        "Downloading" => $"DOWNLOADING | {ProgressText} | {Name}",
        "Completed" => $"COMPLETED | {Name} | Finished",
        "Failed" => $"FAILED | {Name} | {ProgressText}",
        "Cancelled" => $"CANCELLED | {Name}",
        _ => $"{State} | {Type} | {Name}"
    };
}
