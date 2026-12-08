using System.Diagnostics;
using System.Security;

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

            try
            {
                using var process = Process.GetProcessById(processId);
                process.WaitForExit();
            }
            catch (ArgumentException) { /* The application already exited. */ }

            var stagedExecutable = Path.Combine(stagingDirectory, "StreamWelder.exe");
            if (!File.Exists(stagedExecutable))
                throw new InvalidDataException("The staged package does not contain StreamWelder.exe.");

            var backupDirectory = Path.Combine(Path.GetTempPath(), "StreamWelder", "Rollback", DateTime.UtcNow.ToString("yyyyMMddHHmmssfff"));
            Directory.CreateDirectory(backupDirectory);
            var replaced = new List<string>();
            try
            {
                foreach (var source in Directory.EnumerateFiles(stagingDirectory, "*", SearchOption.AllDirectories))
                {
                    var relative = Path.GetRelativePath(stagingDirectory, source);
                    if (string.Equals(relative, "StreamWelder.Updater.exe", StringComparison.OrdinalIgnoreCase))
                        continue; // The running helper cannot replace its own executable.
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
            }
            catch
            {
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

            var executable = Path.Combine(installDirectory, "StreamWelder.exe");
            Process.Start(new ProcessStartInfo(executable) { WorkingDirectory = installDirectory, UseShellExecute = true });
            try { Directory.Delete(stagingDirectory, true); } catch { }
            Console.WriteLine("Update installed successfully.");
            return 0;
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine(ex);
            return 1;
        }
    }
}