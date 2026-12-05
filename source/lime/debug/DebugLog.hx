package lime.debug;

import haxe.PosInfos;
import lime.app.Event;

class DebugLog
{
	public static var onLog(default, null):Event<LogEntry->Void> = new Event<LogEntry->Void>();

	public static var capacity:Int = 2000;
	public static var minLevel:LogLevel = TRACE;
	public static var printLevel:LogLevel = INFO;
	public static var printToConsole:Bool = true;
	public static var muted:Map<String, Bool> = new Map();

	public static var count(default, null):Int = 0;
	public static var errors(default, null):Int = 0;
	public static var warnings(default, null):Int = 0;

	static var entries:Array<LogEntry> = [];
	static var nextId:Int = 1;
	static var originalTrace:Null<(Dynamic, ?PosInfos) -> Void> = null;
	static var printing:Bool = false;

	#if sys
	static var file:Null<sys.io.FileOutput> = null;
	public static var filePath(default, null):Null<String> = null;
	#end

	public static function log(level:LogLevel, message:Dynamic, category:String = "main", ?pos:PosInfos):Null<LogEntry>
	{
		if (level < minLevel || muted.exists(category)) return null;

		var entry:LogEntry = {
			id: nextId++,
			time: haxe.Timer.stamp(),
			level: level,
			category: category,
			message: Std.string(message),
			source: pos == null ? "" : '${pos.fileName}:${pos.lineNumber}'
		};

		entries.push(entry);
		if (capacity > 0 && entries.length > capacity) entries.splice(0, entries.length - capacity);
		count++;
		if (level >= ERROR) errors++;
		else if (level == WARN) warnings++;

		if (printToConsole && level >= printLevel) print(entry);

		#if sys
		if (file != null)
		{
			try
			{
				file.writeString(format(entry) + "\n");
				file.flush();
			}
			catch (e:Dynamic)
			{
				file = null;
			}
		}
		#end

		onLog.dispatch(entry);
		return entry;
	}

	public static inline function trace(message:Dynamic, category:String = "main", ?pos:PosInfos):Void
		log(TRACE, message, category, pos);

	public static inline function info(message:Dynamic, category:String = "main", ?pos:PosInfos):Void
		log(INFO, message, category, pos);

	public static inline function warn(message:Dynamic, category:String = "main", ?pos:PosInfos):Void
		log(WARN, message, category, pos);

	public static inline function error(message:Dynamic, category:String = "main", ?pos:PosInfos):Void
		log(ERROR, message, category, pos);

	public static function since(id:Int, ?level:LogLevel, ?category:String):Array<LogEntry>
	{
		return [
			for (entry in entries)
				if (entry.id > id && (level == null || entry.level >= level) && (category == null || entry.category == category)) entry
		];
	}

	public static function last(count:Int = 50):Array<LogEntry>
	{
		return entries.slice(Std.int(Math.max(0, entries.length - count)));
	}

	public static function search(text:String, limit:Int = 100):Array<LogEntry>
	{
		var lower:String = text.toLowerCase();
		var result:Array<LogEntry> = [];
		var i:Int = entries.length - 1;
		while (i >= 0 && result.length < limit)
		{
			var entry:LogEntry = entries[i];
			if (entry.message.toLowerCase().indexOf(lower) >= 0 || entry.category.toLowerCase().indexOf(lower) >= 0) result.unshift(entry);
			i--;
		}
		return result;
	}

	public static function categories():Array<String>
	{
		var seen:Map<String, Bool> = new Map();
		for (entry in entries)
			seen.set(entry.category, true);
		var list:Array<String> = [for (key in seen.keys()) key];
		list.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
		return list;
	}

	public static function clear():Void
	{
		entries = [];
	}

	public static function format(entry:LogEntry):String
	{
		var seconds:Float = Math.round(entry.time * 1000) / 1000;
		var source:String = entry.source.length > 0 ? ' (${entry.source})' : "";
		return '[$seconds] [${entry.level.toString().toUpperCase()}] [${entry.category}] ${entry.message}$source';
	}

	public static function text(?entries:Array<LogEntry>):String
	{
		return [for (entry in (entries == null ? DebugLog.entries : entries)) format(entry)].join("\n");
	}

	public static function captureTrace(category:String = "trace"):Void
	{
		if (originalTrace != null) return;
		originalTrace = haxe.Log.trace;
		haxe.Log.trace = (value:Dynamic, ?pos:PosInfos) ->
		{
			var message:String = Std.string(value);
			if (pos != null && pos.customParams != null) message += " " + pos.customParams.join(" ");
			var level:LogLevel = INFO;
			var lower:String = message.toLowerCase();
			if (lower.indexOf("error") >= 0) level = ERROR;
			else if (lower.indexOf("warn") >= 0) level = WARN;
			var wasPrinting:Bool = printToConsole;
			printToConsole = false;
			log(level, message, category, pos);
			printToConsole = wasPrinting;
			if (originalTrace != null) originalTrace(value, pos);
		};
	}

	public static function releaseTrace():Void
	{
		if (originalTrace == null) return;
		haxe.Log.trace = originalTrace;
		originalTrace = null;
	}

	#if sys
	public static function openFile(path:String, append:Bool = false):Bool
	{
		closeFile();
		try
		{
			var directory:String = haxe.io.Path.directory(path);
			if (directory.length > 0 && !sys.FileSystem.exists(directory)) sys.FileSystem.createDirectory(directory);
			file = append ? sys.io.File.append(path, false) : sys.io.File.write(path, false);
			filePath = path;
			return true;
		}
		catch (e:Dynamic)
		{
			file = null;
			filePath = null;
			return false;
		}
	}

	public static function closeFile():Void
	{
		if (file != null)
		{
			try
			{
				file.close();
			}
			catch (e:Dynamic) {}
		}
		file = null;
		filePath = null;
	}
	#end

	static function print(entry:LogEntry):Void
	{
		if (printing) return;
		printing = true;
		var line:String = format(entry);
		#if sys
		Sys.println(line);
		#elseif js
		js.Syntax.code("console.log({0})", line);
		#end
		printing = false;
	}
}
