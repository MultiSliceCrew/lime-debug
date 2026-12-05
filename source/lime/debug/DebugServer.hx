package lime.debug;

#if sys
import haxe.io.Bytes;
import sys.net.Host;
import sys.net.Socket;

typedef DebugResponse =
{
	var status:Int;
	var type:String;
	var body:String;
}

private typedef PendingClient =
{
	var socket:Socket;
	var data:StringBuf;
	var started:Float;
}

class DebugServer
{
	public static var running(default, null):Bool = false;
	public static var port(default, null):Int = 0;
	public static var host(default, null):String = "";
	public static var token:Null<String> = null;
	public static var maxClients:Int = 8;
	public static var requestTimeout:Float = 5;
	public static var maxRequestBytes:Int = 16384;
	public static var requests(default, null):Int = 0;

	static var server:Null<Socket> = null;
	static var clients:Array<PendingClient> = [];
	static var routes:Map<String, Map<String, String>->DebugResponse> = new Map();
	static var routeHelp:Map<String, String> = new Map();
	static var buffer:Bytes = Bytes.alloc(4096);

	public static function start(port:Int = 7171, host:String = "0.0.0.0", ?token:String):Bool
	{
		stop();
		try
		{
			var socket = new Socket();
			socket.bind(new Host(host), port);
			socket.listen(maxClients);
			socket.setBlocking(false);
			server = socket;
			DebugServer.port = port;
			DebugServer.host = host;
			DebugServer.token = token;
			running = true;
			registerDefaults();
			DebugLog.info('Debug server on http://$host:$port/', "debug");
			return true;
		}
		catch (e:Dynamic)
		{
			DebugLog.error('Debug server could not start on port $port: $e', "debug");
			server = null;
			running = false;
			return false;
		}
	}

	public static function stop():Void
	{
		for (client in clients)
			closeSocket(client.socket);
		clients = [];
		if (server != null) closeSocket(server);
		server = null;
		running = false;
	}

	public static function route(path:String, handler:Map<String, String>->DebugResponse, ?help:String):Void
	{
		routes.set(normalize(path), handler);
		if (help != null) routeHelp.set(normalize(path), help);
	}

	public static function text(path:String, handler:Map<String, String>->String, ?help:String):Void
	{
		route(path, query -> {status: 200, type: "text/plain; charset=utf-8", body: handler(query)}, help);
	}

	public static function json(path:String, handler:Map<String, String>->Dynamic, ?help:String):Void
	{
		route(path, query -> {status: 200, type: "application/json; charset=utf-8", body: haxe.Json.stringify(handler(query))}, help);
	}

	public static function unroute(path:String):Void
	{
		routes.remove(normalize(path));
		routeHelp.remove(normalize(path));
	}

	public static function poll():Void
	{
		if (!running || server == null) return;

		for (i in 0...maxClients)
		{
			if (clients.length >= maxClients) break;
			var socket:Null<Socket> = null;
			try
			{
				socket = server.accept();
			}
			catch (e:Dynamic)
			{
				break;
			}
			if (socket == null) break;
			try
			{
				socket.setBlocking(false);
			}
			catch (e:Dynamic) {}
			clients.push({socket: socket, data: new StringBuf(), started: haxe.Timer.stamp()});
		}

		for (client in clients.copy())
		{
			var closed:Bool = false;
			try
			{
				while (true)
				{
					var count:Int = client.socket.input.readBytes(buffer, 0, buffer.length);
					if (count <= 0) break;
					client.data.add(buffer.getString(0, count));
					if (client.data.length > maxRequestBytes) break;
				}
			}
			catch (e:haxe.io.Eof)
			{
				closed = true;
			}
			catch (e:Dynamic) {}

			var raw:String = client.data.toString();
			if (raw.indexOf("\r\n\r\n") >= 0 || raw.indexOf("\n\n") >= 0 || raw.length > maxRequestBytes)
			{
				respond(client.socket, handle(raw));
				drop(client);
			}
			else if (closed || haxe.Timer.stamp() - client.started > requestTimeout)
			{
				drop(client);
			}
		}
	}

	public static function handle(raw:String):DebugResponse
	{
		var line:String = raw.split("\n")[0];
		var parts:Array<String> = StringTools.trim(line).split(" ");
		if (parts.length < 2) return error(400, "Bad request");
		var method:String = parts[0].toUpperCase();
		if (method == "OPTIONS") return {status: 204, type: "text/plain", body: ""};
		if (method != "GET" && method != "POST") return error(405, "Only GET and POST");

		var target:String = parts[1];
		var question:Int = target.indexOf("?");
		var path:String = normalize(question >= 0 ? target.substr(0, question) : target);
		var query:Map<String, String> = parseQuery(question >= 0 ? target.substr(question + 1) : "");

		var body:Int = raw.indexOf("\r\n\r\n");
		if (body >= 0 && method == "POST") query.set("body", raw.substr(body + 4));

		if (token != null && token.length > 0 && query.get("token") != token) return error(401, "Missing or wrong token");

		var handler = routes.get(path);
		if (handler == null) return error(404, 'No route $path');

		requests++;
		try
		{
			return handler(query);
		}
		catch (e:Dynamic)
		{
			return error(500, Std.string(e));
		}
	}

	public static function parseQuery(text:String):Map<String, String>
	{
		var result:Map<String, String> = new Map();
		if (text == null || text.length == 0) return result;
		for (pair in text.split("&"))
		{
			if (pair.length == 0) continue;
			var equals:Int = pair.indexOf("=");
			var key:String = equals >= 0 ? pair.substr(0, equals) : pair;
			var value:String = equals >= 0 ? pair.substr(equals + 1) : "";
			result.set(decode(key), decode(value));
		}
		return result;
	}

	public static function routeList():Array<String>
	{
		var list:Array<String> = [for (key in routes.keys()) key];
		list.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
		return list;
	}

	static function registerDefaults():Void
	{
		route("/", _ -> {status: 200, type: "text/html; charset=utf-8", body: index()});
		json("/log", query ->
		{
			var since:Int = number(query.get("since"), 0);
			var level:Null<LogLevel> = query.exists("level") ? LogLevel.fromString(query.get("level")) : null;
			var entries = query.exists("search") ? DebugLog.search(query.get("search")) : DebugLog.since(since, level, query.get("category"));
			[for (entry in entries) {id: entry.id, time: entry.time, level: entry.level.toString(), category: entry.category, message: entry.message, source: entry.source}];
		}, "Log entries, ?since=id&level=warn&category=name&search=text");
		text("/log.txt", _ -> DebugLog.text(), "The whole log as text");
		json("/watch", _ -> Watch.snapshot(), "Watched values with history");
		text("/watch.txt", _ -> Watch.text(), "Watched values as text");
		json("/profile", query -> Profiler.data(number(query.get("limit"), 50)), "Profiler scopes");
		text("/profile.txt", _ -> Profiler.report(50), "Profiler report");
		route("/trace", _ -> {status: 200, type: "application/json", body: Profiler.chromeTrace()}, "Chrome trace, open it in ui.perfetto.dev");
		text("/trace/start", _ ->
		{
			Profiler.startRecording();
			"recording";
		}, "Start recording a trace");
		text("/trace/stop", _ -> 'stopped, ${Profiler.stopRecording()} events', "Stop recording");
		json("/system", _ -> SystemInfo.collect(), "Device and memory info");
		text("/dump", query -> Std.string(DebugDump.write(query.exists("reason") ? query.get("reason") : "remote")), "Write a dump folder");
		json("/commands", _ -> Debug.commandList(), "Commands you can run");
		text("/run", query ->
		{
			var name:Null<String> = query.get("name");
			if (name == null) throw "Use /run?name=command&args=a,b";
			var args:Array<String> = query.exists("args") && query.get("args").length > 0 ? query.get("args").split(",") : [];
			Debug.run(name, args);
		}, "Run a command, ?name=command&args=a,b");
		json("/routes", _ -> [for (path in routeList()) {path: path, help: routeHelp.get(path)}]);
	}

	static function index():String
	{
		var links:Array<String> = [];
		for (path in routeList())
			if (path != "/")
				links.push('<li><a href="$path${token != null && token.length > 0 ? '?token=$token' : ''}">$path</a> ${routeHelp.exists(path) ? escape(routeHelp.get(path)) : ""}</li>');
		return '<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>lime-debug</title>'
			+ '<style>body{font-family:monospace;background:#111;color:#ddd;padding:16px}a{color:#6cf}pre{white-space:pre-wrap;background:#000;padding:8px;max-height:60vh;overflow:auto}</style></head><body>'
			+ '<h2>lime-debug</h2><ul>${links.join("")}</ul><h3>Log</h3><pre id="log"></pre>'
			+ '<script>let last=0;const q=location.search?location.search.replace("?","&"):"";async function tick(){try{const r=await fetch("/log?since="+last+q);const list=await r.json();const el=document.getElementById("log");for(const e of list){last=e.id;el.textContent+="["+e.level+"] ["+e.category+"] "+e.message+"\\n";}el.scrollTop=el.scrollHeight;}catch(e){}setTimeout(tick,1000);}tick();</script>'
			+ '</body></html>';
	}

	static function respond(socket:Socket, response:DebugResponse):Void
	{
		var body:Bytes = Bytes.ofString(response.body == null ? "" : response.body);
		var head:String = 'HTTP/1.1 ${response.status} ${statusText(response.status)}\r\n'
			+ 'Content-Type: ${response.type}\r\n'
			+ 'Content-Length: ${body.length}\r\n'
			+ 'Access-Control-Allow-Origin: *\r\n'
			+ 'Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n'
			+ 'Cache-Control: no-store\r\n'
			+ 'Connection: close\r\n\r\n';
		try
		{
			socket.setBlocking(true);
			socket.output.writeString(head);
			socket.output.writeFullBytes(body, 0, body.length);
			socket.output.flush();
		}
		catch (e:Dynamic) {}
	}

	static function drop(client:PendingClient):Void
	{
		closeSocket(client.socket);
		clients.remove(client);
	}

	static function closeSocket(socket:Socket):Void
	{
		try
		{
			socket.close();
		}
		catch (e:Dynamic) {}
	}

	public static function number(text:Null<String>, fallback:Int):Int
	{
		if (text == null) return fallback;
		var value:Null<Int> = Std.parseInt(text);
		return value == null ? fallback : value;
	}

	static function error(status:Int, message:String):DebugResponse
	{
		return {status: status, type: "text/plain; charset=utf-8", body: message};
	}

	static function statusText(status:Int):String
	{
		return switch (status)
		{
			case 200: "OK";
			case 204: "No Content";
			case 400: "Bad Request";
			case 401: "Unauthorized";
			case 404: "Not Found";
			case 405: "Method Not Allowed";
			default: "Internal Server Error";
		}
	}

	static function normalize(path:String):String
	{
		if (path == null || path.length == 0) return "/";
		var result:String = path.charAt(0) == "/" ? path : "/" + path;
		while (result.length > 1 && StringTools.endsWith(result, "/"))
			result = result.substr(0, result.length - 1);
		return result;
	}

	static function decode(text:String):String
	{
		var decoded:Null<String> = StringTools.urlDecode(StringTools.replace(text, "+", " "));
		return decoded == null ? text : decoded;
	}

	static function escape(text:String):String
	{
		return StringTools.htmlEscape(text);
	}
}
#end
