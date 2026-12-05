package lime.debug;

class SystemInfo
{
	public static var extra:Map<String, Void->Dynamic> = new Map();

	public static function collect():Dynamic
	{
		var info:Dynamic = {
			target: target(),
			debug: #if debug true #else false #end,
			uptime: Math.round(haxe.Timer.stamp() * 100) / 100
		};

		#if lime
		safe(info, "platform", () -> lime.system.System.platformName);
		safe(info, "platformVersion", () -> lime.system.System.platformVersion);
		safe(info, "deviceVendor", () -> lime.system.System.deviceVendor);
		safe(info, "deviceModel", () -> lime.system.System.deviceModel);
		safe(info, "displays", () -> lime.system.System.numDisplays);
		safe(info, "cpuCount", () -> lime.system.Hardware.cpuCount);
		safe(info, "systemRAM", () -> lime.system.Hardware.systemRAM);
		safe(info, "processMemory", () -> lime.system.Hardware.processMemory);
		safe(info, "peakProcessMemory", () -> lime.system.Hardware.peakProcessMemory);
		safe(info, "availableMemory", () -> lime.system.Hardware.availableMemory);
		safe(info, "window", () ->
		{
			var app = lime.app.Application.current;
			var window = app == null ? null : app.window;
			window == null ? null : {width: window.width, height: window.height, scale: window.scale, frameRate: window.frameRate, fullscreen: window.fullscreen};
		});
		safe(info, "renderer", () ->
		{
			var app = lime.app.Application.current;
			var context = app == null || app.window == null ? null : app.window.context;
			context == null ? null : Std.string(context.type) + " " + Std.string(context.version);
		});
		#end

		#if cpp
		safe(info, "gcMemory", () -> cpp.vm.Gc.memInfo64(cpp.vm.Gc.MEM_INFO_USAGE));
		safe(info, "gcReserved", () -> cpp.vm.Gc.memInfo64(cpp.vm.Gc.MEM_INFO_RESERVED));
		#end

		for (key => getter in extra)
			safe(info, key, getter);

		return info;
	}

	public static function text():String
	{
		var info:Dynamic = collect();
		return [for (field in Reflect.fields(info)) '$field: ${Std.string(Reflect.field(info, field))}'].join("\n");
	}

	static function safe(info:Dynamic, key:String, getter:Void->Dynamic):Void
	{
		try
		{
			Reflect.setField(info, key, getter());
		}
		catch (e:Dynamic) {}
	}

	static function target():String
	{
		#if cpp
		return "cpp";
		#elseif hl
		return "hl";
		#elseif neko
		return "neko";
		#elseif js
		return "js";
		#elseif eval
		return "eval";
		#else
		return "other";
		#end
	}
}
