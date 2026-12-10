package hxdiscord_rpc;

class DiscordRateLimit
{
	public var max:Int;
	public var window:Float;
	public var count(get, never):Int;

	var times:Array<Float> = [];

	public function new(max:Int = 5, window:Float = 20)
	{
		this.max = max;
		this.window = window;
	}

	public function canSend(now:Float):Bool
	{
		prune(now);
		return max <= 0 || times.length < max;
	}

	public function record(now:Float):Void
	{
		prune(now);
		times.push(now);
	}

	public function waitTime(now:Float):Float
	{
		prune(now);
		if (max <= 0 || times.length < max)
			return 0;
		return Math.max(0, times[times.length - max] + window - now);
	}

	public function reset():Void
	{
		times.resize(0);
	}

	function prune(now:Float):Void
	{
		while (times.length > 0 && now - times[0] >= window)
			times.shift();
	}

	function get_count():Int
	{
		return times.length;
	}
}
