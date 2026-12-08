using System.Diagnostics;
using System.Security;
using System.Windows.Forms;

namespace StreamWelder.Updater;

internal static class Program
{
    private static int Main(string[] args)
    {
        try
        {
            if (args.Length != 3 || !int.TryParse(args[0], out var processId))
                throw new ArgumentException("Usage: StreamWelder.Updater.exe <process-id> <install-directory> <staging-directory>");

            var installDirectory = Path.GetFullPath(args[1]);
            var stagingDirectory = Path.GetFullPath(args[2]);
            if (!Directory.Exists(installDirectory) || !Directory.Exists(stagingDirectory))
                throw new DirectoryNotFoundException("The installation or staging directory does not exist.");

            var expectedStagingRoot = Path.GetFullPath(Path.Combine(Path.GetTempPath(), "StreamWelder", "Staging"))
                .TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar;
            if (!stagingDirectory.StartsWith(expectedStagingRoot, StringComparison.OrdinalIgnoreCase))
                throw new SecurityException("The staging directory is outside the StreamWelder update workspace.");

            try
            {
                using var process = Process.GetProcessById(processId);
                var expectedExecutable = Path.GetFullPath(Path.Combine(installDirectory, "StreamWelder.exe"));
                string? runningExecutable;
                try
                {
                    runningExecutable = process.MainModule?.FileName;
                }
                catch (Exception ex) when (ex is System.ComponentModel.Win32Exception or InvalidOperationException)
                {
                    throw new InvalidOperationException("The updater could not verify the application process. No files were changed.", ex);
                }

                if (!string.Equals(runningExecutable, expectedExecutable, StringComparison.OrdinalIgnoreCase))
                    throw new InvalidOperationException("The supplied process ID does not belong to this StreamWelder installation. No files were changed.");

                process.WaitForExit();
            }
            catch (ArgumentException)
            {
                // The original application process has already exited.
            }

            var stagedExecutable = Path.Combine(stagingDirectory, "StreamWelder.exe");
            if (!File.Exists(stagedExecutable))
                throw new InvalidDataException("The staged package does not contain StreamWelder.exe.");

            var backupDirectory = Path.Combine(Path.GetTempPath(), "StreamWelder", "Rollback", Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(backupDirectory);
            var replaced = new List<string>();
            Process? launchedProcess = null;
            try
            {
                foreach (var source in Directory.EnumerateFiles(stagingDirectory, "*", SearchOption.AllDirectories))
                {
                    var relative = Path.GetRelativePath(stagingDirectory, source);
                    var destination = Path.GetFullPath(Path.Combine(installDirectory, relative));
                    if (!destination.StartsWith(installDirectory.TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
                        throw new SecurityException("A staged path escaped the installation directory.");

                    Directory.CreateDirectory(Path.GetDirectoryName(destination)!);
                    if (File.Exists(destination))
                    {
                        var backup = Path.Combine(backupDirectory, relative);
                        Directory.CreateDirectory(Path.GetDirectoryName(backup)!);
                        File.Copy(destination, backup, true);
                    }
                    replaced.Add(relative);
                    File.Copy(source, destination, true);
                }

                var executable = Path.Combine(installDirectory, "StreamWelder.exe");
                launchedProcess = Process.Start(new ProcessStartInfo(executable)
                {
                    WorkingDirectory = installDirectory,
                    UseShellExecute = true
                }) ?? throw new InvalidOperationException("Windows did not return a process for the updated application.");

                // Wait for the WinForms message loop to become idle, then make sure
                // the new process survives a short startup health window.
                if (!launchedProcess.WaitForInputIdle(15000))
                    throw new InvalidOperationException("The updated application did not become ready within 15 seconds.");

                if (!launchedProcess.WaitForExit(2000) && !launchedProcess.HasExited)
                {
                    // The application remained alive after reaching its message loop.
                }
                else
                {
                    throw new InvalidOperationException($"The updated application exited during startup (exit code {launchedProcess.ExitCode}).");
                }
            }
            catch
            {
                if (launchedProcess is { HasExited: false })
                {
                    try { launchedProcess.Kill(true); launchedProcess.WaitForExit(5000); } catch { }
                }

                foreach (var relative in replaced.AsEnumerable().Reverse())
                {
                    var destination = Path.Combine(installDirectory, relative);
                    var backup = Path.Combine(backupDirectory, relative);
                    try
                    {
                        if (File.Exists(backup)) File.Copy(backup, destination, true);
                        else if (File.Exists(destination)) File.Delete(destination);
                    }
                    catch { }
                }
                throw;
            }
            finally
            {
                launchedProcess?.Dispose();
            }

            try { Directory.Delete(stagingDirectory, true); } catch { }
            Console.WriteLine("Update installed successfully.");
            return 0;
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine(ex);
            try
            {
                MessageBox.Show(
                    $"StreamWelder could not complete the update.\r\n\r\n{ex.Message}\r\n\r\nYour previous files were restored where possible.",
                    "StreamWelder update",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error);
            }
            catch { }
            return 1;
        }
    }
}