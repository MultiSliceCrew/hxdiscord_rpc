package hxdiscord_rpc;

import hxdiscord_rpc.DiscordEvents.DiscordPresence;

class DiscordParty
{
	public var code(default, null):String;

	public var size:Int;

	public var max:Int;

	public var open:Bool = true;

	public var isPublic:Bool = false;

	public var values:Map<String, String>;

	function new(code:String, size:Int, max:Int, ?values:Map<String, String>)
	{
		this.code = code;
		this.size = size;
		this.max = max;
		this.values = values ?? [];
	}

	public static function room(code:String, size:Int, max:Int, ?values:Map<String, String>):DiscordParty
	{
		return new DiscordParty(code, size, max, values);
	}

	public static function roomOf(secret:Null<String>):Null<String>
	{
		var found:Null<Map<String, String>> = DiscordSecret.decode(secret);
		var code:Null<String> = found == null ? null : found.get('room');
		return code == null || code.length == 0 ? null : code;
	}

	public function apply(presence:DiscordPresence):DiscordPresence
	{
		var players:Int = size < 1 ? 1 : size;
		presence.setParty(DiscordSecret.partyId(code), players, max < players ? players : max, isPublic ? 1 : 0);
		presence.joinSecret = null;
		if (!open || (max > 0 && players >= max))
			return presence;
		var packed:Map<String, String> = values.copy();
		packed.set('room', code);
		presence.joinSecret = DiscordSecret.encode(packed);
		return presence.joinSecret == null ? presence : presence.clearButtons();
	}
}
