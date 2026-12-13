using System.ComponentModel;
using System.Runtime.CompilerServices;
using CoreDownloadItem = StreamWelder.DownloadItem;

namespace StreamWelder.WpfPrototype;

public sealed class DownloadRowViewModel : INotifyPropertyChanged
{
    private readonly CoreDownloadItem _item;
    public DownloadRowViewModel(CoreDownloadItem item) => _item = item;

    public CoreDownloadItem Item => _item;
    public string Name => _item.Name;
    public string Type => _item.Type;
    public DateTime AddedAt => _item.AddedAt;
    public string AddedAtText => _item.AddedAt.ToString("yyyy-MM-dd HH:mm:ss");
    public double Progress => _item.State == "Completed" ? 100 : ParseProgress(_item.ProgressText);
    public string Size => _item.State == "Failed" ? "—"
        : _item.State == "Completed" && _item.CompletedBytes > 0 ? FormatSize(_item.CompletedBytes)
        : ParseSize(_item.ProgressText);
    public string Speed => _item.CurrentSpeed == "N/A" ? "—" : _item.CurrentSpeed;
    public string Status => _item.State;
    public string Details => string.IsNullOrWhiteSpace(_item.FailureDetails)
        ? _item.ProgressText
        : _item.FailureDetails;

    public event PropertyChangedEventHandler? PropertyChanged;

    public void Refresh()
    {
        OnPropertyChanged(nameof(Progress));
        OnPropertyChanged(nameof(Size));
        OnPropertyChanged(nameof(Speed));
        OnPropertyChanged(nameof(Status));
        OnPropertyChanged(nameof(Details));
    }

    private static string FormatSize(long bytes)
    {
        var mb = bytes / 1024d / 1024d;
        return mb >= 1024 ? $"{mb / 1024d:0.00} GB" : $"{mb:0.00} MB";
    }

    private static double ParseProgress(string value)
    {
        var separator = value.IndexOf('%');
        if (separator <= 0) return 0;
        var start = value.LastIndexOf('|', separator);
        var number = value[(start < 0 ? 0 : start + 1)..separator].Trim();
        return double.TryParse(number.Replace(',', '.'), System.Globalization.NumberStyles.Float,
            System.Globalization.CultureInfo.InvariantCulture, out var result) ? Math.Clamp(result, 0, 100) : 0;
    }

    private static string ParseSize(string value)
    {
        var parts = value.Split('|');
        if (parts.Length == 0) return value;
        return parts[0].Contains('%') && parts.Length > 1
            ? parts[1].Trim()
            : parts[0].Trim();
    }

    private void OnPropertyChanged([CallerMemberName] string? propertyName = null) =>
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(propertyName));
}