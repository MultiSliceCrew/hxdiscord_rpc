package hxdiscord_rpc;

#if !cpp
#error 'Discord RPC supports only C++ target platforms.'
#end
import hxdiscord_rpc.Types;

typedef DiscordUserData =
{
	var userId:String;
	var username:String;
	var globalName:String;
	var discriminator:String;
	var avatar:String;
	var premiumType:Int;
	var bot:Bool;
}

enum DiscordEvent
{
	Ready(user:DiscordUserData);
	Disconnected(errorCode:Int, message:String);
	Errored(errorCode:Int, message:String);
	JoinGame(secret:String);
	SpectateGame(secret:String);
	JoinRequest(user:DiscordUserData);
	AuthorizationRequired;
}

class DiscordPresence
{
	public var type:Int = 0;
	public var state:String = null;
	public var details:String = null;
	public var startTimestamp:Float = 0;
	public var endTimestamp:Float = 0;
	public var largeImageKey:String = null;
	public var largeImageText:String = null;
	public var smallImageKey:String = null;
	public var smallImageText:String = null;
	public var partyId:String = null;
	public var partySize:Int = 0;
	public var partyMax:Int = 0;
	public var partyPrivacy:Int = 0;
	public var button1Label:String = null;
	public var button1Url:String = null;
	public var button2Label:String = null;
	public var button2Url:String = null;
	public var matchSecret:String = null;
	public var joinSecret:String = null;
	public var spectateSecret:String = null;
	public var instance:Bool = false;
	public var statusDisplayType:Int = 0;
	public var stateUrl:String = null;
	public var detailsUrl:String = null;
	public var largeImageUrl:String = null;
	public var smallImageUrl:String = null;

	public function new() {}

	public function setButton(index:Int, label:String, url:String):DiscordPresence
	{
		if (index == 0)
		{
			button1Label = label;
			button1Url = url;
		}
		else if (index == 1)
		{
			button2Label = label;
			button2Url = url;
		}
		return this;
	}

	public function setParty(id:String, size:Int, max:Int, privacy:Int = 0):DiscordPresence
	{
		partyId = id;
		partySize = size;
		partyMax = max;
		partyPrivacy = privacy;
		return this;
	}

	public function startNow():DiscordPresence
	{
		startTimestamp = Math.floor(Date.now().getTime() / 1000);
		endTimestamp = 0;
		return this;
	}

	public function countdown(seconds:Float):DiscordPresence
	{
		var now:Float = Math.floor(Date.now().getTime() / 1000);
		startTimestamp = now;
		endTimestamp = now + Math.max(0, Math.round(seconds));
		return this;
	}

	public function progress(elapsed:Float, length:Float):DiscordPresence
	{
		var now:Float = Math.floor(Date.now().getTime() / 1000);
		startTimestamp = now - Math.max(0, Math.round(elapsed));
		endTimestamp = length > 0 ? startTimestamp + Math.round(length) : 0;
		return this;
	}

	public function setLargeImage(key:String, ?text:String, ?url:String):DiscordPresence
	{
		largeImageKey = DiscordAssets.resolve(key);
		largeImageText = text;
		largeImageUrl = url;
		return this;
	}

	public function setSmallImage(key:String, ?text:String, ?url:String):DiscordPresence
	{
		smallImageKey = DiscordAssets.resolve(key);
		smallImageText = text;
		smallImageUrl = url;
		return this;
	}

	public function clearButtons():DiscordPresence
	{
		button1Label = button1Url = button2Label = button2Url = null;
		return this;
	}

	public function clearParty():DiscordPresence
	{
		partyId = null;
		partySize = partyMax = partyPrivacy = 0;
		return this;
	}

	public function clearTimestamps():DiscordPresence
	{
		startTimestamp = endTimestamp = 0;
		return this;
	}

	public function limit():DiscordPresence
	{
		state = cut(state, 128, 2);
		details = cut(details, 128, 2);
		largeImageText = cut(largeImageText, 128, 2);
		smallImageText = cut(smallImageText, 128, 2);
		button1Label = cut(button1Label, 32, 1);
		button2Label = cut(button2Label, 32, 1);
		button1Url = cut(button1Url, 512, 0);
		button2Url = cut(button2Url, 512, 0);
		stateUrl = cut(stateUrl, 256, 0);
		detailsUrl = cut(detailsUrl, 256, 0);
		largeImageUrl = cut(largeImageUrl, 256, 0);
		smallImageUrl = cut(smallImageUrl, 256, 0);
		if (button1Url == null || button1Url.length == 0)
			button1Label = null;
		if (button2Url == null || button2Url.length == 0)
			button2Label = null;
		return this;
	}

	public function equals(other:Null<DiscordPresence>):Bool
	{
		if (other == null)
			return false;
		for (field in Reflect.fields(this))
		{
			if (Reflect.field(this, field) != Reflect.field(other, field))
				return false;
		}
		return true;
	}

	static function cut(value:Null<String>, max:Int, min:Int):Null<String>
	{
		if (value == null)
			return null;
		var text:String = value;
		if (text.length > max)
			text = text.substr(0, max - 1) + '…';
		while (text.length > 0 && text.length < min)
			text += ' ';
		return text;
	}

	public function merge(other:Null<DiscordPresence>):DiscordPresence
	{
		if (other == null)
			return this;
		var blank:DiscordPresence = new DiscordPresence();
		for (field in Reflect.fields(other))
		{
			var value:Dynamic = Reflect.field(other, field);
			if (value != null && value != Reflect.field(blank, field))
				Reflect.setField(this, field, value);
		}
		return this;
	}

	public function setTimestamps(start:Float, end:Float = 0):DiscordPresence
	{
		startTimestamp = start;
		endTimestamp = end;
		return this;
	}

	public function fill(values:Map<String, String>):DiscordPresence
	{
		state = format(state, values);
		details = format(details, values);
		largeImageText = format(largeImageText, values);
		smallImageText = format(smallImageText, values);
		button1Label = format(button1Label, values);
		button2Label = format(button2Label, values);
		return this;
	}

	public static function format(template:Null<String>, values:Map<String, String>):Null<String>
	{
		if (template == null || template.indexOf('{') < 0)
			return template;
		var result:StringBuf = new StringBuf();
		var i:Int = 0;
		while (i < template.length)
		{
			var open:Int = template.indexOf('{', i);
			if (open < 0)
			{
				result.add(template.substr(i));
				break;
			}
			var close:Int = template.indexOf('}', open);
			if (close < 0)
			{
				result.add(template.substr(i));
				break;
			}
			result.add(template.substring(i, open));
			var key:String = template.substring(open + 1, close);
			result.add(values.exists(key) ? values.get(key) : template.substring(open, close + 1));
			i = close + 1;
		}
		return result.toString();
	}

	public function toDynamic():Dynamic
	{
		var data:Dynamic = {};
		var blank:DiscordPresence = new DiscordPresence();
		for (field in Reflect.fields(this))
		{
			var value:Dynamic = Reflect.field(this, field);
			if (value != null && value != Reflect.field(blank, field))
				Reflect.setField(data, field, value);
		}
		return data;
	}

	public static function fromDynamic(data:Dynamic):DiscordPresence
	{
		var presence:DiscordPresence = new DiscordPresence();
		if (data == null)
			return presence;
		for (field in Reflect.fields(presence))
		{
			if (!Reflect.hasField(data, field))
				continue;
			var value:Dynamic = Reflect.field(data, field);
			var current:Dynamic = Reflect.field(presence, field);
			if (value == null)
				continue;
			if (Std.isOfType(current, Bool) || field == 'instance')
				Reflect.setField(presence, field, value == true);
			else if (field == 'startTimestamp' || field == 'endTimestamp')
				Reflect.setField(presence, field, Std.parseFloat(Std.string(value)));
			else if (Std.isOfType(current, Int) && !Std.isOfType(value, String))
				Reflect.setField(presence, field, Std.int(value));
			else if (Std.isOfType(current, Int))
				Reflect.setField(presence, field, Std.parseInt(value) ?? 0);
			else
				Reflect.setField(presence, field, Std.string(value));
		}
		return presence;
	}

	public function copy():DiscordPresence
	{
		var presence:DiscordPresence = new DiscordPresence();
		for (field in Reflect.fields(this))
			Reflect.setField(presence, field, Reflect.field(this, field));
		return presence;
	}
}

@:buildXml('<include name="${haxelib:hxdiscord_rpc}/project/Build.xml" />')
@:cppFileCode('#include "discord_rpc_queue.hpp"')
class DiscordEvents
{
	public static var initialized(default, null):Bool = false;

	public static var supported(get, never):Bool;

	public static var ready(get, never):Bool;

	public static var user(get, never):Null<DiscordUserData>;

	public static var running(get, never):Bool;

	public static var presenceAccepted(get, never):Bool;

	public static var environment(get, never):String;

	public static var socialSdk(get, never):Bool;

	public static var authorized(get, never):Bool;

	/**
	 * The OAuth access token of the signed in account, or an empty string. Social SDK builds only.
	 */
	public static var accessToken(get, never):String;

	public static var autoAuthorize(default, set):Bool = false;

	public static var storagePath(default, set):Null<String> = null;

	public static var skipDuplicates:Bool = true;

	public static var minUpdateInterval:Float = 0;

	public static var status(default, null):String = 'offline';

	public static var lastError(default, null):Null<String> = null;

	public static var lastPresence(default, null):Null<DiscordPresence> = null;

	static var pendingPresence:Null<DiscordPresence> = null;

	static var lastUpdateTime:Float = -1;

	public static var rateLimit(default, null):DiscordRateLimit = new DiscordRateLimit(5, 20);

	public static var respectRateLimit:Bool = true;

	public static var pending(get, never):Bool;

	static function get_pending():Bool
	{
		return pendingPresence != null;
	}

	static function allowed(now:Float):Bool
	{
		if (minUpdateInterval > 0 && lastUpdateTime >= 0 && now - lastUpdateTime < minUpdateInterval)
			return false;
		return !respectRateLimit || rateLimit.canSend(now);
	}

	public static function init(applicationId:String, autoRegister:Bool = false, ?steamId:String):Bool
	{
		if (!Discord.IsSupported() || applicationId == null || applicationId.length == 0)
			return false;

		if (initialized)
			DiscordQueue.Shutdown();

		if (DiscordQueue.UsesSocialSdk())
		{
			if (storagePath == null)
			{
				#if (lime && !android)
				storagePath = lime.system.System.applicationStorageDirectory;
				#end
			}
			else
				DiscordQueue.SetStoragePath(utf8(storagePath));
			DiscordQueue.SetAutoAuthorize(autoAuthorize);
		}

		DiscordQueue.Initialize(utf8(applicationId), autoRegister, utf8(steamId));
		initialized = true;
		status = 'connecting';
		lastError = null;
		lastPresence = null;
		pendingPresence = null;
		lastUpdateTime = -1;
		rateLimit.reset();
		return true;
	}

	public static function shutdown():Void
	{
		if (!initialized)
			return;

		DiscordQueue.Shutdown();
		initialized = false;
		status = 'offline';
		lastPresence = null;
		pendingPresence = null;
	}

	public static function update():Void
	{
		if (!initialized)
			return;
		DiscordQueue.Update();
		if (pendingPresence != null && allowed(haxe.Timer.stamp()))
		{
			var presence:DiscordPresence = pendingPresence;
			pendingPresence = null;
			send(presence);
		}
	}

	public static function poll():Null<DiscordEvent>
	{
		if (!initialized)
			return null;

		var event:Null<DiscordEvent> = switch (DiscordQueue.Next())
		{
			case 1: Ready(readUser());
			case 2: Disconnected(DiscordQueue.ErrorCode(), field(0));
			case 3: Errored(DiscordQueue.ErrorCode(), field(0));
			case 4: JoinGame(field(1));
			case 5: SpectateGame(field(1));
			case 6: JoinRequest(readUser());
			case 7: AuthorizationRequired;
			default: null;
		}
		if (event != null)
			track(event);
		return event;
	}

	static function track(event:DiscordEvent):Void
	{
		switch (event)
		{
			case Ready(_):
				status = 'ready';
				lastError = null;
				if (lastPresence != null && pendingPresence == null)
					pendingPresence = lastPresence;
				lastPresence = null;
			case Disconnected(code, message):
				status = 'disconnected';
				lastError = message != null && message.length > 0 ? '$code: $message' : null;
			case Errored(code, message):
				status = 'error';
				lastError = '$code: $message';
			case AuthorizationRequired:
				status = 'signInRequired';
			default:
		}
	}

	public static function pollAll(handler:DiscordEvent->Void):Int
	{
		var count:Int = 0;
		var event:Null<DiscordEvent> = poll();
		while (event != null && count < 64)
		{
			handler(event);
			count++;
			event = poll();
		}
		return count;
	}

	public static function updatePresence(presence:DiscordPresence):Void
	{
		if (!initialized || presence == null)
			return;

		var limited:DiscordPresence = presence.copy().limit();
		if (skipDuplicates && limited.equals(pendingPresence ?? lastPresence))
			return;
		if (!allowed(haxe.Timer.stamp()))
		{
			pendingPresence = limited;
			return;
		}
		pendingPresence = null;
		send(limited);
	}

	public static function flush():Void
	{
		if (!initialized || pendingPresence == null)
			return;
		var presence:DiscordPresence = pendingPresence;
		pendingPresence = null;
		send(presence);
	}

	static function send(presence:DiscordPresence):Void
	{
		lastPresence = presence;
		lastUpdateTime = haxe.Timer.stamp();
		rateLimit.record(lastUpdateTime);

		DiscordQueue.UpdatePresenceEx(presence.type, utf8(presence.state), utf8(presence.details), presence.startTimestamp, presence.endTimestamp,
			utf8(presence.largeImageKey), utf8(presence.largeImageText), utf8(presence.smallImageKey), utf8(presence.smallImageText),
			utf8(presence.partyId), presence.partySize, presence.partyMax, presence.partyPrivacy, utf8(presence.button1Label),
			utf8(presence.button1Url), utf8(presence.button2Label), utf8(presence.button2Url), utf8(presence.matchSecret),
			utf8(presence.joinSecret), utf8(presence.spectateSecret), presence.instance, presence.statusDisplayType, utf8(presence.stateUrl),
			utf8(presence.detailsUrl), utf8(presence.largeImageUrl), utf8(presence.smallImageUrl));
	}

	public static function reconnect():Void
	{
		if (initialized)
			DiscordQueue.Reconnect();
	}

	public static function avatarUrl(?user:DiscordUserData, size:Int = 128):Null<String>
	{
		var target:Null<DiscordUserData> = user ?? DiscordEvents.user;
		if (target == null || target.userId == null || target.userId.length == 0)
			return null;
		if (target.avatar != null && target.avatar.length > 0)
		{
			var extension:String = StringTools.startsWith(target.avatar, 'a_') ? 'gif' : 'png';
			return 'https://cdn.discordapp.com/avatars/${target.userId}/${target.avatar}.$extension?size=$size';
		}
		var index:Int = 0;
		var tag:Null<Int> = Std.parseInt(target.discriminator);
		if (tag != null && tag > 0)
			index = tag % 5;
		else
		{
			var id:haxe.Int64 = haxe.Int64.parseString(target.userId);
			index = haxe.Int64.toInt((id >>> 22) % 6);
		}
		return 'https://cdn.discordapp.com/embed/avatars/$index.png';
	}

	public static function authorize():Void
	{
		if (initialized)
			DiscordQueue.Authorize();
	}

	public static function signOut():Void
	{
		DiscordQueue.SignOut();
	}

	public static function setActivityName(name:String):Void
	{
		DiscordQueue.SetActivityName(utf8(name));
	}

	public static function clearPresence():Void
	{
		lastPresence = null;
		pendingPresence = null;
		if (initialized)
			Discord.ClearPresence();
	}

	public static function respond(userId:String, accept:Bool):Void
	{
		if (initialized && userId != null)
			Discord.Respond(utf8(userId), accept ? DiscordActivityJoinRequestReply_Yes : DiscordActivityJoinRequestReply_No);
	}

	static function readUser():DiscordUserData
	{
		return {
			userId: field(2),
			username: field(3),
			globalName: field(4),
			discriminator: field(5),
			avatar: field(6),
			premiumType: DiscordQueue.PremiumType(),
			bot: DiscordQueue.Bot()
		};
	}

	static function field(index:Int):String
	{
		return untyped __cpp__('::String::create(DiscordQueue_String({0}))', index);
	}

	static function connected(index:Int):String
	{
		return switch (index)
		{
			case 0: untyped __cpp__('::String::create(DiscordQueue_ConnectedUserId())');
			case 1: untyped __cpp__('::String::create(DiscordQueue_ConnectedUsername())');
			case 2: untyped __cpp__('::String::create(DiscordQueue_ConnectedGlobalName())');
			default: untyped __cpp__('::String::create(DiscordQueue_ConnectedAvatar())');
		}
	}

	static inline function utf8(value:String):cpp.ConstCharStar
	{
		return untyped __cpp__('({0}.__s ? {0}.utf8_str() : (const char *)0)', value);
	}

	static function get_running():Bool
	{
		return Discord.IsSupported() && DiscordQueue.IsRunning();
	}

	static function get_presenceAccepted():Bool
	{
		return initialized && DiscordQueue.PresenceAccepted();
	}

	static function get_environment():String
	{
		if (!initialized)
			return '';
		return untyped __cpp__('::String::create(DiscordQueue_Environment())');
	}

	static function get_supported():Bool
	{
		return Discord.IsSupported();
	}

	static function get_socialSdk():Bool
	{
		return DiscordQueue.UsesSocialSdk();
	}

	static function get_accessToken():String
	{
		if (!initialized || !socialSdk)
			return '';
		return untyped __cpp__('::String::create(DiscordQueue_AccessToken())');
	}

	static function get_authorized():Bool
	{
		return DiscordQueue.IsAuthorized();
	}

	static function set_autoAuthorize(value:Bool):Bool
	{
		autoAuthorize = value;
		DiscordQueue.SetAutoAuthorize(value);
		return value;
	}

	static function set_storagePath(value:Null<String>):Null<String>
	{
		storagePath = value;
		if (value != null)
		{
			var path:String = value;
			while (path.length > 1 && (StringTools.endsWith(path, '/') || StringTools.endsWith(path, '\\')))
				path = path.substr(0, path.length - 1);
			storagePath = path;
			DiscordQueue.SetStoragePath(utf8(path));
		}
		return storagePath;
	}

	static function get_ready():Bool
	{
		return initialized && Discord.IsReady();
	}

	static function get_user():Null<DiscordUserData>
	{
		if (!initialized || !DiscordQueue.HasUser())
			return null;

		return {
			userId: connected(0),
			username: connected(1),
			globalName: connected(2),
			discriminator: '0',
			avatar: connected(3),
			premiumType: DiscordQueue.ConnectedPremiumType(),
			bot: false
		};
	}
}
