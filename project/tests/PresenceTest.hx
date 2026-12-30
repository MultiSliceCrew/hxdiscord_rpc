import hxdiscord_rpc.DiscordActivityKind;
import hxdiscord_rpc.DiscordEvents;
import hxdiscord_rpc.DiscordParty;
import hxdiscord_rpc.DiscordRateLimit;
import hxdiscord_rpc.DiscordSecret;
import hxdiscord_rpc.DiscordStatusText;

class PresenceTest
{
	static var failures:Int = 0;

	static function check(ok:Bool, what:String):Void
	{
		Sys.println('${ok ? 'ok  ' : 'FAIL'} $what');
		if (!ok)
			failures++;
	}

	static function main():Void
	{
		final song:DiscordPresence = new DiscordPresence().song('Bopeebo', 'Kawai Sprite', 30, 90);
		check(song.type == DiscordActivityKind.Listening && song.statusDisplayType == DiscordStatusText.Details, 'a song is listened to');
		check(song.endTimestamp - song.startTimestamp == 90, 'a song has its length');
		check(song.problems().length == 0, 'a song has no problems');

		final later:DiscordPresence = song.copy();
		later.startTimestamp += 1;
		later.endTimestamp += 1;
		check(!song.equals(later) && song.equals(later, 1), 'times one second apart are the same with a tolerance');
		later.startTimestamp += 5;
		check(!song.equals(later, 1), 'times far apart are not the same');
		later.setTimestamps(0);
		check(!song.equals(later, 1000000000000), 'a presence without times is not the same');

		final loaded:DiscordPresence = DiscordPresence.fromDynamic(haxe.Json.parse(haxe.Json.stringify(song.toDynamic())));
		check(song.equals(loaded), 'plain data keeps everything');
		loaded.name = '{week} mod';
		loaded.fill(['week' => 'Week 1']);
		check(loaded.name == 'Week 1 mod', 'placeholders work in the name');

		final broken:DiscordPresence = new DiscordPresence();
		broken.type = 9;
		broken.statusDisplayType = DiscordStatusText.State;
		check(broken.problems().length == 2, 'says what Discord refuses');

		final long:DiscordPresence = new DiscordPresence();
		long.name = StringTools.rpad('', 'á', 200);
		long.setButton(0, StringTools.rpad('', 'é', 40), 'https://example.com');
		long.limit();
		check(long.name.length == 128 && long.button1Label.length == 32, 'texts are cut');

		final online:DiscordPresence = new DiscordPresence().setButton(0, 'Site', 'https://example.com');
		DiscordParty.room('AB=C&D', 1, 4, ['server' => 'eu']).apply(online);
		check(DiscordParty.roomOf(online.joinSecret) == 'AB=C&D' && DiscordSecret.decode(online.joinSecret).get('server') == 'eu', 'the room is in the secret');
		check(online.button1Label == null && online.partyId != online.joinSecret && online.problems().length == 0, 'a room that can be joined has no buttons');
		online.setButton(0, 'Site', 'https://example.com');
		DiscordParty.room('ABCD', 4, 4).apply(online);
		check(online.joinSecret == null && online.button1Label == 'Site' && online.partySize == 4, 'a full room cannot be joined');
		check(DiscordParty.roomOf('something else') == null && DiscordParty.roomOf(null) == null, 'other secrets are not rooms');

		final limit:DiscordRateLimit = new DiscordRateLimit(2, 10);
		limit.record(0);
		limit.record(1);
		check(!limit.canSend(5) && limit.waitTime(5) == 5 && limit.canSend(10), 'the limit opens again');

		check(DiscordEvents.diagnose().length == 1, 'says that it was not started');
		DiscordEvents.init('123456');
		for (_ in 0...4)
			DiscordEvents.updatePresence(new DiscordPresence().song('Song $_'));
		DiscordEvents.clearPresence();
		check(DiscordEvents.rateLimit.count == 5 && !DiscordEvents.pending, 'clearing counts in the limit');
		DiscordEvents.updatePresence(new DiscordPresence().song('Late'));
		DiscordEvents.clearPresence();
		check(DiscordEvents.pending, 'clearing waits for the limit too');
		DiscordEvents.updatePresence(song);
		check(DiscordEvents.pending, 'a new presence takes the place of the clearing');
		DiscordEvents.flush();
		check(!DiscordEvents.pending && DiscordEvents.lastPresence != null, 'flush sends at once');
		check(DiscordEvents.diagnose().length > 0, 'says that Discord is closed');
		DiscordEvents.shutdown();

		Sys.println(failures == 0 ? 'All passed' : '$failures failed');
		Sys.exit(failures == 0 ? 0 : 1);
	}
}
