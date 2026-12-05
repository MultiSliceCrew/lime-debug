package lime.debug;

class DebugDump
{
	public static var folder:String = "dump";
	public static var maxDumps:Int = 10;
	public static var sections:Map<String, Void->String> = new Map();

	public static function build(reason:String = "manual"):Map<String, String>
	{
		var files:Map<String, String> = new Map();
		files.set("summary.txt", 'reason: $reason\n' + SystemInfo.text());
		files.set("log.txt", DebugLog.text());
		files.set("watches.txt", Watch.text());
		files.set("profile.txt", Profiler.report(50));
		files.set("trace.json", Profiler.chromeTrace());
		for (name => getter in sections)
		{
			try
			{
				files.set(name, getter());
			}
			catch (e:Dynamic)
			{
				files.set(name, "error: " + Std.string(e));
			}
		}
		return files;
	}

	#if sys
	public static function write(reason:String = "manual", ?root:String):Null<String>
	{
		var base:String = root == null ? folder : root;
		var stamp:String = DateTools.format(Date.now(), "%Y-%m-%d_%H-%M-%S");
		var directory:String = haxe.io.Path.join([base, '${stamp}_${safeName(reason)}']);
		try
		{
			createTree(directory);
			for (name => content in build(reason))
				sys.io.File.saveContent(haxe.io.Path.join([directory, name]), content);
			prune(base);
			DebugLog.info('Dump written to $directory', "debug");
			return directory;
		}
		catch (e:Dynamic)
		{
			DebugLog.error('Could not write dump: $e', "debug");
			return null;
		}
	}

	public static function list(?root:String):Array<String>
	{
		var base:String = root == null ? folder : root;
		if (!sys.FileSystem.exists(base)) return [];
		var entries:Array<String> = [for (entry in sys.FileSystem.readDirectory(base)) if (sys.FileSystem.isDirectory(haxe.io.Path.join([base, entry]))) entry];
		entries.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
		return entries;
	}

	static function prune(base:String):Void
	{
		if (maxDumps <= 0) return;
		var entries:Array<String> = list(base);
		while (entries.length > maxDumps)
			removeTree(haxe.io.Path.join([base, entries.shift()]));
	}

	static function removeTree(path:String):Void
	{
		if (!sys.FileSystem.exists(path)) return;
		if (sys.FileSystem.isDirectory(path))
		{
			for (entry in sys.FileSystem.readDirectory(path))
				removeTree(haxe.io.Path.join([path, entry]));
			sys.FileSystem.deleteDirectory(path);
		}
		else
			sys.FileSystem.deleteFile(path);
	}

	static function createTree(path:String):Void
	{
		if (path.length == 0 || sys.FileSystem.exists(path)) return;
		createTree(haxe.io.Path.directory(path));
		sys.FileSystem.createDirectory(path);
	}
	#end

	static function safeName(text:String):String
	{
		var result:StringBuf = new StringBuf();
		for (i in 0...Std.int(Math.min(32, text.length)))
		{
			var code:Int = text.charCodeAt(i);
			var ok:Bool = (code >= 48 && code <= 57) || (code >= 65 && code <= 90) || (code >= 97 && code <= 122) || code == 45 || code == 95;
			result.addChar(ok ? code : 95);
		}
		var name:String = result.toString();
		return name.length == 0 ? "dump" : name;
	}
}
