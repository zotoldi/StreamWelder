using System.Collections.ObjectModel;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
using CoreDownloadItem = StreamWelder.DownloadItem;
using StreamWelder;

namespace StreamWelder.WpfPrototype;

public partial class MainWindow : Window
{
    private readonly ObservableCollection<DownloadRowViewModel> _downloads = new();
    private readonly Dictionary<CoreDownloadItem, DownloadRowViewModel> _rows = new();
    private readonly DownloadService _service;
    private readonly DispatcherTimer _refreshTimer;
    private readonly string _saveDirectory;

    public ObservableCollection<DownloadRowViewModel> Downloads => _downloads;

    public MainWindow()
    {
        InitializeComponent();
        DataContext = this;

        var appDirectory = AppContext.BaseDirectory;
        _saveDirectory = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.MyVideos), "StreamWelder");
        Directory.CreateDirectory(_saveDirectory);
        _service = new DownloadService(appDirectory, _saveDirectory, parallelLimit: 3);

        _refreshTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(500) };
        _refreshTimer.Tick += (_, _) =>
        {
            try
            {
                _service.Tick();
                RefreshDownloads();
            }
            catch (Exception ex)
            {
                _refreshTimer.Stop();
                MessageBox.Show(this, ex.Message, "Download service error",
                    MessageBoxButton.OK, MessageBoxImage.Error);
            }
        };
        _refreshTimer.Start();
        Closed += (_, _) =>
        {
            _refreshTimer.Stop();
            _service.Dispose();
        };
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
        if (!Uri.TryCreate(url, UriKind.Absolute, out var uri) ||
            (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
        {
            MessageBox.Show(this, "Please enter a valid HTTP or HTTPS URL.", "Invalid URL",
                MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }

        var isVideaWebm = uri.Host.EndsWith(".videa.hu", StringComparison.OrdinalIgnoreCase) &&
                          uri.AbsolutePath.StartsWith("/static/", StringComparison.OrdinalIgnoreCase);
        var extension = Path.GetExtension(uri.AbsolutePath);
        var type = isVideaWebm ? "WEBM" : extension.ToLowerInvariant() switch
        {
            ".mp4" => "MP4",
            ".webm" => "WEBM",
            ".m3u8" => "M3U8",
            _ => ""
        };
        if (string.IsNullOrEmpty(type))
        {
            MessageBox.Show(this, "Supported formats: M3U8, MP4 and WEBM.", "Unsupported URL",
                MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }

        var leaf = Uri.UnescapeDataString(Path.GetFileName(uri.AbsolutePath));
        var name = Path.GetFileNameWithoutExtension(leaf);
        if (string.IsNullOrWhiteSpace(name) ||
            name.Equals("index", StringComparison.OrdinalIgnoreCase) ||
            name.Equals("master", StringComparison.OrdinalIgnoreCase) ||
            name.Equals("playlist", StringComparison.OrdinalIgnoreCase))
            name = $"{type.ToLowerInvariant()}_{DateTime.Now:yyyyMMdd_HHmmss_fff}";
        name = DownloadEngine.SafeName(name, "streamwelder_download");

        var item = new CoreDownloadItem
        {
            Url = url,
            Name = name,
            Type = type,
            Threads = 20
        };
        try
        {
            _service.Enqueue(item);
            UrlBox.Clear();
            RefreshDownloads();
            if (!_service.IsRunning) _service.Start();
            RefreshDownloads();
        }
        catch (Exception ex)
        {
            MessageBox.Show(this, ex.Message, "Could not add download",
                MessageBoxButton.OK, MessageBoxImage.Warning);
        }
    }

    private void StartQueue_Click(object sender, RoutedEventArgs e)
    {
        _service.Start();
        RefreshDownloads();
    }

    private void CancelSelected_Click(object sender, RoutedEventArgs e)
    {
        var selected = DownloadsList.SelectedItems.Cast<DownloadRowViewModel>().ToArray();
        foreach (var row in selected)
        {
            if (row.Item.State is "Queued" or "Downloading")
                _service.Cancel(row.Item);
        }
        RefreshDownloads();
    }

    private void SelectAll_Click(object sender, RoutedEventArgs e) => DownloadsList.SelectAll();
    private void ClearSelection_Click(object sender, RoutedEventArgs e) => DownloadsList.SelectedItems.Clear();

    private void RemoveSelected_Click(object sender, RoutedEventArgs e)
    {
        var selected = DownloadsList.SelectedItems.Cast<DownloadRowViewModel>().ToArray();
        foreach (var row in selected)
        {
            if (row.Item.State == "Downloading")
            {
                MessageBox.Show(this, "Cancel active downloads before removing them.", "Task is active",
                    MessageBoxButton.OK, MessageBoxImage.Information);
                continue;
            }
            _service.Remove(row.Item);
            _rows.Remove(row.Item);
            _downloads.Remove(row);
        }
        RefreshDownloads();
    }

    private void MoveUp_Click(object sender, RoutedEventArgs e) => MoveSelected(-1);
    private void MoveDown_Click(object sender, RoutedEventArgs e) => MoveSelected(1);

    private void MoveSelected(int direction)
    {
        var selected = DownloadsList.SelectedItems.Cast<DownloadRowViewModel>()
            .Select(x => x.Item).ToHashSet();
        if (selected.Count == 0) return;

        var ordered = _service.Queued.ToArray();
        if (direction < 0)
        {
            for (var i = 1; i < ordered.Length; i++)
                if (selected.Contains(ordered[i]) && !selected.Contains(ordered[i - 1]))
                    _service.Move(ordered[i], -1);
        }
        else
        {
            for (var i = ordered.Length - 2; i >= 0; i--)
                if (selected.Contains(ordered[i]) && !selected.Contains(ordered[i + 1]))
                    _service.Move(ordered[i], 1);
        }
        RefreshDownloads();
        foreach (var row in _downloads.Where(x => selected.Contains(x.Item)))
            DownloadsList.SelectedItems.Add(row);
    }

    private void DownloadsList_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        SelectionSummary.Text = DownloadsList.SelectedItems.Count == 0
            ? "No tasks selected"
            : $"{DownloadsList.SelectedItems.Count} selected";
    }

    private void RefreshDownloads()
    {
        var desired = _service.All.ToArray();
        var desiredSet = desired.ToHashSet();

        foreach (var stale in _downloads.Where(row => !desiredSet.Contains(row.Item)).ToArray())
        {
            _downloads.Remove(stale);
            _rows.Remove(stale.Item);
        }

        for (var i = 0; i < desired.Length; i++)
        {
            var item = desired[i];
            if (!_rows.TryGetValue(item, out var row))
            {
                row = new DownloadRowViewModel(item);
                _rows[item] = row;
                _downloads.Insert(Math.Min(i, _downloads.Count), row);
            }
            else
            {
                var currentIndex = _downloads.IndexOf(row);
                if (currentIndex != i) _downloads.Move(currentIndex, Math.Min(i, _downloads.Count - 1));
                row.Refresh();
            }
        }

        UpdateQueueSummary();
    }

    private void UpdateQueueSummary()
    {
        QueueSummary.Text = $"{_service.Queued.Count + _service.Active.Count + _service.Finished.Count} tasks  ·  {_service.Active.Count} active";
    }
}
