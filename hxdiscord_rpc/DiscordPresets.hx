package hxdiscord_rpc;

import hxdiscord_rpc.DiscordEvents;

/**
 * Named presences read from data, so games and mods can change them without code.
 *
 * ```json
 * {
 *   "base": { "largeImageKey": "icon", "largeImageText": "My Game" },
 *   "song": { "extends": "base", "details": "{song}", "state": "{difficulty} - {accuracy}%" }
 * }
 * ```
 */
class DiscordPresets
{
	var presets:Map<String, Dynamic> = [];

	public function new(?data:Dynamic)
	{
		if (data != null)
			load(data);
	}

	public static function fromJson(text:String):DiscordPresets
	{
		return new DiscordPresets(haxe.Json.parse(text));
	}

	/**
	 * Add presets. One with the same name keeps the fields that the new one doesn't set.
	 */
	public function load(data:Dynamic):DiscordPresets
	{
		for (name in Reflect.fields(data))
			set(name, Reflect.field(data, name));
		return this;
	}

	public function set(name:String, preset:Dynamic):Void
	{
		if (preset == null || !Reflect.isObject(preset))
			return;
		var target:Dynamic = presets.get(name) ?? {};
		for (field in Reflect.fields(preset))
			Reflect.setField(target, field, Reflect.field(preset, field));
		presets.set(name, target);
	}

	public function exists(name:String):Bool
	{
		return presets.exists(name);
	}

	public function names():Array<String>
	{
		return [for (name in presets.keys()) name];
	}

	public function get(name:String, ?values:Map<String, String>):Null<DiscordPresence>
	{
		if (!presets.exists(name))
			return null;
		var chain:Array<Dynamic> = [];
		var visited:Array<String> = [];
		var current:Null<String> = name;
		while (current != null && presets.exists(current) && !visited.contains(current))
		{
			visited.push(current);
			var preset:Dynamic = presets.get(current);
			chain.unshift(preset);
			var parent:Dynamic = Reflect.field(preset, 'extends');
			current = parent == null ? null : Std.string(parent);
		}
		var presence:DiscordPresence = new DiscordPresence();
		for (preset in chain)
			presence.merge(DiscordPresence.fromDynamic(preset));
		return values == null ? presence : presence.fill(values);
	}
}
