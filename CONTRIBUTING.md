# Contributing to CalmSaver

Contributions, new monochrome scenes, and multi-monitor test reports are welcome.

## Prerequisites

- Windows 10 (19041+) or Windows 11
- [.NET 10 SDK](https://dotnet.microsoft.com/download/dotnet/10.0)
- Microsoft Edge WebView2 Runtime (pre-installed on Windows 11)

## Development workflow

Build and run tests from the repository root:

```powershell
dotnet build CalmSaver.sln -c Release
dotnet test CalmSaver.sln -c Release --no-build
.\src\CalmSaver\bin\Release\net10.0-windows10.0.19041.0\CalmSaver.exe --self-test
```

To preview shader or UI changes quickly in any WebGL2 browser without rebuilding C#:

```powershell
python -m http.server 41732 --bind 127.0.0.1 --directory src\CalmSaver\Web
```

Open `http://127.0.0.1:41732/settings/index.html` or `http://127.0.0.1:41732/saver/index.html?scene=cartographic-drift&overlay=digital-calendar`.

## Adding a new scene plugin

Create a folder under `src/CalmSaver/Web/scenes/<scene-id>/` containing `manifest.json` and `shader.glsl`.

### `manifest.json` schema

```json
{
  "id": "my-scene",
  "name": "My Scene",
  "description": "One concise sentence describing the visual.",
  "category": "Topography",
  "shaderFile": "shader.glsl",
  "defaultRenderScale": 1.0,
  "parameters": [
    { "key": "speed", "label": "Speed", "min": 0.0, "max": 1.0, "step": 0.02, "default": 0.40 },
    { "key": "density", "label": "Density", "min": 0.1, "max": 1.0, "step": 0.02, "default": 0.55 },
    { "key": "lineWeight", "label": "Line weight", "min": 0.1, "max": 1.0, "step": 0.02, "default": 0.50 },
    { "key": "amplitude", "label": "Amplitude", "min": 0.0, "max": 1.0, "step": 0.02, "default": 0.55 },
    { "key": "contrast", "label": "Contrast", "min": 0.2, "max": 1.0, "step": 0.02, "default": 0.85 }
  ]
}
```

### `shader.glsl` contract

- Must start with `#version 300 es` and `precision highp float;`.
- Must declare `out vec4 fragColor;` and output pure monochrome lines on a `#000000` background.
- Supported uniforms: `u_resolution` (`vec2`), `u_time` (`float`), `u_speed` (`float`), `u_density` (`float`), `u_lineWeight` (`float`), `u_contrast` (`float`), `u_amplitude` (`float`), and `u_opacity` (`float`).
- Multiply final linear intensity by `u_opacity` before gamma encoding so fade-in and fade-out transitions work smoothly.
- Keep `for` loop bounds constant (`const int MAX_...`) so shaders compile cleanly under ANGLE and Direct3D 11.

## Pull request guidelines

- Contributions are released under GPL-3.0, the license of this project.
- Keep system-tray lifecycle intact (`ShowInTaskbar = false` on overlays and hidden settings).
- Keep overlay windows non-activating (`WS_EX_NOACTIVATE`) so sleeping one display never steals focus from another.
- Never add telemetry, automatic network calls, or hard-coded local paths. The update check runs only when the user clicks it.
- Run `dotnet test CalmSaver.sln -c Release` and verify shaders compile with zero browser console errors before opening a PR.
