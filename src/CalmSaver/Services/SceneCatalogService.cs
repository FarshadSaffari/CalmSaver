using System.Text.Json;
using CalmSaver.Models;

namespace CalmSaver.Services;

public sealed class SceneCatalogService
{
    private static readonly string[] CuratedOrder =
    {
        "cartographic-drift",
        "elevation-horizon",
        "scanning-ribbons",
        "silken-interference",
        "shoreline",
        "low-sun",
        "rain-on-still-water",
        "moon-over-water"
    };

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        PropertyNameCaseInsensitive = true
    };

    private readonly string _scenesDirectory;

    public SceneCatalogService(string? customScenesDirectory = null)
    {
        _scenesDirectory = customScenesDirectory ?? Path.Combine(
            AppContext.BaseDirectory,
            "Web",
            "scenes");
    }

    public IReadOnlyList<SceneManifest> LoadScenes()
    {
        var results = new List<SceneManifest>();
        if (!Directory.Exists(_scenesDirectory))
        {
            return results;
        }

        foreach (string dir in Directory.GetDirectories(_scenesDirectory))
        {
            string manifestPath = Path.Combine(dir, "manifest.json");
            if (!File.Exists(manifestPath))
            {
                continue;
            }

            try
            {
                string json = File.ReadAllText(manifestPath);
                var manifest = JsonSerializer.Deserialize<SceneManifest>(json, JsonOptions);
                if (manifest is null || string.IsNullOrWhiteSpace(manifest.Id))
                {
                    continue;
                }

                string shaderPath = Path.Combine(dir, manifest.ShaderFile);
                if (!File.Exists(shaderPath))
                {
                    continue;
                }

                results.Add(manifest);
            }
            catch
            {
                // Skip malformed scene plugin folders cleanly so one broken plugin does not break the catalog.
            }
        }

        results.Sort((a, b) =>
        {
            int ia = Array.IndexOf(CuratedOrder, a.Id);
            int ib = Array.IndexOf(CuratedOrder, b.Id);
            if (ia >= 0 && ib >= 0) return ia.CompareTo(ib);
            if (ia >= 0) return -1;
            if (ib >= 0) return 1;
            return string.Compare(a.Name, b.Name, StringComparison.OrdinalIgnoreCase);
        });

        return results;
    }
}
