using System.Diagnostics;
using System.IO.Pipes;
using System.Text;
using System.Text.Json;

internal static class Program
{
    private const string PipeName = "StreamWelder.NativeMessaging";
    private const int MaxMessageBytes = 1024 * 1024;

    private static async Task<int> Main()
    {
        using var input = Console.OpenStandardInput();
        using var output = Console.OpenStandardOutput();

        try
        {
            while (true)
            {
                var message = await ReadMessageAsync(input);
                if (message is null) return 0;

                var response = await ForwardToDesktopAsync(message);
                await WriteMessageAsync(output, response);
            }
        }
        catch (Exception ex)
        {
            await Console.Error.WriteLineAsync($"StreamWelder Native Messaging host: {ex.Message}");
            return 1;
        }
    }

    private static async Task<byte[]?> ReadMessageAsync(Stream input)
    {
        var header = new byte[4];
        var first = await input.ReadAsync(header.AsMemory(0, 4));
        if (first == 0) return null;

        var offset = first;
        while (offset < header.Length)
        {
            var read = await input.ReadAsync(header.AsMemory(offset));
            if (read == 0) throw new EndOfStreamException("Incomplete Native Messaging frame header.");
            offset += read;
        }

        var length = BitConverter.ToInt32(header, 0);
        if (length <= 0 || length > MaxMessageBytes)
            throw new InvalidDataException("Native Messaging frame size is invalid.");

        var payload = new byte[length];
        await input.ReadExactlyAsync(payload);
        return payload;
    }

    private static async Task WriteMessageAsync(Stream output, byte[] payload)
    {
        var header = BitConverter.GetBytes(payload.Length);
        await output.WriteAsync(header);
        await output.WriteAsync(payload);
        await output.FlushAsync();
    }

    private static async Task<byte[]> ForwardToDesktopAsync(byte[] message)
    {
        await using var pipe = await ConnectToDesktopAsync();
        using var reader = new StreamReader(pipe, Encoding.UTF8, false, 1024, true);
        await using var writer = new StreamWriter(pipe, new UTF8Encoding(false), 1024, true) { AutoFlush = true };

        await writer.WriteLineAsync(Encoding.UTF8.GetString(message));
        var response = await reader.ReadLineAsync();
        return Encoding.UTF8.GetBytes(response ?? JsonSerializer.Serialize(new { ok = false, error = "Desktop application disconnected." }));
    }

    private static async Task<NamedPipeClientStream> ConnectToDesktopAsync()
    {
        var appPath = Path.Combine(AppContext.BaseDirectory, "StreamWelder.exe");
        var alreadyRunning = Process.GetProcessesByName("StreamWelder").Length > 0;

        if (!alreadyRunning && File.Exists(appPath))
        {
            try
            {
                Process.Start(new ProcessStartInfo(appPath) { UseShellExecute = true });
            }
            catch (Exception ex)
            {
                await Console.Error.WriteLineAsync($"Could not start StreamWelder: {ex.Message}");
            }
        }

        Exception? lastError = null;
        for (var attempt = 0; attempt < 40; attempt++)
        {
            var pipe = new NamedPipeClientStream(".", PipeName, PipeDirection.InOut, PipeOptions.Asynchronous);
            try
            {
                await pipe.ConnectAsync(500);
                return pipe;
            }
            catch (Exception ex)
            {
                lastError = ex;
                pipe.Dispose();
                await Task.Delay(250);
            }
        }

        throw new IOException("StreamWelder is not responding to the browser connection.", lastError);
    }
}
