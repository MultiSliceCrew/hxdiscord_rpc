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

typedef DiscordReply =
{
	var ok:Bool;
	var code:Int;
	var message:String;
	var data:Dynamic;
}

private typedef WaitingCommand =
{
	var callback:DiscordReply->Void;
	var expires:Float;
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
	/**
	 * What the player is doing: one of `DiscordActivityKind`.
	 */
	public var type:DiscordActivityKind = DiscordActivityKind.Playing;

	/**
	 * The name shown instead of the name of the application, like "Playing My Game: Chapter Two".
	 */
	public var name:String = null;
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
	/**
	 * What the member list shows after "Playing": one of `DiscordStatusText`.
	 */
	public var statusDisplayType:DiscordStatusText = DiscordStatusText.Name;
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

	/**
	 * Show a song with its progress bar, like a music app does.
	 */
	public function song(title:String, ?artist:String, elapsed:Float = 0, length:Float = 0):DiscordPresence
	{
		type = DiscordActivityKind.Listening;
		details = title;
		state = artist;
		statusDisplayType = DiscordStatusText.Details;
		return progress(elapsed, length);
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
		name = cut(name, 128, 2);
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

	/**
	 * Whether both show the same, with times that are at most `tolerance` seconds apart.
	 */
	public function equals(other:Null<DiscordPresence>, tolerance:Float = 0):Bool
	{
		if (other == null)
			return false;
		for (field in Reflect.fields(this))
		{
			if (tolerance > 0 && (field == 'startTimestamp' || field == 'endTimestamp'))
				continue;
			if (Reflect.field(this, field) != Reflect.field(other, field))
				return false;
		}
		return tolerance <= 0
			|| (sameTime(startTimestamp, other.startTimestamp, tolerance) && sameTime(endTimestamp, other.endTimestamp, tolerance));
	}

	static function sameTime(a:Float, b:Float, tolerance:Float):Bool
	{
		return (a > 0) == (b > 0) && Math.abs(a - b) <= tolerance;
	}

	static function cut(value:Null<String>, max:Int, min:Int):Null<String>
	{
		if (value == null)
			return null;
		var text:String = value;
		if (text.length > max)
		{
			var end:Int = max - 1;
			var last:Int = StringTools.fastCodeAt(text, end - 1);
			if (last >= 0xD800 && last <= 0xDBFF)
				end--;
			text = text.substr(0, end) + '…';
		}
		while (text.length > 0 && text.length < min)
			text += ' ';
		return text;
	}

	/**
	 * What Discord would refuse or ignore in this presence, or an empty list.
	 */
	public function problems():Array<String>
	{
		var found:Array<String> = [];
		if (!type.known)
			found.push('type $type is not one that Discord knows');
		checkText(found, 'name', name, 128, 2);
		checkText(found, 'state', state, 128, 2);
		checkText(found, 'details', details, 128, 2);
		checkText(found, 'largeImageText', largeImageText, 128, 2);
		checkText(found, 'smallImageText', smallImageText, 128, 2);
		checkLink(found, 'stateUrl', stateUrl, 256);
		checkLink(found, 'detailsUrl', detailsUrl, 256);
		checkLink(found, 'largeImageUrl', largeImageUrl, 256);
		checkLink(found, 'smallImageUrl', smallImageUrl, 256);
		checkButton(found, 'button 1', button1Label, button1Url);
		checkButton(found, 'button 2', button2Label, button2Url);
		checkText(found, 'matchSecret', matchSecret, 128, 2);
		checkText(found, 'joinSecret', joinSecret, 128, 2);
		checkText(found, 'spectateSecret', spectateSecret, 128, 2);
		var hasButton:Bool = filled(button1Label) || filled(button2Label);
		if (hasButton && (filled(matchSecret) || filled(joinSecret) || filled(spectateSecret)))
			found.push('secrets are not sent together with buttons');
		if (filled(joinSecret) && !filled(partyId))
			found.push('joinSecret needs a partyId');
		if (filled(joinSecret) && joinSecret == partyId)
			found.push('joinSecret must be different from partyId');
		if (partyMax > 0 && partySize > partyMax)
			found.push('partySize is bigger than partyMax');
		if (partyMax > 0 && partySize < 1)
			found.push('partySize must be at least 1');
		if (endTimestamp > 0 && startTimestamp > endTimestamp)
			found.push('startTimestamp is after endTimestamp');
		if (statusDisplayType == DiscordStatusText.State && !filled(state))
			found.push('statusDisplayType shows the state, which is empty');
		if (statusDisplayType == DiscordStatusText.Details && !filled(details))
			found.push('statusDisplayType shows the details, which are empty');
		if (filled(largeImageText) && !filled(largeImageKey))
			found.push('largeImageText needs a largeImageKey');
		if (filled(smallImageKey) && !filled(largeImageKey))
			found.push('smallImageKey needs a largeImageKey');
		return found;
	}

	static function filled(value:Null<String>):Bool
	{
		return value != null && value.length > 0;
	}

	static function checkText(found:Array<String>, name:String, value:Null<String>, max:Int, min:Int):Void
	{
		if (!filled(value))
			return;
		if (value.length > max)
			found.push('$name is longer than $max characters');
		else if (value.length < min)
			found.push('$name is shorter than $min characters');
	}

	static function checkLink(found:Array<String>, name:String, value:Null<String>, max:Int):Void
	{
		if (!filled(value))
			return;
		if (value.length > max)
			found.push('$name is longer than $max characters');
		if (!StringTools.startsWith(value, 'https://') && !StringTools.startsWith(value, 'http://'))
			found.push('$name is not a web link');
	}

	static function checkButton(found:Array<String>, name:String, label:Null<String>, url:Null<String>):Void
	{
		if (!filled(label) && !filled(url))
			return;
		if (!filled(label))
			found.push('$name has no label');
		else if (label.length > 32)
			found.push('$name label is longer than 32 characters');
		if (!filled(url))
			found.push('$name has no link');
		else
			checkLink(found, '$name link', url, 512);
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
		name = format(name, values);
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

	/**
	 * A presence whose times differ by at most this many seconds from the last one is a duplicate too.
	 */
	public static var timestampTolerance:Float = 1;

	public static var minUpdateInterval:Float = 0;

	public static var status(default, null):String = 'offline';

	public static var lastError(default, null):Null<String> = null;

	public static var lastPresence(default, null):Null<DiscordPresence> = null;

	static var pendingPresence:Null<DiscordPresence> = null;

	static var pendingClear:Bool = false;

	static var lastUpdateTime:Float = -1;

	public static var rateLimit(default, null):DiscordRateLimit = new DiscordRateLimit(5, 20);

	public static var respectRateLimit:Bool = true;

	public static var pending(get, never):Bool;

	/**
	 * Whether Discord refused the application id. It isn't tried again until `reconnect` or `init`.
	 */
	public static var rejected(get, never):Bool;

	/**
	 * Called when the connected player changes their name, avatar or plan.
	 */
	public static var onUserUpdate:Null<DiscordUserData->Void> = null;

	/**
	 * Commands sent, answered and failed, and presences sent, since `init`.
	 */
	public static var stats(default, null):{commands:Int, replies:Int, failures:Int, presences:Int, connections:Int} = blankStats();

	static var waiting:Map<Int, WaitingCommand> = [];

	static var listeners:Map<String, Array<Dynamic->Void>> = [];

	static function blankStats()
	{
		return {commands: 0, replies: 0, failures: 0, presences: 0, connections: 0};
	}

	static function get_pending():Bool
	{
		return pendingPresence != null || pendingClear;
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
		pendingClear = false;
		lastUpdateTime = -1;
		rateLimit.reset();
		waiting = [];
		stats = blankStats();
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
		pendingClear = false;
		waiting = [];
	}

	public static function update():Void
	{
		if (!initialized)
			return;
		DiscordQueue.Update();
		expire(haxe.Timer.stamp());
		if (pendingClear && allowed(haxe.Timer.stamp()))
			sendClear();
		else if (pendingPresence != null && allowed(haxe.Timer.stamp()))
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

		var type:Int = DiscordQueue.Next();
		while (type >= 8)
		{
			handleInternal(type);
			type = DiscordQueue.Next();
		}

		var event:Null<DiscordEvent> = switch (type)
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

	static function handleInternal(type:Int):Void
	{
		switch (type)
		{
			case 8:
				var user:DiscordUserData = readUser();
				if (onUserUpdate != null)
					onUserUpdate(user);
			case 9:
				finish(DiscordQueue.CommandId(), DiscordQueue.ErrorCode(), field(0));
			case 10:
				var name:String = field(1);
				var handlers:Null<Array<Dynamic->Void>> = listeners.get(name);
				if (handlers == null)
					return;
				var data:Dynamic = parse(field(0));
				for (handler in handlers.copy())
					handler(data);
			default:
		}
	}

	static function finish(id:Int, code:Int, text:String):Void
	{
		var entry:Null<WaitingCommand> = waiting.get(id);
		if (code == 0)
			stats.replies++;
		else
			stats.failures++;
		if (entry == null)
			return;
		waiting.remove(id);
		if (entry.callback != null)
			entry.callback({
				ok: code == 0,
				code: code,
				message: code == 0 ? '' : text,
				data: code == 0 ? parse(text) : null
			});
	}

	static function expire(now:Float):Void
	{
		var late:Null<Array<Int>> = null;
		for (id => entry in waiting)
		{
			if (entry.expires > now)
				continue;
			if (late == null)
				late = [];
			late.push(id);
		}
		if (late == null)
			return;
		for (id in late)
			finish(id, -2, 'Discord did not answer');
	}

	static function parse(text:Null<String>):Dynamic
	{
		if (text == null || text.length == 0)
			return null;
		try
		{
			return haxe.Json.parse(text);
		}
		catch (error:haxe.Exception)
		{
			return null;
		}
	}

	/**
	 * Send any command of the Discord RPC protocol and get its answer.
	 * Desktop only. Commands that read private data need Discord to approve the application.
	 * @return Whether it was sent. The callback is always called once when it was.
	 */
	public static function command(name:String, ?arguments:Dynamic, ?callback:DiscordReply->Void, timeout:Float = 10, ?event:String):Bool
	{
		if (!initialized || name == null || name.length == 0)
			return false;
		var id:Int = DiscordQueue.SendCommand(utf8(name), utf8(arguments == null ? null : haxe.Json.stringify(arguments)), utf8(event));
		if (id <= 0)
			return false;
		stats.commands++;
		waiting.set(id, {callback: callback, expires: haxe.Timer.stamp() + Math.max(0.1, timeout)});
		return true;
	}

	/**
	 * Listen to an event of the Discord RPC protocol, like `ACTIVITY_INVITE`.
	 */
	public static function subscribe(event:String, handler:Dynamic->Void, ?arguments:Dynamic, ?callback:DiscordReply->Void):Bool
	{
		var handlers:Null<Array<Dynamic->Void>> = listeners.get(event);
		if (handlers == null)
		{
			handlers = [];
			listeners.set(event, handlers);
		}
		if (!handlers.contains(handler))
			handlers.push(handler);
		return command('SUBSCRIBE', arguments ?? {}, callback, 10, event);
	}

	public static function unsubscribe(event:String, ?handler:Dynamic->Void):Void
	{
		var handlers:Null<Array<Dynamic->Void>> = listeners.get(event);
		if (handlers == null)
			return;
		if (handler != null)
			handlers.remove(handler);
		if (handler != null && handlers.length > 0)
			return;
		listeners.remove(event);
		command('UNSUBSCRIBE', {}, null, 10, event);
	}

	/**
	 * Show the window to join a server inside the Discord app.
	 * Takes a code or a `discord.gg` link. When it returns false or fails, open `inviteUrl` in the browser.
	 */
	public static function openServerInvite(invite:String, ?callback:DiscordReply->Void):Bool
	{
		var code:Null<String> = inviteCode(invite);
		if (code == null)
			return false;
		return command('OPEN_OVERLAY_GUILD_INVITE', {code: code, pid: DiscordQueue.ProcessId()}, callback);
	}

	/**
	 * Show the window that invites friends to the current party. The presence needs a party and a `joinSecret`.
	 */
	public static function openFriendInvite(?callback:DiscordReply->Void):Bool
	{
		return command('OPEN_OVERLAY_ACTIVITY_INVITE', {type: 1, pid: DiscordQueue.ProcessId()}, callback);
	}

	public static function inviteCode(invite:Null<String>):Null<String>
	{
		if (invite == null)
			return null;
		var text:String = StringTools.trim(invite);
		var cut:Int = text.indexOf('?');
		if (cut >= 0)
			text = text.substr(0, cut);
		while (StringTools.endsWith(text, '/'))
			text = text.substr(0, text.length - 1);
		text = text.substr(text.lastIndexOf('/') + 1);
		return ~/^[A-Za-z0-9-]{2,64}$/.match(text) ? text : null;
	}

	public static function inviteUrl(invite:Null<String>):Null<String>
	{
		var code:Null<String> = inviteCode(invite);
		return code == null ? null : 'https://discord.gg/$code';
	}

	/**
	 * The name Discord shows for a player.
	 */
	public static function displayName(?user:DiscordUserData):Null<String>
	{
		var target:Null<DiscordUserData> = user ?? DiscordEvents.user;
		if (target == null)
			return null;
		return target.globalName != null && target.globalName.length > 0 ? target.globalName : target.username;
	}

	static function get_rejected():Bool
	{
		return initialized && DiscordQueue.IsRejected();
	}

	static function track(event:DiscordEvent):Void
	{
		switch (event)
		{
			case Ready(_):
				status = 'ready';
				lastError = null;
				stats.connections++;
				if (DiscordQueue.UsesSocialSdk())
				{
					if (lastPresence != null && pendingPresence == null)
						pendingPresence = lastPresence;
					lastPresence = null;
				}
				for (name in listeners.keys())
					command('SUBSCRIBE', {}, null, 10, name);
			case Disconnected(code, message):
				status = DiscordQueue.IsRejected() ? 'rejected' : 'disconnected';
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
		pendingClear = false;
		if (skipDuplicates && limited.equals(pendingPresence ?? lastPresence, timestampTolerance))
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
		if (!initialized)
			return;
		if (pendingClear)
			sendClear();
		if (pendingPresence == null)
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
		stats.presences++;

		DiscordQueue.UpdatePresenceEx(presence.type, utf8(presence.state), utf8(presence.details), presence.startTimestamp, presence.endTimestamp,
			utf8(presence.largeImageKey), utf8(presence.largeImageText), utf8(presence.smallImageKey), utf8(presence.smallImageText),
			utf8(presence.partyId), presence.partySize, presence.partyMax, presence.partyPrivacy, utf8(presence.button1Label),
			utf8(presence.button1Url), utf8(presence.button2Label), utf8(presence.button2Url), utf8(presence.matchSecret),
			utf8(presence.joinSecret), utf8(presence.spectateSecret), presence.instance, presence.statusDisplayType, utf8(presence.stateUrl),
			utf8(presence.detailsUrl), utf8(presence.largeImageUrl), utf8(presence.smallImageUrl), utf8(presence.name));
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
		if (!initialized)
			return;
		if (allowed(haxe.Timer.stamp()))
			sendClear();
		else
			pendingClear = true;
	}

	static function sendClear():Void
	{
		pendingClear = false;
		lastUpdateTime = haxe.Timer.stamp();
		rateLimit.record(lastUpdateTime);
		Discord.ClearPresence();
	}

	/**
	 * Why the presence isn't showing, in words for the developer, or an empty list when nothing is wrong.
	 */
	public static function diagnose():Array<String>
	{
		if (!supported)
			return ['Discord is not supported on this platform'];
		if (!initialized)
			return ['init was not called, or the application id is empty'];

		var found:Array<String> = [];
		if (rejected)
			found.push('Discord does not know the application id');
		else if (socialSdk && !authorized)
			found.push('the player did not sign in to Discord');
		else if (!ready)
			found.push(running ? 'Discord is open, but did not answer yet' : 'Discord is not open');
		if (lastError != null)
			found.push('last error: $lastError');
		if (pending)
			found.push('a change waits ${Math.ceil(Math.max(rateLimit.waitTime(haxe.Timer.stamp()), 0))} seconds because of the limit of Discord');
		if (lastPresence == null && pendingPresence == null)
			found.push('no presence was sent');
		else
		{
			for (problem in (pendingPresence ?? lastPresence).problems())
				found.push(problem);
			if (ready && !socialSdk && !pending && !presenceAccepted)
				found.push('Discord did not accept the presence yet');
		}
		return found;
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
