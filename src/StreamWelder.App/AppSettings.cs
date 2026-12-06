using System.Text.Json;

namespace StreamWelder;

internal sealed class AppSettings
{
    public string SaveDir { get; set; } = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Videos");
    public string Threads { get; set; } = "20";
    public int Parallel { get; set; } = 2;
    public bool TopMost { get; set; }
    public bool AutoStart { get; set; }
    public string Language { get; set; } = "en";
    public string DuplicateBehavior { get; set; } = "Ask";

    public static AppSettings Load(string path)
    {
        try
        {
            if (!File.Exists(path)) return new AppSettings();
            var settings = JsonSerializer.Deserialize<AppSettings>(File.ReadAllText(path)) ?? new AppSettings();
            if (settings.Threads is not ("10" or "16" or "20" or "24")) settings.Threads = "20";
            settings.Parallel = Math.Clamp(settings.Parallel, 1, 8);
            if (settings.Language is not ("hu" or "en")) settings.Language = "en";
            if (settings.DuplicateBehavior is not ("Ask" or "Allow" or "Reject")) settings.DuplicateBehavior = "Ask";
            if (string.IsNullOrWhiteSpace(settings.SaveDir)) settings.SaveDir = new AppSettings().SaveDir;
            return settings;
        }
        catch { return new AppSettings(); }
    }

    public void Save(string path)
    {
        var json = JsonSerializer.Serialize(this, new JsonSerializerOptions { WriteIndented = true });
        File.WriteAllText(path, json, new System.Text.UTF8Encoding(false));
    }
}
