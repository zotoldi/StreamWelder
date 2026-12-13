using System.Collections.ObjectModel;
using System.ComponentModel;
using System.IO;
using System.Windows;
using System.Windows.Controls;

namespace StreamWelder.WpfPrototype;

public partial class MainWindow : Window
{
    public ObservableCollection<DownloadItem> Downloads { get; } = new();

    public MainWindow()
    {
        InitializeComponent();
        DataContext = this;
        Downloads.Add(new DownloadItem("sample_episode_01.mkv", "M3U8", 68, "1.42 / 2.08 GB", "5.26 MB/s", "Downloading"));
        Downloads.Add(new DownloadItem("documentary_part_02.mp4", "MP4", 34, "740 / 2.18 GB", "3.16 MB/s", "Downloading"));
        Downloads.Add(new DownloadItem("clip_export_1080p.webm", "WEBM", 12, "186 / 1.55 GB", "—", "Queued"));
        UpdateQueueSummary();
    }

    private void OverviewNav_Click(object sender, RoutedEventArgs e)
    {
        OverviewPage.Visibility = Visibility.Visible;
        DownloadsPage.Visibility = Visibility.Collapsed;
        OverviewNav.Background = (System.Windows.Media.Brush)FindResource("PanelAltBrush");
        OverviewNav.Foreground = (System.Windows.Media.Brush)FindResource("AccentLightBrush");
        DownloadsNav.Background = System.Windows.Media.Brushes.Transparent;
        DownloadsNav.Foreground = (System.Windows.Media.Brush)FindResource("TextBrush");
    }

    private void DownloadsNav_Click(object sender, RoutedEventArgs e)
    {
        OverviewPage.Visibility = Visibility.Collapsed;
        DownloadsPage.Visibility = Visibility.Visible;
        DownloadsNav.Background = (System.Windows.Media.Brush)FindResource("PanelAltBrush");
        DownloadsNav.Foreground = (System.Windows.Media.Brush)FindResource("AccentLightBrush");
        OverviewNav.Background = System.Windows.Media.Brushes.Transparent;
        OverviewNav.Foreground = (System.Windows.Media.Brush)FindResource("TextBrush");
    }

    private void PasteUrl_Click(object sender, RoutedEventArgs e)
    {
        if (Clipboard.ContainsText()) UrlBox.Text = Clipboard.GetText().Trim();
    }

    private void AddUrl_Click(object sender, RoutedEventArgs e)
    {
        var url = UrlBox.Text.Trim();
        if (!Uri.TryCreate(url, UriKind.Absolute, out var uri) || (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
        {
            MessageBox.Show("Please enter a valid HTTP or HTTPS URL.", "Invalid URL", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }

        var fileName = Uri.UnescapeDataString(Path.GetFileName(uri.LocalPath));
        if (string.IsNullOrWhiteSpace(fileName)) fileName = uri.Host + " download";
        var extension = Path.GetExtension(fileName).TrimStart('.').ToUpperInvariant();
        var type = extension is "MP4" or "WEBM" ? extension : "M3U8";
        Downloads.Add(new DownloadItem(fileName, type, 0, "—", "—", "Queued"));
        UrlBox.Clear();
        UpdateQueueSummary();
    }

    private void SelectAll_Click(object sender, RoutedEventArgs e) => DownloadsList.SelectAll();
    private void ClearSelection_Click(object sender, RoutedEventArgs e) => DownloadsList.SelectedItems.Clear();

    private void RemoveSelected_Click(object sender, RoutedEventArgs e)
    {
        var selected = DownloadsList.SelectedItems.Cast<DownloadItem>().ToList();
        foreach (var item in selected) Downloads.Remove(item);
        UpdateQueueSummary();
    }

    private void MoveUp_Click(object sender, RoutedEventArgs e) => MoveSelected(-1);
    private void MoveDown_Click(object sender, RoutedEventArgs e) => MoveSelected(1);

    private void MoveSelected(int direction)
    {
        var selected = DownloadsList.SelectedItems.Cast<DownloadItem>().ToHashSet();
        if (selected.Count == 0) return;
        var indices = Enumerable.Range(0, Downloads.Count).Where(i => selected.Contains(Downloads[i])).ToList();
        if (direction < 0)
        {
            foreach (var i in indices)
                if (i > 0 && !selected.Contains(Downloads[i - 1])) Downloads.Move(i, i - 1);
        }
        else
        {
            foreach (var i in indices.AsEnumerable().Reverse())
                if (i < Downloads.Count - 1 && !selected.Contains(Downloads[i + 1])) Downloads.Move(i, i + 1);
        }
        foreach (var item in selected) DownloadsList.SelectedItems.Add(item);
    }

    private void DownloadsList_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        SelectionSummary.Text = DownloadsList.SelectedItems.Count == 0
            ? "No tasks selected"
            : $"{DownloadsList.SelectedItems.Count} selected";
    }

    private void UpdateQueueSummary()
    {
        var active = Downloads.Count(x => x.Status == "Downloading");
        QueueSummary.Text = $"{Downloads.Count} tasks  ·  {active} active";
    }
}

public sealed class DownloadItem : INotifyPropertyChanged
{
    public string Name { get; }
    public string Type { get; }
    public double Progress { get; }
    public string Size { get; }
    public string Speed { get; }
    public string Status { get; }

    public DownloadItem(string name, string type, double progress, string size, string speed, string status)
    {
        Name = name;
        Type = type;
        Progress = progress;
        Size = size;
        Speed = speed;
        Status = status;
    }

    public event PropertyChangedEventHandler? PropertyChanged;
}