package;

import lime.debug.*;

class TestDebug
{
	static var failed:Bool = false;

	static function check(condition:Bool, label:String):Void
	{
		if (!condition)
		{
			failed = true;
			Sys.println('FAIL $label');
		}
	}

	static function request(port:Int, path:String):String
	{
		var socket = new sys.net.Socket();
		socket.connect(new sys.net.Host("127.0.0.1"), port);
		socket.output.writeString('GET $path HTTP/1.1\r\nHost: x\r\n\r\n');
		for (i in 0...50)
		{
			DebugServer.poll();
			Sys.sleep(0.01);
		}
		var text:String = socket.input.readAll().toString();
		socket.close();
		return text;
	}

	static function body(response:String):String
	{
		var index:Int = response.indexOf("\r\n\r\n");
		return index < 0 ? "" : response.substr(index + 4);
	}

	static function main():Void
	{
		DebugLog.printToConsole = false;
		Debug.init({builtInWatches: false});
		check(Debug.initialized, "init");

		Debug.log("hello", "test");
		Debug.warn("careful", "test");
		DebugLog.trace("hidden", "noise");
		DebugLog.muted.set("noise", true);
		DebugLog.info("muted", "noise");
		check(DebugLog.search("hello").length == 1, "search");
		check(DebugLog.since(0, WARN).length == 1, "level filter");
		check(DebugLog.categories().indexOf("noise") >= 0, "categories");
		check(DebugLog.search("muted").length == 0, "muted");

		var counter:Int = 0;
		Watch.add("counter", () -> ++counter, "test");
		Watch.sample();
		Watch.sample();
		Watch.set("label", "abc");
		check(Watch.get("counter") == 3 && Watch.history("counter").length == 3, "watch history");
		check(Watch.text().indexOf("label: abc") >= 0, "watch text");

		Profiler.startRecording();
		Profiler.frameBegin();
		Profiler.measure("outer", () ->
		{
			Profiler.begin("inner");
			Sys.sleep(0.005);
			Profiler.end("inner");
		});
		var value:Int = Profiler.scope("scoped", () -> 5);
		Profiler.frameEnd();
		Profiler.stopRecording();
		check(value == 5, "scope result");
		var data:Array<Dynamic> = Profiler.data();
		check(data.length == 3 && data[0].name == "outer", "profile data " + data.map(d -> d.name));
		var trace:Dynamic = haxe.Json.parse(Profiler.chromeTrace());
		check((trace.traceEvents : Array<Dynamic>).length == 4, "chrome trace");

		check(!Debug.assert(1 > 2, "math"), "assert returns");
		Debug.assertMode = THROW;
		var threw:Bool = false;
		try
			Debug.assert(false)
		catch (e:Dynamic)
			threw = true;
		check(threw, "assert throws");
		Debug.assertMode = LOG;

		Debug.command("add", args -> Std.parseInt(args[0]) + Std.parseInt(args[1]), "Add");
		check(Debug.run("add", ["2", "3"]) == "5", "command");
		check(Debug.run("nope").indexOf("Unknown") == 0, "unknown command");

		var root:String = "dump_test";
		var path:Null<String> = DebugDump.write("unit test", root);
		check(path != null && sys.FileSystem.exists(path + "/log.txt") && sys.FileSystem.exists(path + "/trace.json"), "dump");
		DebugDump.maxDumps = 1;
		DebugDump.write("second", root);
		check(DebugDump.list(root).length == 1, "dump prune");
		for (entry in DebugDump.list(root))
		{
			for (file in sys.FileSystem.readDirectory('$root/$entry'))
				sys.FileSystem.deleteFile('$root/$entry/$file');
			sys.FileSystem.deleteDirectory('$root/$entry');
		}
		sys.FileSystem.deleteDirectory(root);

		var port:Int = 17171;
		check(DebugServer.start(port, "127.0.0.1"), "server start");
		var log:Array<Dynamic> = haxe.Json.parse(body(request(port, "/log?level=warn")));
		check(log.length >= 1 && log[0].message == "careful", "server log");
		check(body(request(port, "/run?name=add&args=4,5")) == "9", "server run");
		check(request(port, "/missing").indexOf("404") > 0, "server 404");
		var watch:Dynamic = haxe.Json.parse(body(request(port, "/watch")));
		check(Reflect.hasField(watch, "counter"), "server watch");
		check(body(request(port, "/")).indexOf("lime-debug") >= 0, "server index");
		DebugServer.token = "secret";
		check(request(port, "/log").indexOf("401") > 0, "token required");
		check(request(port, "/log?token=secret").indexOf("200 OK") > 0, "token ok");
		DebugServer.stop();

		Debug.shutdown();
		Sys.println(failed ? "FAILED" : "ALL OK");
		if (failed) Sys.exit(1);
	}
}
