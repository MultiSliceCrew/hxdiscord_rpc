package hxdiscord_rpc;

class DiscordAssets
{
	public static final aliases:Map<String, String> = [];

	public static function isUrl(value:Null<String>):Bool
	{
		return value != null && (StringTools.startsWith(value, 'https://') || StringTools.startsWith(value, 'http://') || StringTools.startsWith(value, 'mp:'));
	}

	public static function key(name:Null<String>):Null<String>
	{
		if (name == null)
			return null;
		var result:StringBuf = new StringBuf();
		var lower:String = StringTools.trim(name).toLowerCase();
		for (i in 0...lower.length)
		{
			var code:Int = StringTools.fastCodeAt(lower, i);
			if ((code >= 'a'.code && code <= 'z'.code) || (code >= '0'.code && code <= '9'.code) || code == '_'.code || code == '-'.code)
				result.addChar(code);
			else
				result.addChar('_'.code);
		}
		var text:String = result.toString();
		if (text.length > 32)
			text = text.substr(0, 32);
		return text.length == 0 ? null : text;
	}

	public static function resolve(name:Null<String>):Null<String>
	{
		if (name == null || name.length == 0)
			return null;
		var mapped:Null<String> = aliases.get(name);
		if (mapped != null)
			return mapped;
		if (isUrl(name))
			return name.length <= 256 ? name : null;
		return key(name);
	}

	public static function alias(name:String, keyOrUrl:String):Void
	{
		aliases.set(name, keyOrUrl);
	}
}
