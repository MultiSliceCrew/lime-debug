package lime.debug;

typedef LogEntry =
{
	var id:Int;
	var time:Float;
	var level:LogLevel;
	var category:String;
	var message:String;
	var source:String;
}
