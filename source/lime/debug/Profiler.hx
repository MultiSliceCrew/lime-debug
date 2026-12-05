package lime.debug;

private class ProfileStat
{
	public var name:String;
	public var calls:Int = 0;
	public var total:Float = 0;
	public var max:Float = 0;
	public var last:Float = 0;
	public var frameTotal:Float = 0;
	public var lastFrame:Float = 0;

	public function new(name:String)
	{
		this.name = name;
	}
}

typedef TraceEvent =
{
	var name:String;
	var start:Float;
	var duration:Float;
	var depth:Int;
	var thread:Int;
}

class Profiler
{
	public static var enabled:Bool = true;
	public static var recording(default, null):Bool = false;
	public static var maxEvents:Int = 200000;
	public static var frameCount(default, null):Int = 0;
	public static var lastFrameTime(default, null):Float = 0;
	public static var slowFrameMs:Float = 50;
	public static var slowFrames(default, null):Int = 0;

	static var stats:Map<String, ProfileStat> = new Map();
	static var stack:Array<{name:String, start:Float}> = [];
	static var events:Array<TraceEvent> = [];
	static var origin:Float = haxe.Timer.stamp();
	static var frameStart:Float = -1;
	static var frameTimes:Array<Float> = [];

	public static inline function now():Float
	{
		return haxe.Timer.stamp() * 1000;
	}

	public static function begin(name:String):Void
	{
		if (!enabled) return;
		stack.push({name: name, start: now()});
	}

	public static function end(?name:String):Float
	{
		if (!enabled || stack.length == 0) return 0;
		var index:Int = stack.length - 1;
		if (name != null)
		{
			while (index >= 0 && stack[index].name != name)
				index--;
			if (index < 0) return 0;
		}
		var scope = stack[index];
		stack.splice(index, stack.length - index);
		var duration:Float = now() - scope.start;
		record(scope.name, scope.start, duration, index);
		return duration;
	}

	public static function scope<T>(name:String, work:Void->T):T
	{
		begin(name);
		try
		{
			var result:T = work();
			end(name);
			return result;
		}
		catch (e:Dynamic)
		{
			end(name);
			throw e;
		}
	}

	public static function measure(name:String, work:Void->Void):Float
	{
		begin(name);
		try
		{
			work();
		}
		catch (e:Dynamic)
		{
			end(name);
			throw e;
		}
		return end(name);
	}

	public static function mark(name:String):Void
	{
		if (!enabled) return;
		record(name, now(), 0, stack.length);
	}

	public static function frameBegin():Void
	{
		frameStart = now();
		for (stat in stats)
		{
			stat.lastFrame = stat.frameTotal;
			stat.frameTotal = 0;
		}
	}

	public static function frameEnd():Void
	{
		if (frameStart < 0) return;
		lastFrameTime = now() - frameStart;
		frameTimes.push(lastFrameTime);
		if (frameTimes.length > 600) frameTimes.shift();
		frameCount++;
		if (lastFrameTime >= slowFrameMs)
		{
			slowFrames++;
			DebugLog.warn('Slow frame ${Math.round(lastFrameTime)}ms' + topOfFrame(), "profiler");
		}
		if (recording) pushEvent({name: "frame", start: frameStart, duration: lastFrameTime, depth: -1, thread: 0});
		frameStart = -1;
	}

	public static function startRecording(clear:Bool = true):Void
	{
		if (clear) events = [];
		origin = haxe.Timer.stamp();
		recording = true;
	}

	public static function stopRecording():Int
	{
		recording = false;
		return events.length;
	}

	public static function reset():Void
	{
		stats.clear();
		stack = [];
		events = [];
		frameTimes = [];
		frameCount = 0;
		slowFrames = 0;
	}

	public static function averageFrame():Float
	{
		if (frameTimes.length == 0) return 0;
		var total:Float = 0;
		for (time in frameTimes)
			total += time;
		return total / frameTimes.length;
	}

	public static function percentileFrame(percent:Float):Float
	{
		if (frameTimes.length == 0) return 0;
		var sortedTimes:Array<Float> = frameTimes.copy();
		sortedTimes.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
		var index:Int = Std.int(Math.min(sortedTimes.length - 1, Math.max(0, Math.ceil(percent / 100 * sortedTimes.length) - 1)));
		return sortedTimes[index];
	}

	public static function data(limit:Int = 50):Array<Dynamic>
	{
		var list:Array<ProfileStat> = [for (stat in stats) stat];
		list.sort((a, b) -> b.total > a.total ? 1 : (b.total < a.total ? -1 : 0));
		return [
			for (stat in list.slice(0, limit))
				{
					name: stat.name,
					calls: stat.calls,
					total: round(stat.total),
					average: round(stat.total / Math.max(1, stat.calls)),
					max: round(stat.max),
					last: round(stat.last),
					lastFrame: round(stat.lastFrame)
				}
		];
	}

	public static function report(limit:Int = 15):String
	{
		var lines:Array<String> = [
			'frames: $frameCount, average ${round(averageFrame())}ms, p95 ${round(percentileFrame(95))}ms, p99 ${round(percentileFrame(99))}ms, slow: $slowFrames'
		];
		for (item in data(limit))
			lines.push('${item.name}: ${item.calls} calls, total ${item.total}ms, avg ${item.average}ms, max ${item.max}ms');
		return lines.join("\n");
	}

	public static function chromeTrace():String
	{
		var buffer:StringBuf = new StringBuf();
		buffer.add('{"traceEvents":[');
		var first:Bool = true;
		var base:Float = origin * 1000;
		for (event in events)
		{
			if (!first) buffer.add(",");
			first = false;
			var start:Float = Math.round((event.start - base) * 1000);
			if (event.duration <= 0)
				buffer.add('{"name":${haxe.Json.stringify(event.name)},"ph":"i","s":"t","ts":$start,"pid":1,"tid":${event.thread}}');
			else
				buffer.add('{"name":${haxe.Json.stringify(event.name)},"ph":"X","ts":$start,"dur":${Math.round(event.duration * 1000)},"pid":1,"tid":${event.thread}}');
		}
		buffer.add('],"displayTimeUnit":"ms"}');
		return buffer.toString();
	}

	static function record(name:String, start:Float, duration:Float, depth:Int):Void
	{
		var stat:Null<ProfileStat> = stats.get(name);
		if (stat == null) stats.set(name, stat = new ProfileStat(name));
		stat.calls++;
		stat.total += duration;
		stat.last = duration;
		stat.frameTotal += duration;
		if (duration > stat.max) stat.max = duration;
		if (recording) pushEvent({name: name, start: start, duration: duration, depth: depth, thread: 0});
	}

	static function pushEvent(event:TraceEvent):Void
	{
		if (events.length >= maxEvents)
		{
			recording = false;
			DebugLog.warn('Profiler recording stopped at $maxEvents events', "profiler");
			return;
		}
		events.push(event);
	}

	static function topOfFrame():String
	{
		var best:Null<ProfileStat> = null;
		for (stat in stats)
			if (stat.frameTotal > 0 && (best == null || stat.frameTotal > best.frameTotal)) best = stat;
		return best == null ? "" : ', most in ${best.name} (${Math.round(best.frameTotal)}ms)';
	}

	static inline function round(value:Float):Float
	{
		return Math.round(value * 100) / 100;
	}
}
