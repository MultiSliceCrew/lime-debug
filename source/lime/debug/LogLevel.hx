package lime.debug;

enum abstract LogLevel(Int) from Int to Int
{
	var TRACE = 0;
	var INFO = 1;
	var WARN = 2;
	var ERROR = 3;
	var FATAL = 4;

	@:op(A >= B) static function gte(a:LogLevel, b:LogLevel):Bool;
	@:op(A < B) static function lt(a:LogLevel, b:LogLevel):Bool;

	public static function fromString(value:String):LogLevel
	{
		return switch (value == null ? "" : value.toLowerCase())
		{
			case "trace": TRACE;
			case "warn" | "warning": WARN;
			case "error": ERROR;
			case "fatal": FATAL;
			default: INFO;
		}
	}

	public function toString():String
	{
		return switch ((cast this : LogLevel))
		{
			case TRACE: "trace";
			case INFO: "info";
			case WARN: "warn";
			case ERROR: "error";
			case FATAL: "fatal";
		}
	}
}
