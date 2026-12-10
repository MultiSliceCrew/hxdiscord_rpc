package hxdiscord_rpc;

import hxdiscord_rpc.DiscordEvents;

class DiscordRotator
{
	public var interval:Float;
	public var index(default, null):Int = 0;
	public var length(get, never):Int;
	public var onRotate:Null<Int->Void> = null;

	var steps:Array<DiscordPresence->Void> = [];
	var timer:Float = 0;

	public function new(interval:Float = 16)
	{
		this.interval = interval;
	}

	public function add(step:DiscordPresence->Void):DiscordRotator
	{
		steps.push(step);
		return this;
	}

	public function addLine(?details:String, ?state:String):DiscordRotator
	{
		return add(presence ->
		{
			if (details != null)
				presence.details = details;
			if (state != null)
				presence.state = state;
		});
	}

	public function clear():Void
	{
		steps.resize(0);
		index = 0;
		timer = 0;
	}

	public function update(elapsed:Float):Bool
	{
		if (steps.length < 2 || interval <= 0)
			return false;
		timer += elapsed;
		if (timer < interval)
			return false;
		timer -= interval;
		if (timer > interval)
			timer = 0;
		index = (index + 1) % steps.length;
		if (onRotate != null)
			onRotate(index);
		return true;
	}

	public function apply(base:DiscordPresence):DiscordPresence
	{
		var result:DiscordPresence = base.copy();
		if (steps.length > 0)
			steps[index % steps.length](result);
		return result;
	}

	function get_length():Int
	{
		return steps.length;
	}
}
