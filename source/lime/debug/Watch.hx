package lime.debug;

private class WatchEntry
{
	public var name:String;
	public var getter:Void->Dynamic;
	public var group:String;
	public var value:Dynamic = null;
	public var history:Array<Float> = [];
	public var min:Float = Math.POSITIVE_INFINITY;
	public var max:Float = Math.NEGATIVE_INFINITY;
	public var failed:Bool = false;

	public function new(name:String, getter:Void->Dynamic, group:String)
	{
		this.name = name;
		this.getter = getter;
		this.group = group;
	}
}

class Watch
{
	public static var historySize:Int = 120;
	public static var interval:Float = 0.25;

	static var entries:Array<WatchEntry> = [];
	static var byName:Map<String, WatchEntry> = new Map();
	static var elapsed:Float = 0;

	public static function add(name:String, getter:Void->Dynamic, group:String = "main"):Void
	{
		remove(name);
		var entry = new WatchEntry(name, getter, group);
		entries.push(entry);
		byName.set(name, entry);
		sampleEntry(entry);
	}

	public static function set(name:String, value:Dynamic, group:String = "main"):Void
	{
		var entry:Null<WatchEntry> = byName.get(name);
		if (entry == null)
		{
			entry = new WatchEntry(name, null, group);
			entries.push(entry);
			byName.set(name, entry);
		}
		store(entry, value);
	}

	public static function remove(name:String):Bool
	{
		var entry:Null<WatchEntry> = byName.get(name);
		if (entry == null) return false;
		byName.remove(name);
		entries.remove(entry);
		return true;
	}

	public static function removeGroup(group:String):Int
	{
		var removed:Int = 0;
		for (entry in entries.copy())
			if (entry.group == group)
			{
				remove(entry.name);
				removed++;
			}
		return removed;
	}

	public static function clear():Void
	{
		entries = [];
		byName.clear();
	}

	public static function get(name:String):Dynamic
	{
		var entry:Null<WatchEntry> = byName.get(name);
		return entry == null ? null : entry.value;
	}

	public static function history(name:String):Array<Float>
	{
		var entry:Null<WatchEntry> = byName.get(name);
		return entry == null ? [] : entry.history.copy();
	}

	public static function names():Array<String>
	{
		return [for (entry in entries) entry.name];
	}

	public static function update(delta:Float):Void
	{
		elapsed += delta;
		if (elapsed < interval) return;
		elapsed = 0;
		sample();
	}

	public static function sample():Void
	{
		for (entry in entries)
			sampleEntry(entry);
	}

	public static function snapshot():Dynamic
	{
		var result:Dynamic = {};
		for (entry in entries)
		{
			var item:Dynamic = {group: entry.group, value: entry.value};
			if (entry.history.length > 0)
			{
				item.min = entry.min;
				item.max = entry.max;
				item.history = entry.history;
			}
			if (entry.failed) item.failed = true;
			Reflect.setField(result, entry.name, item);
		}
		return result;
	}

	public static function text():String
	{
		var lines:Array<String> = [];
		var group:String = null;
		for (entry in sorted())
		{
			if (entry.group != group)
			{
				group = entry.group;
				lines.push('[$group]');
			}
			var range:String = entry.history.length > 1 ? ' (min ${round(entry.min)}, max ${round(entry.max)})' : "";
			lines.push('  ${entry.name}: ${describe(entry.value)}$range');
		}
		return lines.join("\n");
	}

	static function sorted():Array<WatchEntry>
	{
		var list:Array<WatchEntry> = entries.copy();
		list.sort((a, b) -> a.group < b.group ? -1 : (a.group > b.group ? 1 : 0));
		return list;
	}

	static function sampleEntry(entry:WatchEntry):Void
	{
		if (entry.getter == null) return;
		try
		{
			store(entry, entry.getter());
			entry.failed = false;
		}
		catch (e:Dynamic)
		{
			entry.value = "error: " + Std.string(e);
			entry.failed = true;
		}
	}

	static function store(entry:WatchEntry, value:Dynamic):Void
	{
		entry.value = value;
		if (Std.isOfType(value, Float) || Std.isOfType(value, Int))
		{
			var number:Float = value;
			entry.history.push(number);
			if (entry.history.length > historySize) entry.history.shift();
			if (number < entry.min) entry.min = number;
			if (number > entry.max) entry.max = number;
		}
	}

	static function describe(value:Dynamic):String
	{
		if (Std.isOfType(value, Float) && !Std.isOfType(value, Int)) return Std.string(round(value));
		return Std.string(value);
	}

	static inline function round(value:Float):Float
	{
		return Math.round(value * 100) / 100;
	}
}
