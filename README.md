# lime-debug

Debug tools for Lime games (works with OpenFL and HaxeFlixel too). Everything is turned on only in debug builds, so release builds are not affected.

- **Log** with levels, categories, muting, search, a file sink and `trace` capture
- **Watches**: named values sampled a few times per second, with history, min and max
- **Profiler**: scopes, frame timing with p95 and p99, slow frame warnings and Chrome trace export (open it in [Perfetto](https://ui.perfetto.dev))
- **Assertions** that log, throw or write a dump
- **Dumps**: a folder with the log, watches, profiler report, trace and device info
- **Commands** you can run from code, keyboard shortcuts or the debug server
- **Debug server**: a small HTTP server inside the game, so you can open the log, watches and profiler of a phone from your computer's browser

## Install

```
haxelib git lime-debug https://github.com/MultiSliceCrew/lime-debug
```

```xml
<haxelib name="lime-debug" />
```

## Usage

```haxe
import lime.debug.Debug;

Debug.init({server: true, port: 7171, captureTrace: true, dumpOnError: true});

Debug.watch("player x", () -> player.x, "player");
Debug.begin("ai");
updateEnemies();
Debug.end("ai");
Debug.assert(health >= 0, "health went below zero");
Debug.command("god", args -> godMode = !godMode, "Toggle god mode");
```

Open `http://<device ip>:7171/` to see the live log and the list of routes:

| Route | What it returns |
| --- | --- |
| `/log?since=id&level=warn&category=name&search=text` | Log entries as JSON |
| `/log.txt` | The whole log |
| `/watch`, `/watch.txt` | Watched values |
| `/profile`, `/profile.txt` | Profiler scopes |
| `/trace/start`, `/trace/stop`, `/trace` | Record and download a Chrome trace |
| `/system` | Device, window, renderer and memory info |
| `/dump?reason=text` | Write a dump folder on the device |
| `/commands`, `/run?name=command&args=a,b` | List and run commands |

Add your own routes with `DebugServer.text`, `DebugServer.json` or `DebugServer.route`. Set `token` in the options to require `?token=` on every request.

Default shortcuts: F6 writes a dump, F7 starts and stops a trace. Change them with `Debug.bindKey`.

## Defines

| Define | Effect |
| --- | --- |
| `debug` | Turns the tools on |
| `lime_debug_force` | Turns them on in release builds |
| `lime_debug_off` | Turns them off in debug builds |

## Tests

```
haxe -cp source -cp tests -cp <lime>/src -debug -main TestDebug -neko test.n && neko test.n
```
