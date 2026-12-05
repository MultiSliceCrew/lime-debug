package lime.debug;

typedef DebugOptions =
{
	@:optional var server:Bool;
	@:optional var port:Int;
	@:optional var host:String;
	@:optional var token:String;
	@:optional var captureTrace:Bool;
	@:optional var logFile:String;
	@:optional var dumpFolder:String;
	@:optional var dumpOnError:Bool;
	@:optional var profileFrames:Bool;
	@:optional var shortcuts:Bool;
	@:optional var builtInWatches:Bool;
}
