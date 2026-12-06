using System.Diagnostics;
using System.Drawing;
using System.Text.RegularExpressions;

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
    private readonly List<DownloadItem> completed = [];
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

    public MainForm()
    {
        settingsPath = Path.Combine(appDir, "StreamWelder.settings.json");
        settings = AppSettings.Load(settingsPath);
        Text = "StreamWelder 1.2.0 – Video Downloader";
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
        LoadSettingsIntoControls();
        RefreshQueue();
        FormClosing += OnFormClosing;
    }

    private void AddHeader()
    {
        AddLabel("StreamWelder", 105, 13, 250, 30, 15F, true);
        AddLabel("1.2.0  |  .NET edition preview", 105, 38, 300, 22, 8.5F, false, MutedColor);

        var langLabel = AddLabel("Language", 610, 16, 75, 24, 8.5F, false, MutedColor);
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
                settings.Language == "hu" ? "A nyelvváltás a következő programindításkor lép életbe." : "The language change will take effect the next time the application starts.",
                "StreamWelder", MessageBoxButtons.OK, MessageBoxIcon.Information);
        };
        Controls.Add(language);
        var github = AddButton("GitHub", 820, 12, 80, 32);
        github.Click += (_, _) => OpenUrl("https://github.com/zotoldi/StreamWelder");
    }

    private void AddDownloadEntry()
    {
        AddLabel("DIRECT VIDEO LINKS", 24, 62, 790, 20, 9F, true, MutedColor);
        AddLabel("M3U8 / MP4 / WebM URL", 24, 88, 500);
        urlBox.Location = new Point(24, 114);
        urlBox.Size = new Size(620, 28);
        StyleField(urlBox);
        Controls.Add(urlBox);
        var paste = AddButton("Paste", 655, 111, 165, 32);
        paste.Click += (_, _) =>
        {
            try { if (Clipboard.ContainsText()) urlBox.Text = Clipboard.GetText(); }
            catch { }
        };

        AddLabel("Threads per video", 24, 153, 150);
        threads.Location = new Point(24, 178);
        threads.Size = new Size(130, 28);
        threads.DropDownStyle = ComboBoxStyle.DropDownList;
        StyleField(threads);
        threads.Items.AddRange(["10", "16", "20", "24"]);
        Controls.Add(threads);

        AddLabel("Parallel", 180, 153, 112);
        parallel.Location = new Point(180, 178);
        parallel.Size = new Size(90, 28);
        parallel.Minimum = 1;
        parallel.Maximum = 8;
        StyleField(parallel);
        Controls.Add(parallel);

        var add = AddButton("Add video", 300, 172, 155, 38);
        add.Click += (_, _) => AddUrl(urlBox.Text);
        var up = AddButton("Up", 470, 172, 70, 38);
        up.Click += (_, _) => MoveSelected(-1);
        var down = AddButton("Down", 548, 172, 70, 38);
        down.Click += (_, _) => MoveSelected(1);
        var remove = AddButton("Remove task", 635, 172, 145, 38);
        remove.Click += (_, _) => RemoveSelected();
        var clear = AddButton("Clear queue", 785, 172, 105, 38);
        clear.Click += (_, _) =>
        {
            var count = queue.Count;
            queue.Clear();
            logBox.AppendText($"Cleared {count} queued tasks.\r\n");
            RefreshQueue();
        };
    }

    private void AddQueue()
    {
        AddLabel("DOWNLOAD QUEUE  /  ACTIVE TASKS", 24, 226, 420, 20, 9F, true, MutedColor);
        taskList.Location = new Point(24, 252);
        taskList.Size = new Size(876, 170);
        taskList.BackColor = PanelColor;
        taskList.ForeColor = Color.FromArgb(235, 226, 250);
        taskList.Font = new Font("Segoe UI", 9F);
        taskList.BorderStyle = BorderStyle.FixedSingle;
        taskList.DrawMode = DrawMode.OwnerDrawFixed;
        taskList.ItemHeight = 27;
        taskList.DrawItem += DrawTaskItem;
        Controls.Add(taskList);

        autoStart.Text = "Start automatically when a task arrives";
        autoStart.Location = new Point(24, 430);
        autoStart.Size = new Size(380, 26);
        autoStart.Checked = settings.AutoStart;
        autoStart.ForeColor = Color.FromArgb(220, 205, 240);
        autoStart.BackColor = WindowColor;
        autoStart.FlatStyle = FlatStyle.Flat;
        autoStart.CheckedChanged += (_, _) => { settings.AutoStart = autoStart.Checked; SaveSettings(); };
        Controls.Add(autoStart);
    }

    private void AddActions()
    {
        startButton = AddButton("START QUEUE", 24, 470, 190, 42);
        startButton.BackColor = Color.FromArgb(119, 42, 190);
        startButton.FlatAppearance.BorderColor = Color.FromArgb(207, 104, 255);
        startButton.Click += (_, _) =>
        {
            if (queue.Count == 0) return;
            status.Text = "The .NET interface is being migrated. Download engine integration is the next stage.";
            logBox.AppendText("Queue start requested. Download engine integration is not active in this preview.\r\n");
        };

        var open = AddButton("Open folder", 225, 470, 150, 42);
        open.Click += (_, _) =>
        {
            if (Directory.Exists(settings.SaveDir))
                Process.Start(new ProcessStartInfo("explorer.exe", $"\"{settings.SaveDir}\"") { UseShellExecute = true });
        };
        var browse = AddButton("Output folder…", 385, 470, 150, 42);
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
        var topmost = AddButton(TopMost ? "Always on top: ON" : "Always on top: OFF", 545, 470, 170, 42);
        topmost.Click += (_, _) =>
        {
            TopMost = !TopMost;
            settings.TopMost = TopMost;
            topmost.Text = TopMost ? "Always on top: ON" : "Always on top: OFF";
            SaveSettings();
        };
        var history = AddButton("History", 730, 470, 100, 42);
        history.Click += (_, _) => MessageBox.Show("History migration is planned for the next stage.", "StreamWelder", MessageBoxButtons.OK, MessageBoxIcon.Information);

        AddLabel("Output folder:", 24, 518, 95, 24);
        pathValue.Text = settings.SaveDir;
        pathValue.Location = new Point(120, 518);
        pathValue.Size = new Size(780, 24);
        pathValue.ForeColor = MutedColor;
        Controls.Add(pathValue);
    }

    private void AddStatusArea()
    {
        status.Text = "The .NET interface preview is running. Download engine is not connected yet.";
        status.Location = new Point(24, 548);
        status.Size = new Size(876, 22);
        status.ForeColor = Color.FromArgb(202, 184, 226);
        Controls.Add(status);

        overall.Location = new Point(24, 575);
        overall.Size = new Size(876, 18);
        overall.Minimum = 0;
        overall.Maximum = 100;
        Controls.Add(overall);

        stats.Text = "Queue: 0    Active: 0    Completed: 0    Errors: 0";
        stats.Location = new Point(24, 600);
        stats.Size = new Size(876, 24);
        stats.Font = new Font("Consolas", 9F);
        stats.ForeColor = Color.FromArgb(221, 190, 255);
        Controls.Add(stats);

        AddLabel("Messages / log", 24, 630, 200);
        logBox.Location = new Point(24, 654);
        logBox.Size = new Size(876, 130);
        logBox.Multiline = true;
        logBox.ReadOnly = true;
        logBox.ScrollBars = ScrollBars.Vertical;
        StyleField(logBox);
        Controls.Add(logBox);
    }

    private void AddUrl(string input)
    {
        var value = input.Trim();
        if (!Uri.TryCreate(value, UriKind.Absolute, out var uri) ||
            uri.Scheme is not ("http" or "https") ||
            !Regex.IsMatch(uri.AbsolutePath, @"\.(m3u8|mp4|webm)$", RegexOptions.IgnoreCase))
        {
            MessageBox.Show("Please enter a valid HTTP(S) video URL ending in .m3u8, .mp4, or .webm.", "Invalid video URL",
                MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return;
        }
        if (queue.Any(x => string.Equals(x.Url, value, StringComparison.Ordinal)))
        {
            MessageBox.Show("This link is already queued or running.", "Duplicate download",
                MessageBoxButtons.OK, MessageBoxIcon.Information);
            return;
        }

        var name = Uri.UnescapeDataString(Path.GetFileName(uri.AbsolutePath));
        name = Path.GetFileNameWithoutExtension(name);
        if (string.IsNullOrWhiteSpace(name) || Regex.IsMatch(name, @"^(index|master|playlist|manifest|media|chunklist|video|hls)$", RegexOptions.IgnoreCase))
            name = $"video_{DateTime.Now:yyyyMMdd_HHmmss_fff}";
        var type = uri.AbsolutePath.EndsWith(".mp4", StringComparison.OrdinalIgnoreCase) ? "MP4" :
            uri.AbsolutePath.EndsWith(".webm", StringComparison.OrdinalIgnoreCase) ? "WEBM" : "M3U8";
        queue.Add(new DownloadItem { Url = value, Name = name, Type = type });
        urlBox.Clear();
        RefreshQueue();
        status.Text = $"Added to queue: {name}";
        logBox.AppendText($"Added {type}: {name}\r\n");
        if (autoStart.Checked)
            status.Text = "Automatic start requested. Download engine integration is the next stage.";
    }

    private void MoveSelected(int direction)
    {
        var index = taskList.SelectedIndex;
        if (index < 0 || index >= queue.Count) return;
        var target = index + direction;
        if (target < 0 || target >= queue.Count) return;
        (queue[index], queue[target]) = (queue[target], queue[index]);
        RefreshQueue();
        taskList.SelectedIndex = target;
    }

    private void RemoveSelected()
    {
        var index = taskList.SelectedIndex;
        if (index < 0 || index >= queue.Count) return;
        logBox.AppendText($"Removed from queue: {queue[index].Name}\r\n");
        queue.RemoveAt(index);
        RefreshQueue();
    }

    private void RefreshQueue()
    {
        taskList.BeginUpdate();
        taskList.Items.Clear();
        foreach (var item in queue) taskList.Items.Add(item);
        taskList.EndUpdate();
        stats.Text = $"Queue: {queue.Count}    Active: 0    Completed: {completed.Count(x => x.State == "Completed")}    Errors: {completed.Count(x => x.State == "Failed")}";
    }

    private static void DrawTaskItem(object? sender, DrawItemEventArgs e)
    {
        if (sender is not ListBox list || e.Index < 0) return;
        var selected = (e.State & DrawItemState.Selected) == DrawItemState.Selected;
        var item = list.Items[e.Index]?.ToString() ?? string.Empty;
        var back = selected ? Color.FromArgb(66, 39, 91) : e.Index % 2 == 0 ? Color.FromArgb(17, 14, 28) : Color.FromArgb(23, 19, 36);
        var fore = item.StartsWith("QUEUED", StringComparison.Ordinal) ? Color.FromArgb(205, 184, 239) : Color.FromArgb(224, 216, 239);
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
        try { settings.Save(Path.Combine(appDir, "StreamWelder.settings.json")); }
        catch (Exception ex)
        {
            MessageBox.Show($"Could not save settings:\r\n{ex.Message}", "StreamWelder settings", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
    }

    private static void OpenUrl(string url)
    {
        try { Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); }
        catch { }
    }

    private void OnFormClosing(object? sender, FormClosingEventArgs e)
    {
        SaveSettings();
    }
}
