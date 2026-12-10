package hxdiscord_rpc;

import hxdiscord_rpc.DiscordEvents;

typedef DiscordPresenceLayer =
{
	var id:String;
	var presence:DiscordPresence;
	var priority:Int;
	var order:Int;
}

class DiscordPresenceStack
{
	public var base:DiscordPresence = new DiscordPresence();
	public var autoApply:Bool = true;
	public var layers(get, never):Int;

	var entries:Array<DiscordPresenceLayer> = [];
	var counter:Int = 0;

	public function new(?base:DiscordPresence)
	{
		if (base != null)
			this.base = base;
	}

	public function setBase(presence:DiscordPresence):DiscordPresenceStack
	{
		base = presence;
		changed();
		return this;
	}

	public function push(id:String, presence:DiscordPresence, priority:Int = 0):DiscordPresenceStack
	{
		for (entry in entries)
			if (entry.id == id)
			{
				entry.presence = presence;
				entry.priority = priority;
				sort();
				changed();
				return this;
			}
		entries.push({id: id, presence: presence, priority: priority, order: counter++});
		sort();
		changed();
		return this;
	}

	public function pop(id:String):Bool
	{
		for (entry in entries)
			if (entry.id == id)
			{
				entries.remove(entry);
				changed();
				return true;
			}
		return false;
	}

	public function has(id:String):Bool
	{
		for (entry in entries)
			if (entry.id == id)
				return true;
		return false;
	}

	public function clear():Void
	{
		entries.resize(0);
		changed();
	}

	public function current():DiscordPresence
	{
		var result:DiscordPresence = base.copy();
		for (entry in entries)
			result.merge(entry.presence);
		return result;
	}

	public function top():Null<String>
	{
		return entries.length == 0 ? null : entries[entries.length - 1].id;
	}

	public function apply():Void
	{
		DiscordEvents.updatePresence(current());
	}

	function changed():Void
	{
		if (autoApply)
			apply();
	}

	function sort():Void
	{
		entries.sort((a, b) -> a.priority != b.priority ? a.priority - b.priority : a.order - b.order);
	}

	function get_layers():Int
	{
		return entries.length;
	}
}
