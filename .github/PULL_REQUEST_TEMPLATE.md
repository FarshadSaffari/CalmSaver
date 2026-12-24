## Summary

Describe what changed and why.

## Checks

- [ ] `dotnet build CalmSaver.sln -c Release` succeeds with 0 errors
- [ ] `dotnet test CalmSaver.sln -c Release --no-build` passes
- [ ] Verified in WebGL2 / CalmSaver with zero console errors
- [ ] Overlays stay out of taskbar/Alt-Tab (`WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE`) and do not steal focus
