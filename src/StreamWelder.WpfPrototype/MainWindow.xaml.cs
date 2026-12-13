using System.Collections.ObjectModel;
using System.Globalization;
using System.IO;
using System.Text.Json;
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
    private readonly BrowserBridgeService _browserBridge;
    private readonly DispatcherTimer _refreshTimer;
    private readonly string _saveDirectory;
    private readonly string _settingsPath;
    private bool _autoStartBrowserDownloads = true;
    private bool _autoStartManualDownloads;
    private bool _initializingSettings = true;
    private string? _sortColumn;
    private bool _sortAscending = true;

    public ObservableCollection<DownloadRowViewModel> Downloads => _downloads;

    public MainWindow()
    {
        InitializeComponent();
        DataContext = this;

        var appDirectory = AppContext.BaseDirectory;
        _saveDirectory = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.MyVideos), "StreamWelder");
        Directory.CreateDirectory(_saveDirectory);
        _settingsPath = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "StreamWelder", "settings.json");
        LoadSettings();
        AutoStartBrowserCheck.IsChecked = _autoStartBrowserDownloads;
        AutoStartManualCheck.IsChecked = _autoStartManualDownloads;
        _initializingSettings = false;
        _service = new DownloadService(appDirectory, _saveDirectory, parallelLimit: 3);
        try
        {
            _browserBridge = new BrowserBridgeService();
            _browserBridge.PayloadReceived += payload => Dispatcher.BeginInvoke(new Action(() => ProcessBrowserPayload(payload)));
        }
        catch (Exception ex)
        {
            _browserBridge = null!;
            MessageBox.Show(this, $"Browser integration could not start: {ex.Message}", "StreamWelder browser bridge",
                MessageBoxButton.OK, MessageBoxImage.Warning);
        }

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
            _browserBridge?.Dispose();
            _service.Dispose();
        };
        UpdateQueueSummary();
    }

    private void OverviewNav_Click(object sender, RoutedEventArgs e)
    {
        OverviewPage.Visibility = Visibility.Visible;
        DownloadsPage.Visibility = Visibility.Collapsed;
        SettingsPage.Visibility = Visibility.Collapsed;
        SettingsNav.Background = System.Windows.Media.Brushes.Transparent;
        SettingsNav.Foreground = (System.Windows.Media.Brush)FindResource("TextBrush");
        OverviewNav.Background = (System.Windows.Media.Brush)FindResource("PanelAltBrush");
        OverviewNav.Foreground = (System.Windows.Media.Brush)FindResource("AccentLightBrush");
        DownloadsNav.Background = System.Windows.Media.Brushes.Transparent;
        DownloadsNav.Foreground = (System.Windows.Media.Brush)FindResource("TextBrush");
    }

    private void DownloadsNav_Click(object sender, RoutedEventArgs e)
    {
        OverviewPage.Visibility = Visibility.Collapsed;
        DownloadsPage.Visibility = Visibility.Visible;
        SettingsPage.Visibility = Visibility.Collapsed;
        SettingsNav.Background = System.Windows.Media.Brushes.Transparent;
        SettingsNav.Foreground = (System.Windows.Media.Brush)FindResource("TextBrush");
        DownloadsNav.Background = (System.Windows.Media.Brush)FindResource("PanelAltBrush");
        DownloadsNav.Foreground = (System.Windows.Media.Brush)FindResource("AccentLightBrush");
        OverviewNav.Background = System.Windows.Media.Brushes.Transparent;
        OverviewNav.Foreground = (System.Windows.Media.Brush)FindResource("TextBrush");
    }

    private void SettingsNav_Click(object sender, RoutedEventArgs e)
    {
        OverviewPage.Visibility = Visibility.Collapsed;
        DownloadsPage.Visibility = Visibility.Collapsed;
        SettingsPage.Visibility = Visibility.Visible;
        OverviewNav.Background = System.Windows.Media.Brushes.Transparent;
        OverviewNav.Foreground = (System.Windows.Media.Brush)FindResource("TextBrush");
        DownloadsNav.Background = System.Windows.Media.Brushes.Transparent;
        DownloadsNav.Foreground = (System.Windows.Media.Brush)FindResource("TextBrush");
        SettingsNav.Background = (System.Windows.Media.Brush)FindResource("PanelAltBrush");
        SettingsNav.Foreground = (System.Windows.Media.Brush)FindResource("AccentLightBrush");
    }

    private void LoadSettings()
    {
        try
        {
            if (!File.Exists(_settingsPath)) return;
            using var document = JsonDocument.Parse(File.ReadAllText(_settingsPath));
            var root = document.RootElement;
            if (root.TryGetProperty("autoStartBrowserDownloads", out var browser) &&
                browser.ValueKind is JsonValueKind.True or JsonValueKind.False)
                _autoStartBrowserDownloads = browser.GetBoolean();
            if (root.TryGetProperty("autoStartManualDownloads", out var manual) &&
                manual.ValueKind is JsonValueKind.True or JsonValueKind.False)
                _autoStartManualDownloads = manual.GetBoolean();
        }
        catch
        {
            // Keep safe defaults if the settings file is missing or malformed.
        }
    }

    private void SaveSettings()
    {
        try
        {
            var directory = Path.GetDirectoryName(_settingsPath)!;
            Directory.CreateDirectory(directory);
            var json = JsonSerializer.Serialize(new
            {
                autoStartBrowserDownloads = _autoStartBrowserDownloads,
                autoStartManualDownloads = _autoStartManualDownloads
            }, new JsonSerializerOptions { WriteIndented = true });
            File.WriteAllText(_settingsPath, json);
        }
        catch (Exception ex)
        {
            MessageBox.Show(this, $"Could not save settings: {ex.Message}", "Settings",
                MessageBoxButton.OK, MessageBoxImage.Warning);
        }
    }

    private void AutoStartBrowser_Checked(object sender, RoutedEventArgs e)
    {
        if (_initializingSettings) return;
        _autoStartBrowserDownloads = AutoStartBrowserCheck.IsChecked == true;
        SaveSettings();
    }

    private void AutoStartManual_Checked(object sender, RoutedEventArgs e)
    {
        if (_initializingSettings) return;
        _autoStartManualDownloads = AutoStartManualCheck.IsChecked == true;
        SaveSettings();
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
            Threads = 20,
            AddedAt = DateTime.Now
        };
        try
        {
            _service.Enqueue(item);
            UrlBox.Clear();
            if (_autoStartManualDownloads) _service.Start();
            RefreshDownloads();
        }
        catch (Exception ex)
        {
            MessageBox.Show(this, ex.Message, "Could not add download",
                MessageBoxButton.OK, MessageBoxImage.Warning);
        }
    }


    private void ProcessBrowserPayload(string payload)
    {
        try
        {
            using var document = JsonDocument.Parse(payload);
            var root = document.RootElement;
            string Read(string name) => root.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.String
                ? value.GetString() ?? "" : "";

            var url = Read("url");
            if (!Uri.TryCreate(url, UriKind.Absolute, out var uri) ||
                (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
                return;

            var isVideaWebm = uri.Host.EndsWith(".videa.hu", StringComparison.OrdinalIgnoreCase) &&
                              uri.AbsolutePath.StartsWith("/static/", StringComparison.OrdinalIgnoreCase);
            var extension = Path.GetExtension(uri.AbsolutePath);
            var type = isVideaWebm ? "WEBM" : extension.ToLowerInvariant() switch
            {
                ".mp4" => "MP4",
                ".webm" => "WEBM",
                ".m3u8" => "M3U8",
                _ => Read("type")
            };
            if (type is not ("MP4" or "WEBM" or "M3U8")) return;

            var title = Read("title");
            var leaf = Uri.UnescapeDataString(Path.GetFileName(uri.AbsolutePath));
            var name = Path.GetFileNameWithoutExtension(leaf);
            if (string.IsNullOrWhiteSpace(name) || name.Equals("index", StringComparison.OrdinalIgnoreCase) ||
                name.Equals("master", StringComparison.OrdinalIgnoreCase) || name.Equals("playlist", StringComparison.OrdinalIgnoreCase))
                name = Path.GetFileNameWithoutExtension(title);
            if (string.IsNullOrWhiteSpace(name)) name = $"{type.ToLowerInvariant()}_{DateTime.Now:yyyyMMdd_HHmmss_fff}";

            var item = new CoreDownloadItem
            {
                Url = url,
                Name = DownloadEngine.SafeName(name, "streamwelder_download"),
                Type = type,
                Threads = 20,
                AddedAt = DateTime.Now,
                Title = title,
                Referer = Read("referer"),
                Origin = Read("origin"),
                UserAgent = Read("userAgent"),
                CookieHeader = Read("cookieHeader")
            };

            _service.Enqueue(item);
            if (_autoStartBrowserDownloads) _service.Start();
            RefreshDownloads();
            DownloadsNav_Click(this, new RoutedEventArgs());
        }
        catch (Exception ex)
        {
            MessageBox.Show(this, ex.Message, "Browser handoff failed", MessageBoxButton.OK, MessageBoxImage.Warning);
        }
    }

    private void Download_Click(object sender, RoutedEventArgs e)
    {
        _service.Start();
        RefreshDownloads();
    }

    private void DownloadsListHeader_Click(object sender, RoutedEventArgs e)
    {
        if (e.OriginalSource is not GridViewColumnHeader header || header.Role == GridViewColumnHeaderRole.Padding)
            return;

        var column = header.Content?.ToString() switch
        {
            "FILE NAME" => nameof(DownloadRowViewModel.Name),
            "ADDED" => nameof(DownloadRowViewModel.AddedAt),
            "TYPE" => nameof(DownloadRowViewModel.Type),
            "PROGRESS" => nameof(DownloadRowViewModel.Progress),
            "SIZE" => nameof(DownloadRowViewModel.Size),
            "SPEED" => nameof(DownloadRowViewModel.Speed),
            "STATUS" => nameof(DownloadRowViewModel.Status),
            _ => null
        };
        if (column is null) return;

        if (_sortColumn == column) _sortAscending = !_sortAscending;
        else { _sortColumn = column; _sortAscending = true; }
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
        var desired = SortDownloads(_service.All).ToArray();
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


    private IEnumerable<CoreDownloadItem> SortDownloads(IEnumerable<CoreDownloadItem> items)
    {
        if (_sortColumn is null) return items;

        return (_sortColumn, _sortAscending) switch
        {
            (nameof(DownloadRowViewModel.Name), true) => items.OrderBy(x => x.Name, StringComparer.CurrentCultureIgnoreCase),
            (nameof(DownloadRowViewModel.Name), false) => items.OrderByDescending(x => x.Name, StringComparer.CurrentCultureIgnoreCase),
            (nameof(DownloadRowViewModel.AddedAt), true) => items.OrderBy(x => x.AddedAt),
            (nameof(DownloadRowViewModel.AddedAt), false) => items.OrderByDescending(x => x.AddedAt),
            (nameof(DownloadRowViewModel.Type), true) => items.OrderBy(x => x.Type, StringComparer.CurrentCultureIgnoreCase),
            (nameof(DownloadRowViewModel.Type), false) => items.OrderByDescending(x => x.Type, StringComparer.CurrentCultureIgnoreCase),
            (nameof(DownloadRowViewModel.Progress), true) => items.OrderBy(x => ParseProgressValue(x.ProgressText)),
            (nameof(DownloadRowViewModel.Progress), false) => items.OrderByDescending(x => ParseProgressValue(x.ProgressText)),
            (nameof(DownloadRowViewModel.Size), true) => items.OrderBy(x => ParseSizeValue(x.ProgressText)),
            (nameof(DownloadRowViewModel.Size), false) => items.OrderByDescending(x => ParseSizeValue(x.ProgressText)),
            (nameof(DownloadRowViewModel.Speed), true) => items.OrderBy(x => ParseSpeedValue(x.CurrentSpeed)),
            (nameof(DownloadRowViewModel.Speed), false) => items.OrderByDescending(x => ParseSpeedValue(x.CurrentSpeed)),
            (nameof(DownloadRowViewModel.Status), true) => items.OrderBy(x => x.State, StringComparer.CurrentCultureIgnoreCase),
            (nameof(DownloadRowViewModel.Status), false) => items.OrderByDescending(x => x.State, StringComparer.CurrentCultureIgnoreCase),
            _ => items
        };
    }

    private static double ParseProgressValue(string value)
    {
        var index = value.IndexOf('%');
        if (index < 0) return 0;
        var start = value.LastIndexOf('|', index);
        return double.TryParse(value[(start < 0 ? 0 : start + 1)..index].Trim().Replace(',', '.'),
            NumberStyles.Float, CultureInfo.InvariantCulture, out var result) ? result : 0;
    }

    private static double ParseSizeValue(string value)
    {
        var parts = value.Split('|');
        var part = parts[0].Trim();
        if (part.Contains('%') && parts.Length > 1) part = parts[1].Trim();
        var tokens = part.Split(' ', StringSplitOptions.RemoveEmptyEntries);
        if (tokens.Length == 0 || !double.TryParse(tokens[0].Replace(',', '.'),
            NumberStyles.Float, CultureInfo.InvariantCulture, out var amount)) return 0;
        return tokens.Length > 1 && tokens[1].StartsWith("GB", StringComparison.OrdinalIgnoreCase)
            ? amount * 1024 : amount;
    }

    private static double ParseSpeedValue(string value)
    {
        var token = value.Split(' ', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault();
        return double.TryParse(token?.Replace(',', '.'), NumberStyles.Float,
            CultureInfo.InvariantCulture, out var result) ? result : 0;
    }

    private void UpdateQueueSummary()
    {
        QueueSummary.Text = $"{_service.Queued.Count + _service.Active.Count + _service.Finished.Count} tasks  ·  {_service.Active.Count} active";
    }
}
