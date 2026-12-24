using System.Text.Json.Serialization;

namespace CalmSaver.Models;

public sealed class SceneManifest
{
    [JsonPropertyName("id")]
    public string Id { get; set; } = "";

    [JsonPropertyName("name")]
    public string Name { get; set; } = "";

    [JsonPropertyName("description")]
    public string Description { get; set; } = "";

    [JsonPropertyName("category")]
    public string Category { get; set; } = "";

    [JsonPropertyName("shaderFile")]
    public string ShaderFile { get; set; } = "shader.glsl";

    [JsonPropertyName("defaultRenderScale")]
    public double DefaultRenderScale { get; set; } = 1.0;

    [JsonPropertyName("parameters")]
    public List<SceneParameterSpec> Parameters { get; set; } = new();
}

public sealed class SceneParameterSpec
{
    [JsonPropertyName("key")]
    public string Key { get; set; } = "";

    [JsonPropertyName("label")]
    public string Label { get; set; } = "";

    [JsonPropertyName("min")]
    public double Min { get; set; }

    [JsonPropertyName("max")]
    public double Max { get; set; } = 1.0;

    [JsonPropertyName("step")]
    public double Step { get; set; } = 0.05;

    [JsonPropertyName("default")]
    public double Default { get; set; } = 0.5;
}
