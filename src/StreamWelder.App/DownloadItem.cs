using System.Diagnostics;

namespace StreamWelder;

public sealed class DownloadItem
{
    public static bool UseHungarian { get; set; }
    public required string Url { get; set; }
    public required string Name { get; set; }
    public required string Type { get; set; }
    public DateTime AddedAt { get; set; } = DateTime.Now;
    public string State { get; set; } = "Queued";
    public string ProgressText { get; set; } = "Queued";
    public string Title { get; set; } = "";
    public string Referer { get; set; } = "";
    public string Origin { get; set; } = "";
    public string UserAgent { get; set; } = "";
    public string CookieHeader { get; set; } = "";
    public int Threads { get; set; } = 20;
    public Process? Process { get; set; }
    public string? LogPath { get; set; }
    public string? OutputFile { get; set; }
    public string? WorkDirectory { get; set; }
    public string? TempRootDirectory { get; set; }
    public DateTime StartedAt { get; set; }
    public long LastBytes { get; set; }
    public long TotalBytes { get; set; }
    public long CompletedBytes { get; set; }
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
        "Queued" => $"{(UseHungarian ? "VÁRAKOZIK" : "QUEUED")} | {Type} | {Name}",
        "Downloading" => $"{(UseHungarian ? "LETÖLTÉS" : "DOWNLOADING")} | {ProgressText} | {Name}",
        "Completed" => $"{(UseHungarian ? "KÉSZ" : "COMPLETED")} | {Name} | {(UseHungarian ? "Befejezve" : "Finished")}",
        "Failed" => $"{(UseHungarian ? "HIBA" : "FAILED")} | {Name} | {ProgressText}",
        "Cancelled" => $"{(UseHungarian ? "MEGSZAKÍTVA" : "CANCELLED")} | {Name}",
        _ => $"{State} | {Type} | {Name}"
    };
}