# hxdiscord_rpc

![](https://img.shields.io/github/repo-size/MAJigsaw77/hxdiscord_rpc) ![](https://badgen.net/github/open-issues/MAJigsaw77/hxdiscord_rpc) ![](https://badgen.net/badge/license/MIT/green)

Haxe/hxcpp @:native bindings for [Discord RPC](https://github.com/discord/discord-rpc).

> [!NOTE]
> These bindings are using a fork of Discord RPC, you can read more about it [here](https://github.com/MAJigsaw77/hxdiscord_rpc/tree/main/project/discord-rpc).

### Installation

You can install it through `Haxelib`
```bash
haxelib install hxdiscord_rpc
```
Or through `Git`, if you want the latest updates
```bash
haxelib git hxdiscord_rpc https://github.com/MultiSliceCrew/hxdiscord_rpc.git
```

### Usage

The recommended way is `hxdiscord_rpc.DiscordEvents`. The Discord callbacks are installed on the C++ side and every event is stored in a native queue, so no Haxe function is ever passed to Discord RPC. It works on scriptable (cppia) builds, where `cpp.Function.fromStaticFunction` fails to compile, and on every compiler.

```haxe
import hxdiscord_rpc.DiscordEvents;

DiscordEvents.init('YOUR_APPLICATION_ID');

function update():Void
{
	DiscordEvents.update();
	DiscordEvents.pollAll(function(event)
	{
		switch (event)
		{
			case Ready(user):
				var presence = new DiscordPresence();
				presence.details = 'Playing a song';
				presence.state = 'Ação';
				presence.statusDisplayType = 2;
				presence.setButton(0, 'Download', 'https://example.com').setParty('lobby', 1, 4).startNow();
				DiscordEvents.updatePresence(presence);
			case Disconnected(code, message):
			case Errored(code, message):
			default:
		}
	});
}
```

`DiscordPresence` keeps plain Haxe strings and sends them as UTF-8, so accents and emoji show correctly. The raw `Discord` and `Types` bindings are still available.

`statusDisplayType` picks what the member list shows (0 name, 1 state, 2 details), `stateUrl`, `detailsUrl`, `largeImageUrl` and `smallImageUrl` make those fields clickable, and `startNow`, `countdown` and `progress` fill the timestamps. Party info is now sent together with buttons; only secrets are dropped when buttons are set, as Discord requires.

### Android and iOS

On desktop the library talks to the Discord app over IPC, as Discord RPC always did. On Android and iOS it uses the [Discord Social SDK](https://discord.com/developers/docs/discord-social-sdk/overview) instead, which needs the player to connect their Discord account once.

1. Download the Social SDK zip from the Discord Developer Portal.
2. Prepare it for your application id:
```bash
python3 tools/prepare_social_sdk.py DiscordSocialSdk.zip discord-social-sdk --app-id YOUR_APPLICATION_ID --platforms android,ios
```
3. Build with `-DDISCORD_SOCIAL_SDK=/full/path/to/discord-social-sdk`. Android gets the library, the sign in activity and the network listener, and iOS gets the embedded framework and the `discord-YOUR_APPLICATION_ID` URL scheme.

The player is never sent to Discord on their own. When there is no saved sign in, `AuthorizationRequired` arrives and the game shows a button that calls `DiscordEvents.authorize()`. After that the refresh token is saved and every launch connects by itself. `DiscordEvents.signOut()` forgets it, `DiscordEvents.authorized` tells if the player is signed in, `DiscordEvents.socialSdk` tells which backend is in use, and `DiscordEvents.autoAuthorize = true` restores the old behaviour of opening the sign in at start.

When a presence has a party and a `joinSecret`, friends can join from the Discord app of the phone too, and the game gets `JoinGame(secret)` as on desktop.

### Connection

`DiscordEvents.running` tells if a Discord app is open, even before connecting. On Linux it is found in the normal place and in the Flatpak and Snap packages of Discord, Discord PTB, Discord Canary and Vesktop. When Discord opens after the game, the library notices it within a few seconds, and `DiscordEvents.reconnect()` tries right away. `DiscordEvents.presenceAccepted` is true once Discord confirms the last presence, `DiscordEvents.environment` says which Discord app is connected, and `DiscordEvents.avatarUrl(user, size)` gives the profile picture of a user.

### Presence helpers

`setLargeImage(key, text, url)` and `setSmallImage(key, text, url)` accept an uploaded asset key or an `https` link; names are turned into valid asset keys by `DiscordAssets.resolve`, and `DiscordAssets.alias(name, keyOrUrl)` maps your own names to them. `limit()` cuts every field to Discord's length limits and runs on every update. `clearButtons()`, `clearParty()` and `clearTimestamps()` reset parts of a presence.

`DiscordEvents.updatePresence` skips a presence equal to the last one (`skipDuplicates`), and with `minUpdateInterval` in seconds it keeps only the newest presence until the interval passes, sending it on `update()` or `flush()`. `DiscordEvents.status` is `offline`, `connecting`, `ready`, `disconnected`, `error` or `signInRequired`, `lastError` keeps the last error, and the last presence is sent again when the connection comes back.

Discord accepts about 5 presence updates every 20 seconds. `DiscordEvents.rateLimit` tracks that window (`respectRateLimit`, on by default), so extra updates wait as the newest pending presence instead of being dropped by Discord, and `DiscordEvents.pending` tells if one is waiting.

`merge(other)` copies the fields another presence sets, `setTimestamps(start, end)` sets both times, and `fill(values)` replaces `{name}` placeholders in the texts (`DiscordPresence.format(template, values)` does it for one string). `toDynamic()` and `DiscordPresence.fromDynamic(data)` turn a presence into plain data and back, for saving or for mods.

`DiscordPresenceStack` keeps a base presence plus named layers with priorities (`push("pause", presence, 10)`, `pop("pause")`); each layer only changes the fields it sets, and the result is sent when the stack changes. `DiscordRotator` cycles through lines every `interval` seconds:

```haxe
var rotator = new DiscordRotator(16).addLine("Score: 12000").addLine("Accuracy: 98%");
if (rotator.update(elapsed)) DiscordEvents.updatePresence(rotator.apply(base));
```

`name` replaces the name of the application in one presence, and `DiscordEvents.setActivityName` in all of them. `song(title, artist, elapsed, length)` shows a song with its progress bar, like a music app. `DiscordActivityKind` and `DiscordStatusText` have the names for `type` and `statusDisplayType`.

Times that move by a second or less don't make a new presence (`timestampTolerance`), so a game can call `updatePresence` with `progress` as often as it wants without filling the limit of Discord.

`problems()` lists what Discord would refuse in a presence, like a link that isn't a web link or a `joinSecret` without a party. Long texts are cut without breaking an emoji in half.

`DiscordPresets` reads named presences from JSON, so a game or a mod can change them without code. A preset can extend another one:

```haxe
var presets = DiscordPresets.fromJson(sys.io.File.getContent('discord.json'));
DiscordEvents.updatePresence(presets.get('song', ['song' => 'Bopeebo', 'accuracy' => '98']));
```
```json
{
	"base": { "largeImageKey": "icon", "largeImageText": "My Game" },
	"song": { "extends": "base", "details": "{song}", "state": "{accuracy}%" }
}
```

When nothing shows in Discord, `DiscordEvents.diagnose()` says why: Discord is closed, the application id is unknown, a change waits for the limit, or what is wrong in the presence.

### Online rooms

`DiscordParty` puts a room in the presence, with a secret for who joins. A full room, or one with `open = false`, can't be joined, and only then the buttons stay, because Discord doesn't show both.

```haxe
DiscordParty.room('ABCD', 1, 4).apply(presence);
DiscordEvents.updatePresence(presence);
```

The game of the friend receives `JoinGame(secret)`, and `DiscordParty.roomOf(secret)` gives `ABCD`.

### Commands and invites (desktop)

`DiscordEvents.openServerInvite("https://discord.gg/code", reply -> ...)` shows the window to join a server inside the Discord app. It returns false when Discord isn't connected, and `inviteUrl` gives the link to open in the browser instead. `openFriendInvite` shows the window that invites friends to the current party.

`DiscordEvents.command(name, arguments, callback)` sends any command of the [RPC protocol](https://docs.discord.com/developers/topics/rpc). The callback is called once with `ok`, `code`, `message` and `data`, also when Discord closes or doesn't answer in time. `subscribe(event, handler)` listens to an event and subscribes again after every reconnection. Commands that read private data need Discord to approve the application.

`DiscordSecret.encode(["room" => "ABCD"])` packs values for `joinSecret`, `decode` reads them in `JoinGame(secret)`, and `partyId(room)` gives an id that is different from the secret, as Discord asks.

`onUserUpdate` is called when the player changes their name or avatar. When Discord refuses the application id, `status` is `rejected` and the library stops trying until `reconnect()`. `stats` counts connections, commands and presences.

### Usage Example

Check out the [Sample Folder](sample/) for an example on how to use this library.

### Licensing

**hxdiscord_rpc** is made available under the **MIT License**. Check [LICENSE](./LICENSE) for more information.

![](https://raw.githubusercontent.com/github/explore/2a3ce46f963399611d8e2054bb0ce9a4b539296a/topics/discord/discord.png)

**Discord RPC** is made available under the **MIT License**. Check [Discord's RPC LICENSE](https://github.com/discord/discord-rpc/blob/master/LICENSE) for more information.
