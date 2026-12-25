package hxdiscord_rpc;

/**
 * Packs small values in the text Discord hands to the player who joins a party.
 */
class DiscordSecret
{
	public static inline final MAX_LENGTH:Int = 128;

	/**
	 * @return The packed text, or null when it doesn't fit in what Discord accepts.
	 */
	public static function encode(values:Map<String, String>):Null<String>
	{
		var names:Array<String> = [for (name in values.keys()) name];
		names.sort((a, b) -> a < b ? -1 : a > b ? 1 : 0);
		var parts:Array<String> = [];
		for (name in names)
		{
			var value:Null<String> = values.get(name);
			if (value != null)
				parts.push(StringTools.urlEncode(name) + '=' + StringTools.urlEncode(value));
		}
		var text:String = parts.join('&');
		return text.length < 2 || text.length > MAX_LENGTH ? null : text;
	}

	public static function decode(secret:Null<String>):Map<String, String>
	{
		var values:Map<String, String> = [];
		if (secret == null)
			return values;
		for (part in secret.split('&'))
		{
			var split:Int = part.indexOf('=');
			if (split > 0)
				values.set(StringTools.urlDecode(part.substr(0, split)), StringTools.urlDecode(part.substr(split + 1)));
		}
		return values;
	}

	/**
	 * A party id that is always the same for a room and never equal to its secret.
	 */
	public static function partyId(room:String):String
	{
		return haxe.crypto.Sha1.encode('party:' + room).substr(0, 32);
	}
}
