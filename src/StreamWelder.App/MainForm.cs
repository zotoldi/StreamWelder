using System.Diagnostics;
using System.Drawing;
using System.Net;
using System.Text;
using System.Text.Json;
using System.Collections.Concurrent;
using System.Text.RegularExpressions;
using System.IO.Pipes;

namespace StreamWelder;

internal sealed class MainForm : Form
{
    private static readonly Color WindowColor = Color.FromArgb(18, 15, 29);
    private static readonly Color FieldColor = Color.FromArgb(30, 25, 44);
    private static readonly Color PanelColor = Color.FromArgb(13, 11, 22);
    private static readonly Color TextColor = Color.FromArgb(245, 239, 255);
    private static readonly Color MutedColor = Color.FromArgb(190, 169, 220);
    private readonly string appDir = AppContext.BaseDirectory;
    private readonly string settingsPath;
    private readonly AppSettings settings;
    private readonly List<DownloadItem> queue = [];
    private readonly List<DownloadItem> active = [];
    private readonly List<DownloadItem> completed = [];
    private DownloadItem[] renderedQueueItems = [];
    private string[] renderedQueueDisplay = [];
    private readonly ConcurrentQueue<string> bridgeItems = new();
    private readonly ConcurrentQueue<string> uiLogItems = new();
    private readonly System.Windows.Forms.Timer downloadTimer = new() { Interval = 500 };
    private HttpListener? bridgeListener;
    private CancellationTokenSource? bridgeCancellation;
    private CancellationTokenSource? nativePipeCancellation;
    private bool runStarted;
    private int failedCount;
    private const string BridgeSecret = "56e27ddf197a950fc86787bc38b663ac76d6864f941a38cf";
    private readonly TextBox urlBox = new();
    private readonly ComboBox threads = new();
    private readonly NumericUpDown parallel = new();
    private readonly ListBox taskList = new();
    private readonly CheckBox autoStart = new();
    private readonly Label status = new();
    private readonly Label pathValue = new();
    private readonly Label stats = new();
    private readonly TextBox logBox = new();
    private readonly ProgressBar overall = new();
    private Button startButton = null!;
    private readonly ComboBox language = new();
    private readonly ComboBox duplicateBehavior = new();
    private int updateCheckRunning;
    private bool updateInstallPending;

    public MainForm()
    {
        settingsPath = Path.Combine(appDir, "StreamWelder.settings.json");
        settings = AppSettings.Load(settingsPath);
        DownloadItem.UseHungarian = settings.Language == "hu";
        Text = Tr("StreamWelder 1.4.0 – Video Downloader", "StreamWelder 1.4.0 – Videóletöltő");
        ClientSize = new Size(914, 792);
        MinimumSize = new Size(930, 830);
        StartPosition = FormStartPosition.CenterScreen;
        BackColor = WindowColor;
        ForeColor = TextColor;
        Font = new Font("Segoe UI", 9F);
        TopMost = settings.TopMost;

        var iconPath = Path.Combine(appDir, "StreamWelder.ico");
        if (File.Exists(iconPath))
        {
            try { Icon = new Icon(iconPath); } catch { }
        }

        var logoPath = Path.Combine(appDir, "StreamWelder_logo.png");
        if (File.Exists(logoPath))
        {
            try
            {
                using var image = Image.FromFile(logoPath);
                var logo = new PictureBox
                {
                    Location = new Point(22, 5), Size = new Size(70, 50),
                    SizeMode = PictureBoxSizeMode.Zoom, Image = new Bitmap(image),
                    BackColor = Color.Transparent
                };
                Controls.Add(logo);
            }
            catch { }
        }

        AddHeader();
        AddDownloadEntry();
        AddQueue();
        AddActions();
        AddStatusArea();
        CleanupStaleProgramArtifacts();
        LoadSettingsIntoControls();
        threads.SelectedIndexChanged += (_, _) => SaveSettings();
        parallel.ValueChanged += (_, _) => SaveSettings();
        RefreshQueue();
        FormClosing += OnFormClosing;
        downloadTimer.Tick += (_, _) => TickDownloads();
        downloadTimer.Start();
        StartBrowserBridge();
        StartNativeMessagingPipe();
        Shown += async (_, _) => await CheckForUpdatesAsync(userInitiated: false);
        status.Text = Tr($"Downloader: {(File.Exists(Path.Combine(appDir, "N_m3u8DL-RE.exe")) ? "M3U8 engine ready" : "M3U8 engine missing (MP4/WebM are ready)")}. Browser bridge: {(bridgeListener is null ? "offline" : "active")}.", $"Letöltő: {(File.Exists(Path.Combine(appDir, "N_m3u8DL-RE.exe")) ? "M3U8 motor kész" : "M3U8 motor hiányzik (MP4/WebM elérhető)")}. Böngészőkapcsolat: {(bridgeListener is null ? "nem aktív" : "aktív")}.");
    }

    private void AddHeader()
    {
        AddLabel("StreamWelder", 105, 13, 250, 30, 15F, true);
        AddLabel("1.4.0  |  Windows edition", 105, 38, 300, 22, 8.5F, false, MutedColor);

        var langLabel = AddLabel(Tr("Language", "Nyelv"), 610, 16, 75, 24, 8.5F, false, MutedColor);
        language.Location = new Point(685, 12);
        language.Size = new Size(125, 30);
        language.DropDownStyle = ComboBoxStyle.DropDownList;
        StyleField(language);
        language.Items.AddRange(["English", "Magyar"]);
        language.SelectedIndex = settings.Language == "hu" ? 1 : 0;
        language.SelectedIndexChanged += (_, _) =>
        {
            settings.Language = language.SelectedIndex == 1 ? "hu" : "en";
            SaveSettings();
            MessageBox.Show(
                settings.Language == "hu" ? "A magyar nyelv a következő programindításkor lép életbe." : "The language change will take effect the next time the application starts.",
                "StreamWelder", MessageBoxButtons.OK, MessageBoxIcon.Information);
        };
        Controls.Add(language);
        var github = AddButton("GitHub", 820, 12, 80, 32);
        github.Click += (_, _) => OpenUrl("https://github.com/zotoldi/StreamWelder");
    }

    private void AddDownloadEntry()
    {
        AddLabel(Tr("DIRECT VIDEO LINKS", "KÖZVETLEN VIDEÓLINKEK"), 24, 62, 790, 20, 9F, true, MutedColor);
        AddLabel(Tr("M3U8 / MP4 / WebM URL", "M3U8 / MP4 / WebM hivatkozás"), 24, 88, 500);
        urlBox.Location = new Point(24, 114);
        urlBox.Size = new Size(620, 28);
        StyleField(urlBox);
        Controls.Add(urlBox);
        var paste = AddButton(Tr("Paste", "Beillesztés"), 655, 111, 165, 32);
        paste.Click += (_, _) =>
        {
            try { if (Clipboard.ContainsText()) urlBox.Text = Clipboard.GetText(); }
            catch { }
        };

        AddLabel(Tr("Threads per video", "Szálak videónként"), 24, 153, 150);
        threads.Location = new Point(24, 178);
        threads.Size = new Size(130, 28);
        threads.DropDownStyle = ComboBoxStyle.DropDownList;
        StyleField(threads);
        threads.Items.AddRange(["10", "16", "20", "24"]);
        Controls.Add(threads);

        AddLabel(Tr("Parallel", "Párhuzamos"), 180, 153, 112);
        parallel.Location = new Point(180, 178);
        parallel.Size = new Size(90, 28);
        parallel.Minimum = 1;
        parallel.Maximum = 8;
        StyleField(parallel);
        Controls.Add(parallel);

        var add = AddButton(Tr("Add video", "Videó hozzáadása"), 300, 172, 155, 38);
        add.Click += (_, _) => AddUrl(urlBox.Text, isManual: true);
        var up = AddButton(Tr("Up", "Fel"), 470, 172, 70, 38);
        up.Click += (_, _) => MoveSelected(-1);
        var down = AddButton(Tr("Down", "Le"), 548, 172, 70, 38);
        down.Click += (_, _) => MoveSelected(1);
        var remove = AddButton(Tr("Remove task", "Feladat törlése"), 635, 172, 145, 38);
        remove.Click += (_, _) => RemoveSelected();
        var clear = AddButton(Tr("Clear queue", "Lista ürítése"), 785, 172, 105, 38);
        clear.Click += (_, _) =>
        {
            var count = completed.Count;
            completed.Clear();
            logBox.AppendText(Tr($"Cleared {count} completed tasks.\r\n", $"Törölt befejezett feladatok: {count}.\r\n"));
            RefreshQueue();
        };
    }

    private void AddQueue()
    {
        AddLabel(Tr("DOWNLOAD QUEUE  /  ACTIVE TASKS", "LETÖLTÉSI SOR  /  AKTÍV FELADATOK"), 24, 226, 420, 20, 9F, true, MutedColor);
        taskList.Location = new Point(24, 252);
        taskList.Size = new Size(876, 170);
        taskList.BackColor = PanelColor;
        taskList.ForeColor = Color.FromArgb(235, 226, 250);
        taskList.Font = new Font("Segoe UI", 9F);
        taskList.BorderStyle = BorderStyle.FixedSingle;
        taskList.DrawMode = DrawMode.OwnerDrawFixed;
        taskList.SelectionMode = SelectionMode.MultiExtended;
        taskList.ItemHeight = 27;
        taskList.DrawItem += DrawTaskItem;
        Controls.Add(taskList);

        autoStart.Text = Tr("Start automatically when a task arrives", "Automatikus indítás új feladat érkezésekor");
        autoStart.Location = new Point(24, 430);
        autoStart.Size = new Size(380, 26);
        autoStart.Checked = settings.AutoStart;
        autoStart.ForeColor = Color.FromArgb(220, 205, 240);
        autoStart.BackColor = WindowColor;
        autoStart.FlatStyle = FlatStyle.Flat;
        autoStart.CheckedChanged += (_, _) => { settings.AutoStart = autoStart.Checked; SaveSettings(); if (autoStart.Checked) StartQueue(); };
        Controls.Add(autoStart);

        AddLabel(Tr("Duplicate links", "Duplikált linkek"), 430, 430, 105, 24, 8.5F, false, MutedColor);
        duplicateBehavior.Location = new Point(535, 428);
        duplicateBehavior.Size = new Size(230, 28);
        duplicateBehavior.DropDownStyle = ComboBoxStyle.DropDownList;
        duplicateBehavior.Items.AddRange(settings.Language == "hu" ? ["Mindig kérdezzen", "Mindig engedélyezze", "Mindig utasítsa el"] : ["Ask every time", "Always allow", "Always reject"]);
        duplicateBehavior.SelectedIndex = settings.DuplicateBehavior switch { "Allow" => 1, "Reject" => 2, _ => 0 };
        StyleField(duplicateBehavior);
        duplicateBehavior.SelectedIndexChanged += (_, _) => { settings.DuplicateBehavior = duplicateBehavior.SelectedIndex switch { 1 => "Allow", 2 => "Reject", _ => "Ask" }; SaveSettings(); };
        Controls.Add(duplicateBehavior);
    }

    private void AddActions()
    {
        startButton = AddButton(Tr("START QUEUE", "SOR INDÍTÁSA"), 24, 470, 190, 42);
        startButton.BackColor = Color.FromArgb(119, 42, 190);
        startButton.FlatAppearance.BorderColor = Color.FromArgb(207, 104, 255);
        startButton.Click += (_, _) => StartQueue();

        var open = AddButton(Tr("Open folder", "Mappa megnyitása"), 225, 470, 150, 42);
        open.Click += (_, _) =>
        {
            if (Directory.Exists(settings.SaveDir))
                Process.Start(new ProcessStartInfo("explorer.exe", $"\"{settings.SaveDir}\"") { UseShellExecute = true });
        };
        var browse = AddButton(Tr("Output folder…", "Kimeneti mappa…"), 385, 470, 150, 42);
        browse.Click += (_, _) =>
        {
            using var dialog = new FolderBrowserDialog { SelectedPath = settings.SaveDir, ShowNewFolderButton = true };
            if (dialog.ShowDialog(this) == DialogResult.OK)
            {
                settings.SaveDir = dialog.SelectedPath;
                pathValue.Text = settings.SaveDir;
                SaveSettings();
            }
        };
        var topmost = AddButton(TopMost ? Tr("Always on top: ON", "Mindig felül: BE") : Tr("Always on top: OFF", "Mindig felül: KI"), 545, 470, 170, 42);
        topmost.Click += (_, _) =>
        {
            TopMost = !TopMost;
            settings.TopMost = TopMost;
            topmost.Text = TopMost ? Tr("Always on top: ON", "Mindig felül: BE") : Tr("Always on top: OFF", "Mindig felül: KI");
            SaveSettings();
        };
        var updates = AddButton(Tr("Check updates", "Frissítések"), 730, 470, 155, 42);
        updates.Click += async (_, _) => await CheckForUpdatesAsync(userInitiated: true);

        AddLabel(Tr("Output folder:", "Mentési mappa:"), 24, 518, 95, 24);
        pathValue.Text = settings.SaveDir;
        pathValue.Location = new Point(120, 518);
        pathValue.Size = new Size(780, 24);
        pathValue.ForeColor = MutedColor;
        Controls.Add(pathValue);
    }

    private void AddStatusArea()
    {
        status.Text = Tr("Initializing downloader and browser bridge…", "A letöltő és a böngészőkapcsolat indítása…");
        status.Location = new Point(24, 548);
        status.Size = new Size(876, 22);
        status.ForeColor = Color.FromArgb(202, 184, 226);
        Controls.Add(status);

        overall.Location = new Point(24, 575);
        overall.Size = new Size(876, 18);
        overall.Minimum = 0;
        overall.Maximum = 100;
        Controls.Add(overall);

        stats.Text = Tr("Queue: 0    Active: 0    Completed: 0    Errors: 0", "Várólista: 0    Aktív: 0    Kész: 0    Hibák: 0");
        stats.Location = new Point(24, 600);
        stats.Size = new Size(876, 24);
        stats.Font = new Font("Consolas", 9F);
        stats.ForeColor = Color.FromArgb(221, 190, 255);
        Controls.Add(stats);

        AddLabel(Tr("Messages / log", "Üzenetek / napló"), 24, 630, 200);
        logBox.Location = new Point(24, 654);
        logBox.Size = new Size(876, 130);
        logBox.Multiline = true;
        logBox.ReadOnly = true;
        logBox.ScrollBars = ScrollBars.Vertical;
        StyleField(logBox);
        Controls.Add(logBox);
    }

    private void AddUrl(string input, string title = "", string referer = "", string origin = "", string userAgent = "", bool isManual = false)
    {
        if (updateInstallPending)
        {
            uiLogItems.Enqueue(Tr("A software update is waiting for the download queue to finish. New links are temporarily ignored.", "A frissítés a letöltési sor befejezésére vár. Az új linkeket átmenetileg figyelmen kívül hagyjuk."));
            return;
        }
        var value = input.Trim();
        if (!Uri.TryCreate(value, UriKind.Absolute, out var uri) || uri.Scheme is not ("http" or "https") ||
            !(Regex.IsMatch(uri.AbsolutePath, @"\.(m3u8|mp4|webm)$", RegexOptions.IgnoreCase) ||
              (uri.Host.EndsWith(".videa.hu", StringComparison.OrdinalIgnoreCase) && uri.AbsolutePath.StartsWith("/static/", StringComparison.OrdinalIgnoreCase))))
        {
            MessageBox.Show(Tr("Please enter a valid HTTP(S) video URL ending in .m3u8, .mp4, or .webm.", "Adj meg egy érvényes HTTP(S) videólinket, amely .m3u8, .mp4 vagy .webm kiterjesztésű."), Tr("Invalid video URL", "Érvénytelen videólink"),
                MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return;
        }
        if (queue.Concat(active).Concat(completed).Any(x => string.Equals(x.Url, value, StringComparison.Ordinal)))
        {
            // Automatic browser handoff stays silent. Only an explicit manual add
            // follows the user's duplicate-handling preference.
            if (!isManual || settings.DuplicateBehavior == "Reject") return;
            if (settings.DuplicateBehavior == "Ask")
            {
                // Give the confirmation dialog an explicit owner. Without an owner,
                // Windows may place the modal dialog behind this TopMost main window.
                // Owning it by the main form keeps the prompt accessible above StreamWelder.
                var answer = MessageBox.Show(
                    this,
                    Tr("This link is already in the download queue. Add it again anyway?", "Ez a link már szerepel a letöltési sorban. Ennek ellenére hozzáadod még egyszer?"),
                    Tr("Duplicate link", "Duplikáció"),
                    MessageBoxButtons.YesNo, MessageBoxIcon.Question);
                if (answer != DialogResult.Yes) return;
            }
        }

        var leaf = Uri.UnescapeDataString(Path.GetFileName(uri.AbsolutePath));
        var name = Path.GetFileNameWithoutExtension(leaf);

        // Match the legacy PowerShell naming rules: prefer the browser title,
        // then a useful URL path name/ID, and only then a timestamp fallback.
        var cleanTitle = Regex.Replace(title.Trim(),
            @"(?i)(?:\s*[-_|]?\s*)?(?:\.mp4)?\s*(?:在线播放|在线观看|在线收看|视频播放)\s*$", "");
        cleanTitle = Regex.Replace(cleanTitle, @"(?i)\.mp4\s*$", "").Trim().TrimEnd('.');
        if (!string.IsNullOrWhiteSpace(cleanTitle))
        {
            name = cleanTitle;
        }
        else if (string.IsNullOrWhiteSpace(name) ||
                 Regex.IsMatch(name, @"^(index|master|playlist|manifest|media|chunklist|video|hls)$", RegexOptions.IgnoreCase))
        {
            var idMatch = Regex.Match(value, @"/videos/([^/?#]+)/", RegexOptions.IgnoreCase);
            if (idMatch.Success)
                name = idMatch.Groups[1].Value;
            else
                name = uri.AbsolutePath.EndsWith(".m3u8", StringComparison.OrdinalIgnoreCase)
                    ? $"m3u8_{DateTime.Now:yyyyMMdd_HHmmss_fff}"
                    : $"video_{DateTime.Now:yyyyMMdd_HHmmss_fff}";
        }

        if (string.IsNullOrWhiteSpace(name))
            name = uri.AbsolutePath.EndsWith(".m3u8", StringComparison.OrdinalIgnoreCase)
                ? $"m3u8_{DateTime.Now:yyyyMMdd_HHmmss_fff}"
                : $"video_{DateTime.Now:yyyyMMdd_HHmmss_fff}";
        name = DownloadEngine.SafeName(name, $"m3u8_{DateTime.Now:yyyyMMdd_HHmmss_fff}");
        var type = uri.Host.EndsWith(".videa.hu", StringComparison.OrdinalIgnoreCase) && uri.AbsolutePath.StartsWith("/static/", StringComparison.OrdinalIgnoreCase) ? "WEBM" :
            uri.AbsolutePath.EndsWith(".mp4", StringComparison.OrdinalIgnoreCase) ? "MP4" :
            uri.AbsolutePath.EndsWith(".webm", StringComparison.OrdinalIgnoreCase) ? "WEBM" : "M3U8";
        queue.Add(new DownloadItem { Url = value, Name = name, Title = title, Type = type, Threads = int.Parse(threads.SelectedItem?.ToString() ?? "20"), Referer = referer, Origin = origin, UserAgent = userAgent });
        urlBox.Clear();
        RefreshQueue();
        status.Text = Tr($"Added {type} to queue: {name}", $"Hozzáadva a várólistához ({type}): {name}");
        logBox.AppendText(Tr($"Added {type}: {name}\r\n", $"Hozzáadva ({type}): {name}\r\n"));
        if (autoStart.Checked) StartQueue();
    }

    private void MoveSelected(int direction)
    {
        var selectedQueueItems = taskList.SelectedItems
            .Cast<DownloadItem>()
            .Where(queue.Contains)
            .ToHashSet();
        if (selectedQueueItems.Count == 0) return;

        if (direction < 0)
        {
            for (var i = 1; i < queue.Count; i++)
            {
                if (selectedQueueItems.Contains(queue[i]) && !selectedQueueItems.Contains(queue[i - 1]))
                    (queue[i - 1], queue[i]) = (queue[i], queue[i - 1]);
            }
        }
        else
        {
            for (var i = queue.Count - 2; i >= 0; i--)
            {
                if (selectedQueueItems.Contains(queue[i]) && !selectedQueueItems.Contains(queue[i + 1]))
                    (queue[i], queue[i + 1]) = (queue[i + 1], queue[i]);
            }
        }

        RefreshQueue();
        taskList.ClearSelected();
        foreach (var item in selectedQueueItems)
        {
            var index = taskList.Items.IndexOf(item);
            if (index >= 0) taskList.SetSelected(index, true);
        }
    }

    private void RemoveSelected()
    {
        var selectedItems = taskList.SelectedItems.Cast<DownloadItem>().ToArray();
        if (selectedItems.Length == 0) return;

        var selectedActive = selectedItems.Where(active.Contains).ToArray();
        var cancelActive = selectedActive.Length > 0;
        if (cancelActive)
        {
            var names = string.Join("\r\n", selectedActive.Take(5).Select(x => x.Name));
            var extra = selectedActive.Length > 5 ? Tr($"\r\n…and {selectedActive.Length - 5} more", $"\r\n…és még {selectedActive.Length - 5} feladat") : "";
            var answer = MessageBox.Show(
                this,
                Tr($"Cancel {selectedActive.Length} running download(s)?\r\n{names}{extra}", $"{selectedActive.Length} folyamatban lévő letöltés megszakítása?\r\n{names}{extra}"),
                Tr("Cancel downloads", "Letöltések megszakítása"),
                MessageBoxButtons.YesNo, MessageBoxIcon.Warning);
            cancelActive = answer == DialogResult.Yes;
        }

        foreach (var selected in selectedItems)
        {
            if (queue.Remove(selected))
            {
                logBox.AppendText(Tr($"Removed from queue: {selected.Name}\r\n", $"Eltávolítva a várólistából: {selected.Name}\r\n"));
            }
            else if (cancelActive && active.Remove(selected))
            {
                try { if (selected.Process is { HasExited: false } process) { process.Kill(true); process.WaitForExit(3000); } } catch { }
                selected.Process?.Dispose();
                selected.Process = null;
                var cleanupResult = DownloadEngine.CleanupInterruptedArtifacts(selected, settings.SaveDir);
                logBox.AppendText(LocalizeCleanupResult(cleanupResult) + "\r\n");
                selected.State = "Cancelled";
                selected.ProgressText = "Cancelled";
                completed.Add(selected);
                logBox.AppendText(Tr($"Cancelled: {selected.Name}\r\n", $"Megszakítva: {selected.Name}\r\n"));
            }
            else if (completed.Remove(selected))
            {
                logBox.AppendText(Tr($"Removed from list: {selected.Name}\r\n", $"Eltávolítva a listából: {selected.Name}\r\n"));
            }
        }

        if (cancelActive) StartAvailableDownloads();
        RefreshQueue();
    }

    private void RefreshQueue()
    {
        // Rebuild the ListBox only when its item membership or order changes.
        // TickDownloads calls this every 500 ms; clearing/re-adding unchanged
        // items on every tick caused visible flicker and selection churn.
        var currentItems = queue
            .Concat(active)
            .Concat(completed.AsEnumerable().Reverse().Take(10))
            .ToArray();
        var currentDisplay = currentItems
            .Select(item => $"{item.State}\\0{item}")
            .ToArray();

        var listChanged = currentItems.Length != renderedQueueItems.Length ||
            !currentItems.SequenceEqual(renderedQueueItems);

        if (listChanged)
        {
            var selectedItems = taskList.SelectedItems.Cast<DownloadItem>().ToArray();
            taskList.BeginUpdate();
            try
            {
                taskList.Items.Clear();
                taskList.Items.AddRange(currentItems);
                renderedQueueItems = currentItems;
                renderedQueueDisplay = currentDisplay;
                foreach (var selected in selectedItems)
                {
                    var selectedIndex = taskList.Items.IndexOf(selected);
                    if (selectedIndex >= 0) taskList.SetSelected(selectedIndex, true);
                }
            }
            finally
            {
                taskList.EndUpdate();
            }
        }
        else
        {
            // Redraw only rows whose visible text or state-dependent styling changed.
            // Invalidating the entire owner-drawn ListBox every 500 ms caused
            // continuous flicker even when most rows were unchanged.
            for (var i = 0; i < currentDisplay.Length; i++)
            {
                if (i < renderedQueueDisplay.Length &&
                    string.Equals(currentDisplay[i], renderedQueueDisplay[i], StringComparison.Ordinal))
                    continue;

                taskList.Invalidate(taskList.GetItemRectangle(i));
            }
            renderedQueueDisplay = currentDisplay;
        }

        stats.Text = Tr($"Queue: {queue.Count}    Active: {active.Count}    Completed: {completed.Count(x => x.State == "Completed")}    Errors: {failedCount}", $"Várólista: {queue.Count}    Aktív: {active.Count}    Kész: {completed.Count(x => x.State == "Completed")}    Hibák: {failedCount}");
        if (active.Count > 0)
        {
            var current = string.Join("  |  ", active.Select(x => $"{x.Name}: {x.ProgressText}"));
            status.Text = Tr($"Downloading: {current}", $"Letöltés: {current}");
        }
        else if (queue.Count > 0)
        {
            status.Text = Tr($"Waiting in queue: {queue.Count}", $"Várakozik a sorban: {queue.Count}");
        }
    }

    private static void DrawTaskItem(object? sender, DrawItemEventArgs e)
    {
        if (sender is not ListBox list || e.Index < 0) return;
        var selected = (e.State & DrawItemState.Selected) == DrawItemState.Selected;
        var item = list.Items[e.Index]?.ToString() ?? string.Empty;
        var back = selected ? Color.FromArgb(66, 39, 91) : e.Index % 2 == 0 ? Color.FromArgb(17, 14, 28) : Color.FromArgb(23, 19, 36);
        var queued = list.Items[e.Index] is DownloadItem downloadItem && downloadItem.State == "Queued";
        var fore = queued ? Color.FromArgb(205, 184, 239) : Color.FromArgb(224, 216, 239);
        using var brush = new SolidBrush(back);
        using var textBrush = new SolidBrush(fore);
        e.Graphics.FillRectangle(brush, e.Bounds);
        e.Graphics.DrawString(item, list.Font, textBrush, e.Bounds.X + 9, e.Bounds.Y + 5);
        if (selected)
        {
            using var pen = new Pen(Color.FromArgb(157, 91, 207), 1);
            e.Graphics.DrawRectangle(pen, e.Bounds.X, e.Bounds.Y, e.Bounds.Width - 1, e.Bounds.Height - 1);
        }
        e.DrawFocusRectangle();
    }

    private async Task CheckForUpdatesAsync(bool userInitiated)
    {
        if (Interlocked.Exchange(ref updateCheckRunning, 1) != 0) return;
        try
        {
            var release = await UpdateService.CheckForUpdateAsync();
            if (IsDisposed || !IsHandleCreated) return;
            if (release is null)
            {
                if (userInitiated)
                    MessageBox.Show(this, Tr("You are using the latest stable version.", "A legfrissebb stabil verziót használod."), "StreamWelder", MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }

            var notes = string.IsNullOrWhiteSpace(release.Notes)
                ? Tr("No release notes were provided.", "Ehhez a kiadáshoz nem tartozik leírás.")
                : release.Notes.Trim();
            if (notes.Length > 1800) notes = notes[..1800] + "…";
            var publishedText = release.PublishedAt?.ToLocalTime().ToString("yyyy-MM-dd") ?? Tr("Unknown", "Ismeretlen");
            var sizeMb = release.AssetSize / 1024d / 1024d;
            var message = Tr(
                $"A new stable version is available: {release.Version}\r\nPublished: {publishedText}\r\nPackage size: {sizeMb:0.0} MB\r\nCurrent version: {UpdateService.CurrentVersion}\r\n\r\n{notes}\r\n\r\nDownload and install the update now?",
                $"Új stabil verzió érhető el: {release.Version}\r\nKiadás dátuma: {publishedText}\r\nCsomag mérete: {sizeMb:0.0} MB\r\nJelenlegi verzió: {UpdateService.CurrentVersion}\r\n\r\n{notes}\r\n\r\nLetöltöd és telepíted a frissítést?");
            if (MessageBox.Show(this, message, Tr("StreamWelder update available", "StreamWelder-frissítés érhető el"), MessageBoxButtons.YesNo, MessageBoxIcon.Information) == DialogResult.Yes)
                await DownloadUpdateAsync(release);
        }
        catch (Exception ex)
        {
            if (userInitiated && !IsDisposed)
                MessageBox.Show(this, Tr($"Could not check for updates:\r\n{ex.Message}", $"A frissítések keresése nem sikerült:\r\n{ex.Message}"), "StreamWelder", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
        finally
        {
            Interlocked.Exchange(ref updateCheckRunning, 0);
        }
    }

    private async Task DownloadUpdateAsync(ReleaseInfo release)
    {
        if (queue.Count > 0 || active.Count > 0)
        {
            var answer = MessageBox.Show(this,
                Tr("Downloads are still queued or running. StreamWelder will wait until every task has finished before installing the update. Start any queued tasks now?",
                   "Még vannak várakozó vagy futó letöltések. A StreamWelder megvárja az összes feladat befejezését a frissítés előtt. Elindítsa a várakozó feladatokat is?"),
                Tr("Wait for downloads", "Várakozás a letöltésekre"),
                MessageBoxButtons.YesNo, MessageBoxIcon.Information);
            if (answer != DialogResult.Yes) return;
        }

        updateInstallPending = true;
        try
        {
            if (queue.Count > 0 && !runStarted) StartQueue();
            status.Text = Tr("Waiting for all downloads to finish…", "Várakozás az összes letöltés befejezésére…");
            while (queue.Count > 0 || active.Count > 0)
            {
                if (IsDisposed || !IsHandleCreated) return;
                await Task.Delay(500);
            }

            status.Text = Tr("Downloading and verifying update package…", "Frissítőcsomag letöltése és ellenőrzése…");
            logBox.AppendText(Tr($"Downloading update {release.Version}…\r\n", $"Frissítés letöltése: {release.Version}…\r\n"));
            var progress = new Progress<long>(downloaded =>
            {
                if (IsDisposed) return;
                status.Text = Tr(
                    $"Update download: {downloaded / 1024d / 1024d:0.0} / {release.AssetSize / 1024d / 1024d:0.0} MB",
                    $"Frissítés letöltése: {downloaded / 1024d / 1024d:0.0} / {release.AssetSize / 1024d / 1024d:0.0} MB");
            });

            var packagePath = await UpdateService.DownloadAndVerifyAsync(release, progress);
            var stagingDirectory = UpdateService.ExtractAndValidate(packagePath, release.Version);
            var updaterPath = Path.Combine(stagingDirectory, "StreamWelder.Updater.exe");
            if (!File.Exists(updaterPath))
                throw new FileNotFoundException(Tr("The updater helper is missing from the verified update package.", "A frissítő segédprogram hiányzik az ellenőrzött frissítőcsomagból."), updaterPath);

            logBox.AppendText(Tr($"Verified and staged update {release.Version}. Starting updater helper…\r\n", $"A(z) {release.Version} frissítés ellenőrizve és előkészítve. Frissítő segédprogram indítása…\r\n"));
            using var updaterProcess = Process.Start(new ProcessStartInfo
            {
                FileName = updaterPath,
                WorkingDirectory = appDir,
                UseShellExecute = true,
                ArgumentList = { Environment.ProcessId.ToString(), appDir, stagingDirectory }
            }) ?? throw new InvalidOperationException(Tr(
                "Windows did not start the updater helper.",
                "A Windows nem tudta elindítani a frissítő segédprogramot."));
            status.Text = Tr("The updater is waiting for StreamWelder to close.", "A frissítő a StreamWelder bezárására vár.");
            Close();
        }
        catch (Exception ex)
        {
            updateInstallPending = false;
            if (IsDisposed) return;
            status.Text = Tr("Update installation could not be started.", "A frissítés telepítését nem sikerült elindítani.");
            logBox.AppendText(Tr($"UPDATE ERROR: {ex.Message}\r\n", $"FRISSÍTÉSI HIBA: {ex.Message}\r\n"));
            MessageBox.Show(this, Tr($"The update was not installed.\r\n{ex.Message}", $"A frissítés nem lett telepítve.\r\n{ex.Message}"), "StreamWelder", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
    }

    private string Tr(string english, string hungarian) => settings.Language == "hu" ? hungarian : english;

    private string LocalizeCleanupResult(string message)
    {
        if (settings.Language != "hu") return message;
        if (message.StartsWith("Cleanup OK:", StringComparison.Ordinal))
            return message.Replace("Cleanup OK:", "Takarítás rendben:", StringComparison.Ordinal)
                .Replace("deleted isolated M3U8 temp directory", "elkülönített M3U8 ideiglenes mappa törölve", StringComparison.Ordinal);
        if (message.StartsWith("CLEANUP FAILED:", StringComparison.Ordinal))
            return message.Replace("CLEANUP FAILED:", "TAKARÍTÁSI HIBA:", StringComparison.Ordinal);
        return message == "Cleanup finished." ? "Takarítás befejezve." : message;
    }

    private Label AddLabel(string text, int x, int y, int width, int height = 24, float size = 9F, bool bold = false, Color? color = null)
    {
        var label = new Label
        {
            Text = text, Location = new Point(x, y), Size = new Size(width, height),
            ForeColor = color ?? TextColor, BackColor = Color.Transparent,
            Font = new Font("Segoe UI", size, bold ? FontStyle.Bold : FontStyle.Regular)
        };
        Controls.Add(label);
        return label;
    }

    private Button AddButton(string text, int x, int y, int width, int height)
    {
        var button = new Button
        {
            Text = text, Location = new Point(x, y), Size = new Size(width, height),
            FlatStyle = FlatStyle.Flat, BackColor = Color.FromArgb(43, 39, 57),
            ForeColor = TextColor, UseVisualStyleBackColor = false, Cursor = Cursors.Hand
        };
        button.FlatAppearance.BorderColor = Color.FromArgb(105, 91, 132);
        button.FlatAppearance.BorderSize = 1;
        button.FlatAppearance.MouseOverBackColor = Color.FromArgb(76, 48, 105);
        button.FlatAppearance.MouseDownBackColor = Color.FromArgb(105, 48, 157);
        Controls.Add(button);
        return button;
    }

    private static void StyleField(Control control)
    {
        control.BackColor = FieldColor;
        control.ForeColor = Color.FromArgb(250, 244, 255);
    }

    private void LoadSettingsIntoControls()
    {
        threads.SelectedItem = settings.Threads;
        parallel.Value = settings.Parallel;
        if (!Directory.Exists(settings.SaveDir))
        {
            try { Directory.CreateDirectory(settings.SaveDir); }
            catch { settings.SaveDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Videos"); }
        }
        pathValue.Text = settings.SaveDir;
    }

    private void SaveSettings()
    {
        try
        {
            settings.SaveDir = pathValue.Text;
            settings.Threads = threads.SelectedItem?.ToString() ?? settings.Threads;
            settings.Parallel = (int)parallel.Value;
            settings.AutoStart = autoStart.Checked;
            settings.TopMost = TopMost;
            settings.Language = language.SelectedIndex == 1 ? "hu" : "en";
            settings.DuplicateBehavior = duplicateBehavior.SelectedIndex switch { 1 => "Allow", 2 => "Reject", _ => "Ask" };
            settings.Save(settingsPath);
        }
        catch (Exception ex)
        {
            MessageBox.Show(Tr($"Could not save settings:\r\n{ex.Message}", $"A beállítások mentése nem sikerült:\r\n{ex.Message}"), "StreamWelder", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
    }

    private static void OpenUrl(string url)
    {
        try { Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); }
        catch { }
    }

    private void StartQueue()
    {
        if (queue.Count == 0) return;
        runStarted = true;
        startButton.Enabled = false;
        status.Text = Tr("Download queue is running.", "A letöltési sor fut.");
        StartAvailableDownloads();
    }

    private void StartAvailableDownloads()
    {
        while (runStarted && active.Count < (int)parallel.Value && queue.Count > 0)
        {
            var item = queue[0];
            queue.RemoveAt(0);
            try
            {
                DownloadEngine.Start(item, appDir, settings.SaveDir);
                active.Add(item);
                if (item.Type is "MP4" or "WEBM")
                    _ = DownloadEngine.ProbeTotalBytesAsync(item);
                logBox.AppendText(Tr($"Started {item.Type}: {item.Name}\r\n", $"Elindítva ({item.Type}): {item.Name}\r\n"));
            }
            catch (Exception ex)
            {
                DownloadEngine.CleanupInterruptedArtifacts(item, settings.SaveDir);
                item.State = "Failed";
                item.ProgressText = ex.Message;
                item.FailureDetails = ex.ToString();
                completed.Add(item);
                failedCount++;
                logBox.AppendText(Tr($"START ERROR: {item.Name}\r\n{ex.Message}\r\n", $"INDÍTÁSI HIBA: {item.Name}\r\n{ex.Message}\r\n"));
                status.Text = ex.Message;
                if (item.Type == "M3U8" && ex is FileNotFoundException)
                    MessageBox.Show(ex.Message, Tr("M3U8 engine missing", "Hiányzó M3U8 letöltőmotor"), MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
        }
        RefreshQueue();
        FinishQueueIfIdle();
    }

    private static void SetSmoothedSpeed(DownloadItem item, double newSpeedMbps)
    {
        // Exponential moving average smooths short sampling spikes.
        newSpeedMbps = Math.Max(0, newSpeedMbps);
        item.SmoothedSpeedMbps = item.HasSpeedSample
            ? item.SmoothedSpeedMbps * 0.65 + newSpeedMbps * 0.35
            : newSpeedMbps;
        item.HasSpeedSample = true;
        item.CurrentSpeed = $"{item.SmoothedSpeedMbps:0.00} MB/s";
    }

    private void TickDownloads()
    {
        while (uiLogItems.TryDequeue(out var line)) logBox.AppendText(line + Environment.NewLine);
        while (bridgeItems.TryDequeue(out var payload)) ProcessBridgePayload(payload);
        foreach (var item in active.ToArray())
        {
            long bytes = DownloadEngine.GetOutputBytes(item, settings.SaveDir);
            string? totalSizeText = null;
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
            item.AverageSpeed = $"{(bytes / 1024d / 1024d / elapsed):0.00} MB/s";
            string? percentText = null;
            if ((item.Type is "MP4" or "WEBM") && item.TotalBytes > 0)
            {
                totalSizeText = $"{item.TotalBytes / 1024d / 1024d:0.00} MB";
                percentText = $"{Math.Min(100d, bytes * 100d / item.TotalBytes):0.0}%";
            }

            if (item.Type == "M3U8")
            {
                // N_m3u8DL-RE emits values like 4.55MBps and -113.56KBps
                // (not only the conventional 4.55 MB/s form).
                string consoleOutput;
                lock (item) consoleOutput = item.ConsoleBuffer;
                var speedMatches = Regex.Matches(consoleOutput,
                    @"(?<value>-?\d+(?:[.,]\d+)?)\s*(?<unit>KiB|MiB|GiB|KB|MB|GB)(?:\s*/\s*s|\s*ps)",
                    RegexOptions.IgnoreCase);
                var speedMatch = speedMatches.Count > 0 ? speedMatches[^1] : null;
                if (speedMatch is not null &&
                    double.TryParse(speedMatch.Groups["value"].Value.Replace(',', '.'),
                        System.Globalization.NumberStyles.Float,
                        System.Globalization.CultureInfo.InvariantCulture, out var value))
                {
                    var unit = speedMatch.Groups["unit"].Value.ToUpperInvariant();
                    var mb = unit switch
                    {
                        "KIB" or "KB" => value / 1024d,
                        "GIB" or "GB" => value * 1024d,
                        _ => value
                    };
                    SetSmoothedSpeed(item, Math.Max(0, mb));
                }

                // N_m3u8DL-RE reports current and total media size, e.g. 61.90MB/241.41MB.
                var sizeMatches = Regex.Matches(consoleOutput,
                    @"(?<done>\d+(?:[.,]\d+)?)\s*(?<doneUnit>MB|GB)\s*/\s*(?<total>\d+(?:[.,]\d+)?)\s*(?<totalUnit>MB|GB)",
                    RegexOptions.IgnoreCase);
                if (sizeMatches.Count > 0)
                {
                    var sizeMatch = sizeMatches[^1];
                    if (double.TryParse(sizeMatch.Groups["done"].Value.Replace(',', '.'),
                            System.Globalization.NumberStyles.Float,
                            System.Globalization.CultureInfo.InvariantCulture, out var downloaded) &&
                        double.TryParse(sizeMatch.Groups["total"].Value.Replace(',', '.'),
                            System.Globalization.NumberStyles.Float,
                            System.Globalization.CultureInfo.InvariantCulture, out var total))
                    {
                        var downloadedUnit = sizeMatch.Groups["doneUnit"].Value.ToUpperInvariant();
                        var totalUnit = sizeMatch.Groups["totalUnit"].Value.ToUpperInvariant();
                        bytes = (long)(downloaded * (downloadedUnit == "GB" ? 1024d : 1d) * 1024d * 1024d);
                        var totalMb = total * (totalUnit == "GB" ? 1024d : 1d);
                        totalSizeText = $"{totalMb:0.00} MB";
                    }
                }

                var percentMatches = Regex.Matches(consoleOutput, @"(?<![\d.])(?<percent>\d{1,3}(?:[.,]\d+)?)\s*%");
                if (percentMatches.Count > 0)
                    percentText = percentMatches[^1].Groups["percent"].Value + "%";
            }

            // Build the visible text only after updating the speed from the downloader output.
            var downloadedText = bytes > 0 ? $"{bytes / 1024d / 1024d:0.00} MB" : "0 MB";
            var sizeText = totalSizeText is not null ? $"{downloadedText} / {totalSizeText}" : downloadedText;
            item.ProgressText = percentText is not null
                ? $"{percentText} | {sizeText} | {item.CurrentSpeed}"
                : $"{sizeText} | {item.CurrentSpeed} | Avg {item.AverageSpeed}";
            if (item.Process is { HasExited: true } process)
            {
                var exitCode = process.ExitCode;
                process.Dispose();
                item.Process = null;
                if (exitCode == 0 && bytes > 0)
                {
                    item.State = "Completed";
                    item.ProgressText = Tr("Completed", "Befejezve");
                    logBox.AppendText(Tr($"Completed: {item.Name}\r\n", $"Befejezve: {item.Name}\r\n"));
                    SaveHistory(item, "Sikeres");
                    if (!string.IsNullOrWhiteSpace(item.LogPath)) try { File.Delete(item.LogPath); } catch { }
                }
                else
                {
                    item.State = "Failed";
                    failedCount++;
                    item.ProgressText = Tr($"Exit code {exitCode}", $"Kilépési kód: {exitCode}");
                    item.FailureDetails = ReadLogTail(item.LogPath);
                    DownloadEngine.CleanupInterruptedArtifacts(item, settings.SaveDir);
                    logBox.AppendText(Tr($"FAILED: {item.Name} (exit {exitCode})\r\n{item.FailureDetails}\r\n", $"SIKERTELEN: {item.Name} (kilépési kód: {exitCode})\r\n{item.FailureDetails}\r\n"));
                    SaveHistory(item, "Hiba");
                }
                active.Remove(item);
                completed.Add(item);
                while (completed.Count > 10) completed.RemoveAt(0);
            }
        }
        StartAvailableDownloads();
        RefreshQueue();
        FinishQueueIfIdle();
    }

    private void FinishQueueIfIdle()
    {
        if (runStarted && queue.Count == 0 && active.Count == 0)
        {
            runStarted = false;
            startButton.Enabled = true;
            status.Text = Tr("The entire queue has finished.", "A teljes letöltési sor befejeződött.");
        }
    }

    private void ProcessBridgePayload(string payload)
    {
        try
        {
            using var doc = JsonDocument.Parse(payload);
            var root = doc.RootElement;
            string Get(string key) => root.TryGetProperty(key, out var value) ? value.GetString() ?? "" : "";
            var url = Get("url");
            var type = Get("type");
            var manual = root.TryGetProperty("manual", out var manualValue) && manualValue.ValueKind == JsonValueKind.True;
            AddUrl(url, Get("title"), Get("referer"), Get("origin"), Get("userAgent"), manual);
            uiLogItems.Enqueue(Tr($"Browser handoff received ({type}): {url}", $"Böngészőből érkezett ({type}): {url}"));
        }
        catch (Exception ex) { uiLogItems.Enqueue(Tr($"Browser handoff error: {ex.Message}", $"Böngészőátadási hiba: {ex.Message}")); }
    }

    private void StartBrowserBridge()
    {
        try
        {
            bridgeListener = new HttpListener();
            bridgeListener.Prefixes.Add("http://127.0.0.1:18473/");
            bridgeListener.Start();
            bridgeCancellation = new CancellationTokenSource();
            var token = bridgeCancellation.Token;
            _ = Task.Run(async () =>
            {
                while (!token.IsCancellationRequested && bridgeListener is { IsListening: true })
                {
                    HttpListenerContext context;
                    try { context = await bridgeListener.GetContextAsync(); }
                    catch { break; }
                    try
                    {
                        var request = context.Request;
                        var origin = request.Headers["Origin"] ?? "";
                        var isExtensionOrigin = origin.StartsWith("chrome-extension://", StringComparison.OrdinalIgnoreCase)
                            || origin.StartsWith("opera-extension://", StringComparison.OrdinalIgnoreCase);
                        if (isExtensionOrigin)
                        {
                            context.Response.Headers["Access-Control-Allow-Origin"] = origin;
                            context.Response.Headers["Vary"] = "Origin";
                            context.Response.Headers["Access-Control-Allow-Methods"] = "GET, POST, OPTIONS";
                            context.Response.Headers["Access-Control-Allow-Headers"] = "Content-Type, X-StreamWelder-Key";
                        }

                        if (request.HttpMethod == "OPTIONS" && isExtensionOrigin)
                        {
                            context.Response.StatusCode = 204;
                        }
                        else if (request.HttpMethod == "GET" && request.Url?.AbsolutePath == "/health")
                        {
                            context.Response.StatusCode = 200;
                            var bytes = Encoding.UTF8.GetBytes("StreamWelder bridge online");
                            await context.Response.OutputStream.WriteAsync(bytes);
                        }
                        else if (request.HttpMethod == "POST" && isExtensionOrigin &&
                            (request.Url?.AbsolutePath is "/m3u8" or "/video") &&
                            request.Headers["X-StreamWelder-Key"] == BridgeSecret)
                        {
                            using var reader = new StreamReader(request.InputStream, request.ContentEncoding);
                            bridgeItems.Enqueue(await reader.ReadToEndAsync());
                            context.Response.StatusCode = 200;
                            var bytes = Encoding.UTF8.GetBytes("OK");
                            await context.Response.OutputStream.WriteAsync(bytes);
                        }
                        else context.Response.StatusCode = 403;
                        context.Response.Close();
                    }
                    catch { try { context.Response.Close(); } catch { } }
                }
            }, token);
        }
        catch (Exception ex)
        {
            bridgeListener = null;
            uiLogItems.Enqueue(Tr($"Browser bridge unavailable: {ex.Message}", $"A böngészőkapcsolat nem érhető el: {ex.Message}"));
        }
    }


    private void StartNativeMessagingPipe()
    {
        nativePipeCancellation = new CancellationTokenSource();
        var token = nativePipeCancellation.Token;
        _ = Task.Run(async () =>
        {
            while (!token.IsCancellationRequested)
            {
                try
                {
                    await using var pipe = new NamedPipeServerStream(
                        "StreamWelder.NativeMessaging",
                        PipeDirection.InOut,
                        1,
                        PipeTransmissionMode.Byte,
                        PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
                    await pipe.WaitForConnectionAsync(token);
                    using var reader = new StreamReader(pipe, Encoding.UTF8, false, 1024, true);
                    await using var writer = new StreamWriter(pipe, new UTF8Encoding(false), 1024, true) { AutoFlush = true };

                    string? line;
                    while (!token.IsCancellationRequested && (line = await reader.ReadLineAsync(token)) is not null)
                    {
                        try
                        {
                            using var document = JsonDocument.Parse(line);
                            var root = document.RootElement;
                            if (root.TryGetProperty("action", out var action) && action.GetString() == "ping")
                            {
                                await writer.WriteLineAsync(JsonSerializer.Serialize(new { ok = true, app = "StreamWelder" }));
                                continue;
                            }

                            if (root.TryGetProperty("url", out var urlValue) &&
                                urlValue.ValueKind == JsonValueKind.String &&
                                Uri.TryCreate(urlValue.GetString(), UriKind.Absolute, out var mediaUri) &&
                                (mediaUri.Scheme == Uri.UriSchemeHttp || mediaUri.Scheme == Uri.UriSchemeHttps))
                            {
                                bridgeItems.Enqueue(line);
                                await writer.WriteLineAsync(JsonSerializer.Serialize(new { ok = true }));
                            }
                            else
                            {
                                await writer.WriteLineAsync(JsonSerializer.Serialize(new { ok = false, error = "Invalid media URL." }));
                            }
                        }
                        catch
                        {
                            await writer.WriteLineAsync(JsonSerializer.Serialize(new { ok = false, error = "Invalid message." }));
                        }
                    }
                }
                catch (OperationCanceledException) when (token.IsCancellationRequested)
                {
                    break;
                }
                catch (Exception ex)
                {
                    uiLogItems.Enqueue(Tr($"Native messaging pipe error: {ex.Message}", $"Native Messaging csőhiba: {ex.Message}"));
                    try { await Task.Delay(1000, token); }
                    catch (OperationCanceledException) { break; }
                }
            }
        }, token);
    }

    private string ReadLogTail(string? path)
    {
        try { return path is not null && File.Exists(path) ? string.Join(Environment.NewLine, File.ReadLines(path).TakeLast(35)) : "No detailed log available."; }
        catch { return Tr("Could not read the download log.", "Nem sikerült beolvasni a letöltési naplót."); }
    }

    private void SaveHistory(DownloadItem item, string result)
    {
        try
        {
            var path = Path.Combine(appDir, "letoltesi_előzmények.csv");
            static string Q(string value) => "\"" + value.Replace("\"", "\"\"") + "\"";
            var line = string.Join(",", new[] { Q(DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss")), Q(item.Url), Q(item.Threads.ToString()), Q(item.Name), Q(((DateTime.Now - item.StartedAt).TotalSeconds).ToString("0.0", System.Globalization.CultureInfo.InvariantCulture)), Q(result), Q(settings.SaveDir), Q(""), Q(""), Q(item.Type) });
            if (!File.Exists(path)) File.AppendAllText(path, "Datum,Link,Szalak,Fajlnev,Masodperc,Eredmeny,MentesiMappa,HibaTipus,HibaUzenet,Tipus\r\n", Encoding.UTF8);
            File.AppendAllText(path, line + "\r\n", Encoding.UTF8);
        }
        catch (Exception ex) { logBox.AppendText(Tr($"History save failed: {ex.Message}\r\n", $"Az előzmények mentése nem sikerült: {ex.Message}\r\n")); }
    }

    private void CleanupStaleProgramArtifacts()
    {
        try
        {
            var interruptedMarker = Path.Combine(appDir, "StreamWelder.interrupted.json");
            if (File.Exists(interruptedMarker))
            {
                logBox.AppendText(Tr("A previous session ended during a download. Cleaning leftover temporary files.\r\n", "Az előző munkamenet letöltés közben szakadt meg. A hátramaradt ideiglenes fájlok törlése.\r\n"));
                File.Delete(interruptedMarker);
            }

            foreach (var log in Directory.EnumerateFiles(appDir, "naplo_*.log", SearchOption.TopDirectoryOnly))
            {
                try { File.Delete(log); } catch { }
            }
        }
        catch { }
    }

    private void OnFormClosing(object? sender, FormClosingEventArgs e)
    {
        if (active.Count > 0 || queue.Count > 0)
        {
            var warning = active.Count > 0
                ? Tr("Downloads are currently active. Closing will interrupt the running downloads. Exit anyway?", "Jelenleg letöltések futnak. A bezárás megszakítja ezeket. Biztosan kilépsz?")
                : Tr("There are downloads waiting in the queue, but none are currently running. Closing will discard the queued tasks. Exit anyway?", "Letöltések várakoznak a sorban, de egyik sem fut. A bezárás törli a várakozó feladatokat. Biztosan kilépsz?");
            var answer = MessageBox.Show(this, warning,
                Tr("Exit StreamWelder", "Kilépés a StreamWelderből"), MessageBoxButtons.YesNo, MessageBoxIcon.Warning);
            if (answer != DialogResult.Yes) { e.Cancel = true; return; }
            var interrupted = new { SavedAt = DateTime.Now, Tasks = active.Concat(queue).Select(x => new { x.Name, x.State }).ToArray() };
            try { File.WriteAllText(Path.Combine(appDir, "StreamWelder.interrupted.json"), JsonSerializer.Serialize(interrupted, new JsonSerializerOptions { WriteIndented = true })); } catch { }
            foreach (var item in active)
            {
                try { if (item.Process is { HasExited: false } process) process.Kill(true); } catch { }
                try { item.Process?.WaitForExit(3000); } catch { }
                item.Process?.Dispose();
                DownloadEngine.CleanupInterruptedArtifacts(item, settings.SaveDir);
            }
            foreach (var item in queue)
                DownloadEngine.CleanupInterruptedArtifacts(item, settings.SaveDir);
        }
        else
        {
            var interruptedPath = Path.Combine(appDir, "StreamWelder.interrupted.json");
            try { if (File.Exists(interruptedPath)) File.Delete(interruptedPath); } catch { }
        }
        downloadTimer.Stop();
        try { bridgeCancellation?.Cancel(); bridgeListener?.Stop(); bridgeListener?.Close(); } catch { }
        try { nativePipeCancellation?.Cancel(); } catch { }
        SaveSettings();
    }
}