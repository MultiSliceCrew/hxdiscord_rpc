package hxdiscord_rpc;

enum abstract DiscordStatusText(Int) from Int to Int
{
	var Name = 0;

	var State = 1;

	var Details = 2;
}
