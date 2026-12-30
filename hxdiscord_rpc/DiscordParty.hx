package hxdiscord_rpc;

import hxdiscord_rpc.DiscordEvents.DiscordPresence;

/**
 * An online room that friends can join from Discord.
 *
 * ```haxe
 * DiscordParty.room('ABCD', 1, 4).apply(presence);
 * DiscordEvents.updatePresence(presence);
 * ```
 * The game of the friend gets `JoinGame(secret)`, and `DiscordParty.roomOf(secret)` is `ABCD` again.
 */
class DiscordParty
{
	/**
	 * The code of the room, as the game knows it.
	 */
	public var code(default, null):String;

	/**
	 * How many players are in the room.
	 */
	public var size:Int;

	/**
	 * How many players fit in the room.
	 */
	public var max:Int;

	/**
	 * Whether friends may join. A full room is closed by itself.
	 */
	public var open:Bool = true;

	/**
	 * Anyone in the same server can join without an invite.
	 */
	public var isPublic:Bool = false;

	/**
	 * More values for who joins, like the address of the server.
	 */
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

	/**
	 * The code of the room in the secret of `JoinGame`, or null when the secret is from something else.
	 */
	public static function roomOf(secret:Null<String>):Null<String>
	{
		var found:Null<Map<String, String>> = DiscordSecret.decode(secret);
		var code:Null<String> = found == null ? null : found.get('room');
		return code == null || code.length == 0 ? null : code;
	}

	/**
	 * Put the room in a presence. Discord doesn't show buttons next to a room that can be joined, so they are removed then.
	 */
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
