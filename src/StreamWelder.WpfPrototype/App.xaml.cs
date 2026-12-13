using System.IO;
using System.Text;
using System.Windows;
using System.Windows.Threading;

namespace StreamWelder.WpfPrototype;

public partial class App : Application
{
    private static readonly object LogLock = new();
    private static bool _dispatcherErrorShown;

    public App()
    {
        DispatcherUnhandledException += OnDispatcherUnhandledException;
        AppDomain.CurrentDomain.UnhandledException += OnDomainUnhandledException;
        TaskScheduler.UnobservedTaskException += OnUnobservedTaskException;
        Log("Application process started.");
    }

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);

        try
        {
            var window = new MainWindow();
            MainWindow = window;
            window.Show();
            Log("MainWindow created and shown successfully.");
        }
        catch (Exception ex)
        {
            LogException("Fatal startup exception", ex);
            MessageBox.Show(
                $"A StreamWelder 2.0 Preview nem tudott elindulni.\n\nA hibát elmentettem ide:\n{LogFilePath}\n\n{ex.Message}",
                "StreamWelder – indítási hiba",
                MessageBoxButton.OK,
                MessageBoxImage.Error);
            Shutdown(-1);
        }
    }

    private void OnDispatcherUnhandledException(object sender, DispatcherUnhandledExceptionEventArgs e)
    {
        LogException("Unhandled WPF dispatcher exception", e.Exception);
        e.Handled = true;

        if (_dispatcherErrorShown)
            return;

        _dispatcherErrorShown = true;
        MessageBox.Show(
            $"Hiba történt a StreamWelder felületén. A részleteket elmentettem ide:\n{LogFilePath}\n\n{e.Exception.GetType().Name}: {e.Exception.Message}\n\nA program futása bizonytalanná válhat; ha a hiba megismétlődik, zárd be az alkalmazást.",
            "StreamWelder – alkalmazáshiba",
            MessageBoxButton.OK,
            MessageBoxImage.Error);
    }

    private static void OnDomainUnhandledException(object sender, UnhandledExceptionEventArgs e)
    {
        if (e.ExceptionObject is Exception ex)
            LogException($"Unhandled AppDomain exception (terminating: {e.IsTerminating})", ex);
        else
            Log($"Unhandled AppDomain exception (terminating: {e.IsTerminating}): {e.ExceptionObject}");
    }

    private static void OnUnobservedTaskException(object? sender, UnobservedTaskExceptionEventArgs e)
    {
        LogException("Unobserved task exception", e.Exception);
        e.SetObserved();
    }

    private static string LogDirectory =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "StreamWelder", "Logs");

    private static string LogFilePath => Path.Combine(LogDirectory, "wpf-crash.log");

    private static void LogException(string context, Exception exception)
    {
        var details = new StringBuilder()
            .AppendLine($"[{DateTimeOffset.Now:O}] {context}")
            .AppendLine(exception.ToString())
            .ToString();
        WriteLog(details);
    }

    private static void Log(string message) =>
        WriteLog($"[{DateTimeOffset.Now:O}] {message}{Environment.NewLine}");

    private static void WriteLog(string text)
    {
        try
        {
            lock (LogLock)
            {
                Directory.CreateDirectory(LogDirectory);
                File.AppendAllText(LogFilePath, text + Environment.NewLine, Encoding.UTF8);
            }
        }
        catch
        {
            // Crash logging must never cause another application failure.
        }
    }
}
