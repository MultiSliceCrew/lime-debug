package lime.debug;

import haxe.PosInfos;
import lime.app.Event;

class Debug
{
	public static inline var ENABLED:Bool = #if ((debug || lime_debug_force) && !lime_debug_off) true #else false #end;

	public static var initialized(default, null):Bool = false;
	public static var assertMode:AssertMode = LOG;
	public static var dumpOnError:Bool = false;
	public static var onAssert(default, null):Event<String->Void> = new Event<String->Void>();

	static var commands:Map<String, {run:Array<String>->Dynamic, help:String}> = new Map();
	static var lastDump:Float = -1000;
	#if lime
	static var updateListener:Null<Float->Void> = null;
	static var renderListener:Null<lime.graphics.RenderContext->Void> = null;
	static var keyListener:Null<lime.ui.KeyCode->lime.ui.KeyModifier->Void> = null;
	static var shortcuts:Map<Int, {name:String, args:Array<String>}> = new Map();
	#end

	public static function init(?options:DebugOptions):Void
	{
		if (!ENABLED || initialized) return;
		initialized = true;
		if (options == null) options = {};

		if (options.captureTrace == true) DebugLog.captureTrace();
		#if sys
		if (options.logFile != null) DebugLog.openFile(options.logFile);
		if (options.dumpFolder != null) DebugDump.folder = options.dumpFolder;
		#end
		dumpOnError = options.dumpOnError == true;
		DebugLog.onLog.add(onLogEntry);

		registerDefaultCommands();
		if (options.builtInWatches != false) addBuiltInWatches();

		#if lime
		var app = lime.app.Application.current;
		if (app != null)
		{
			updateListener = update;
			app.onUpdate.add(updateListener, false, 1000);
			if (options.profileFrames != false && app.window != null)
			{
				renderListener = _ -> Profiler.frameEnd();
				app.window.onRender.add(renderListener, false, -1000);
			}
			if (options.shortcuts != false && app.window != null)
			{
				keyListener = onKey;
				app.window.onKeyDown.add(keyListener);
				bindKey(lime.ui.KeyCode.F6, "dump");
				bindKey(lime.ui.KeyCode.F7, "trace");
			}
		}
		#end

		#if sys
		if (options.server == true) DebugServer.start(options.port == null ? 7171 : options.port, options.host == null ? "0.0.0.0" : options.host, options.token);
		#end

		DebugLog.info("lime-debug ready", "debug");
	}

	public static function shutdown():Void
	{
		if (!initialized) return;
		initialized = false;
		DebugLog.onLog.remove(onLogEntry);
		#if lime
		var app = lime.app.Application.current;
		if (app != null)
		{
			if (updateListener != null) app.onUpdate.remove(updateListener);
			if (app.window != null && renderListener != null) app.window.onRender.remove(renderListener);
			if (app.window != null && keyListener != null) app.window.onKeyDown.remove(keyListener);
		}
		updateListener = null;
		renderListener = null;
		keyListener = null;
		#end
		#if sys
		DebugServer.stop();
		DebugLog.closeFile();
		#end
	}

	public static function update(deltaMs:Float):Void
	{
		if (!ENABLED) return;
		Profiler.frameBegin();
		Watch.update(deltaMs / 1000);
		#if sys
		DebugServer.poll();
		#end
	}

	public static inline function log(message:Dynamic, category:String = "main", ?pos:PosInfos):Void
	{
		if (ENABLED) DebugLog.info(message, category, pos);
	}

	public static inline function warn(message:Dynamic, category:String = "main", ?pos:PosInfos):Void
	{
		if (ENABLED) DebugLog.warn(message, category, pos);
	}

	public static inline function error(message:Dynamic, category:String = "main", ?pos:PosInfos):Void
	{
		if (ENABLED) DebugLog.error(message, category, pos);
	}

	public static inline function watch(name:String, getter:Void->Dynamic, group:String = "main"):Void
	{
		if (ENABLED) Watch.add(name, getter, group);
	}

	public static inline function value(name:String, value:Dynamic, group:String = "main"):Void
	{
		if (ENABLED) Watch.set(name, value, group);
	}

	public static inline function begin(name:String):Void
	{
		if (ENABLED) Profiler.begin(name);
	}

	public static inline function end(?name:String):Void
	{
		if (ENABLED) Profiler.end(name);
	}

	public static function assert(condition:Bool, ?message:String, ?pos:PosInfos):Bool
	{
		if (!ENABLED || condition) return condition;
		var text:String = 'Assertion failed' + (message != null ? ': $message' : '') + (pos != null ? ' at ${pos.fileName}:${pos.lineNumber}' : '');
		DebugLog.error(text, "assert", pos);
		onAssert.dispatch(text);
		switch (assertMode)
		{
			case THROW:
				throw text;
			case DUMP:
				dump("assert");
			case LOG:
		}
		return false;
	}

	public static function dump(reason:String = "manual"):Null<String>
	{
		if (!ENABLED) return null;
		#if sys
		lastDump = haxe.Timer.stamp();
		return DebugDump.write(reason);
		#else
		return null;
		#end
	}

	public static function command(name:String, run:Array<String>->Dynamic, help:String = ""):Void
	{
		commands.set(name.toLowerCase(), {run: run, help: help});
	}

	public static function removeCommand(name:String):Void
	{
		commands.remove(name.toLowerCase());
	}

	public static function run(name:String, ?args:Array<String>):String
	{
		var entry = commands.get(name.toLowerCase());
		if (entry == null) return 'Unknown command "$name"';
		try
		{
			var result:Dynamic = entry.run(args == null ? [] : args);
			DebugLog.info('> $name ${args == null ? "" : args.join(" ")}', "command");
			return result == null ? "ok" : Std.string(result);
		}
		catch (e:Dynamic)
		{
			DebugLog.error('Command $name failed: $e', "command");
			return 'error: $e';
		}
	}

	public static function commandList():Array<Dynamic>
	{
		var names:Array<String> = [for (name in commands.keys()) name];
		names.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
		return [for (name in names) {name: name, help: commands.get(name).help}];
	}

	#if lime
	public static function bindKey(key:lime.ui.KeyCode, commandName:String, ?args:Array<String>):Void
	{
		shortcuts.set(key, {name: commandName, args: args == null ? [] : args});
	}

	public static function unbindKey(key:lime.ui.KeyCode):Void
	{
		shortcuts.remove(key);
	}

	static function onKey(key:lime.ui.KeyCode, modifier:lime.ui.KeyModifier):Void
	{
		var shortcut = shortcuts.get(key);
		if (shortcut != null) DebugLog.info(run(shortcut.name, shortcut.args), "command");
	}
	#end

	static function registerDefaultCommands():Void
	{
		command("help", _ -> [for (item in commandList()) '${item.name}: ${item.help}'].join("\n"), "List the commands");
		command("dump", args -> Std.string(dump(args.length > 0 ? args[0] : "command")), "Write a dump folder");
		command("trace", _ ->
		{
			if (Profiler.recording)
			{
				var count:Int = Profiler.stopRecording();
				#if sys
				var path:String = haxe.io.Path.join([DebugDump.folder, 'trace_${DateTools.format(Date.now(), "%Y-%m-%d_%H-%M-%S")}.json']);
				try
				{
					if (!sys.FileSystem.exists(DebugDump.folder)) sys.FileSystem.createDirectory(DebugDump.folder);
					sys.io.File.saveContent(path, Profiler.chromeTrace());
					return 'saved $count events to $path';
				}
				catch (e:Dynamic) {}
				#end
				return 'stopped with $count events';
			}
			Profiler.startRecording();
			return "recording, run trace again to stop";
		}, "Start or stop recording a Chrome trace");
		command("profile", _ -> Profiler.report(), "Profiler report");
		command("watches", _ -> Watch.text(), "Watched values");
		command("system", _ -> SystemInfo.text(), "Device and memory info");
		command("log", args -> DebugLog.text(DebugLog.last(args.length > 0 ? parseNumber(args[0], 30) : 30)), "Last log lines");
		command("level", args ->
		{
			if (args.length > 0) DebugLog.minLevel = LogLevel.fromString(args[0]);
			return DebugLog.minLevel.toString();
		}, "Get or set the lowest log level kept");
		command("mute", args ->
		{
			for (category in args)
				DebugLog.muted.set(category, true);
			return [for (key in DebugLog.muted.keys()) key].join(", ");
		}, "Mute log categories");
		command("unmute", args ->
		{
			if (args.length == 0) DebugLog.muted.clear();
			for (category in args)
				DebugLog.muted.remove(category);
			return "ok";
		}, "Unmute log categories, all when none are given");
		#if cpp
		command("gc", args ->
		{
			cpp.vm.Gc.run(true);
			if (args.length > 0 && args[0] == "compact") cpp.vm.Gc.compact();
			return 'gc memory ${Math.round(cpp.vm.Gc.memInfo64(cpp.vm.Gc.MEM_INFO_USAGE) / 1048576)}MB';
		}, "Run a major collection, gc compact also compacts");
		#end
	}

	static function parseNumber(text:String, fallback:Int):Int
	{
		var value:Null<Int> = Std.parseInt(text);
		return value == null ? fallback : value;
	}

	static function addBuiltInWatches():Void
	{
		Watch.add("frame ms", () -> Math.round(Profiler.lastFrameTime * 100) / 100, "debug");
		Watch.add("frame avg ms", () -> Math.round(Profiler.averageFrame() * 100) / 100, "debug");
		Watch.add("log errors", () -> DebugLog.errors, "debug");
		#if cpp
		Watch.add("gc MB", () -> Math.round(cpp.vm.Gc.memInfo64(cpp.vm.Gc.MEM_INFO_USAGE) / 10485.76) / 100, "debug");
		#end
		#if lime
		Watch.add("process MB", () -> Math.round(lime.system.Hardware.processMemory / 10485.76) / 100, "debug");
		#end
	}

	static function onLogEntry(entry:LogEntry):Void
	{
		if (!dumpOnError || entry.level < ERROR || entry.category == "debug") return;
		if (haxe.Timer.stamp() - lastDump < 10) return;
		dump(entry.category + "_error");
	}
}

enum abstract AssertMode(Int)
{
	var LOG = 0;
	var THROW = 1;
	var DUMP = 2;
}
