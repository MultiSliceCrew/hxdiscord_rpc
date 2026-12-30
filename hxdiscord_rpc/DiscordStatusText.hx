package hxdiscord_rpc;

/**
 * The text that the member list shows next to the player.
 */
enum abstract DiscordStatusText(Int) from Int to Int
{
	/**
	 * The name of the game.
	 */
	var Name = 0;

	var State = 1;

	var Details = 2;
}
