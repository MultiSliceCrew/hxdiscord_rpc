package hxdiscord_rpc;

/**
 * What the player is doing, which is the first word that Discord shows.
 */
enum abstract DiscordActivityKind(Int) from Int to Int
{
	var Playing = 0;
	var Listening = 2;
	var Watching = 3;
	var Competing = 5;

	/**
	 * Whether Discord accepts this value from a game.
	 */
	public var known(get, never):Bool;

	inline function get_known():Bool
	{
		return this == 0 || this == 2 || this == 3 || this == 5;
	}
}
