namespace StreamWelder;

internal sealed class DownloadItem
{
    public required string Url { get; init; }
    public required string Name { get; init; }
    public required string Type { get; init; }
    public string State { get; set; } = "Queued";
    public string ProgressText { get; set; } = "Queued";

    public override string ToString() => State switch
    {
        "Queued" => $"QUEUED | {Type} | {Name}",
        "Downloading" => $"DOWNLOADING | {ProgressText} | {Name}",
        "Completed" => $"COMPLETED | {Name} | Finished",
        "Failed" => $"FAILED | {Name} | {ProgressText}",
        _ => $"{State} | {Type} | {Name}"
    };
}
