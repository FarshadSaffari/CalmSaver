using Microsoft.Web.WebView2.Core;

namespace CalmSaver.UI;

internal static class WebViewEnvironmentHost
{
    public const string VirtualHostName = "app.calmsaver.local";
    private static readonly SemaphoreSlim InitLock = new(1, 1);
    private static CoreWebView2Environment? _environment;

    public static async Task<CoreWebView2Environment> GetEnvironmentAsync()
    {
        if (_environment is not null)
        {
            return _environment;
        }

        await InitLock.WaitAsync();
        try
        {
            if (_environment is not null)
            {
                return _environment;
            }

            string userDataDir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "CalmSaver",
                "WebView2");
            Directory.CreateDirectory(userDataDir);

            _environment = await CoreWebView2Environment.CreateAsync(
                browserExecutableFolder: null,
                userDataFolder: userDataDir,
                // Chromium blocks WebGL for a site after repeated GPU crashes, which would leave overlays black
                // until restart. Only the bundled local pages run here, so that block is not needed.
                options: new CoreWebView2EnvironmentOptions("--disable-domain-blocking-for-3d-apis"));
            return _environment;
        }
        finally
        {
            InitLock.Release();
        }
    }

    public static void ResetEnvironment()
    {
        InitLock.Wait();
        try
        {
            _environment = null;
        }
        finally
        {
            InitLock.Release();
        }
    }

    public static void ConfigureVirtualHost(CoreWebView2 core, bool allowDevTools = false)
    {
        string webRoot = Path.Combine(AppContext.BaseDirectory, "Web");
        core.SetVirtualHostNameToFolderMapping(
            VirtualHostName,
            webRoot,
            CoreWebView2HostResourceAccessKind.Allow);

        core.Settings.AreDefaultContextMenusEnabled = allowDevTools;
        core.Settings.AreDevToolsEnabled = allowDevTools;
        core.Settings.IsStatusBarEnabled = false;
        core.Settings.IsZoomControlEnabled = false;
        core.Settings.AreBrowserAcceleratorKeysEnabled = allowDevTools;
    }
}
