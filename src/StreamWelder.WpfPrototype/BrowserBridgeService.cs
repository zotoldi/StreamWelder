using System.Net;
using System.IO;
using System.Text;

namespace StreamWelder.WpfPrototype;

public sealed class BrowserBridgeService : IDisposable
{
    private const string BridgeSecret = "56e27ddf197a950fc86787bc38b663ac76d6864f941a38cf";
    private readonly HttpListener _listener = new();
    private readonly CancellationTokenSource _cancellation = new();
    private readonly Task _loop;

    public event Action<string>? PayloadReceived;

    public BrowserBridgeService()
    {
        _listener.Prefixes.Add("http://127.0.0.1:18473/");
        _listener.Start();
        _loop = Task.Run(ListenAsync);
    }

    private async Task ListenAsync()
    {
        while (!_cancellation.IsCancellationRequested)
        {
            HttpListenerContext context;
            try { context = await _listener.GetContextAsync().WaitAsync(_cancellation.Token); }
            catch (OperationCanceledException) { break; }
            catch (HttpListenerException) { break; }
            catch (ObjectDisposedException) { break; }

            _ = HandleAsync(context);
        }
    }

    private async Task HandleAsync(HttpListenerContext context)
    {
        try
        {
            var request = context.Request;
            var response = context.Response;
            var origin = request.Headers["Origin"] ?? "";
            var validOrigin = origin.StartsWith("chrome-extension://", StringComparison.OrdinalIgnoreCase)
                || origin.StartsWith("opera-extension://", StringComparison.OrdinalIgnoreCase);

            if (validOrigin)
            {
                response.Headers["Access-Control-Allow-Origin"] = origin;
                response.Headers["Vary"] = "Origin";
                response.Headers["Access-Control-Allow-Methods"] = "GET, POST, OPTIONS";
                response.Headers["Access-Control-Allow-Headers"] = "Content-Type, X-StreamWelder-Key";
            }

            if (request.HttpMethod == "OPTIONS" && validOrigin)
                response.StatusCode = 204;
            else if (request.HttpMethod == "GET" && request.Url?.AbsolutePath == "/health")
            {
                response.StatusCode = 200;
                var bytes = Encoding.UTF8.GetBytes("StreamWelder bridge online");
                await response.OutputStream.WriteAsync(bytes);
            }
            else if (request.HttpMethod == "POST" && validOrigin &&
                request.Url?.AbsolutePath is "/m3u8" or "/video" &&
                request.Headers["X-StreamWelder-Key"] == BridgeSecret)
            {
                using var reader = new StreamReader(request.InputStream, request.ContentEncoding);
                var payload = await reader.ReadToEndAsync();
                if (payload.Length > 2_000_000) response.StatusCode = 413;
                else
                {
                    PayloadReceived?.Invoke(payload);
                    response.StatusCode = 200;
                    await response.OutputStream.WriteAsync(Encoding.UTF8.GetBytes("OK"));
                }
            }
            else response.StatusCode = 403;

            response.Close();
        }
        catch
        {
            try { context.Response.Close(); } catch { }
        }
    }

    public void Dispose()
    {
        _cancellation.Cancel();
        try { _listener.Stop(); _listener.Close(); } catch { }
        try { _loop.Wait(TimeSpan.FromSeconds(2)); } catch { }
        _cancellation.Dispose();
    }
}