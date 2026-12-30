#include "discord_rpc.hpp"
#include "discord_rpc_queue.hpp"

#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <functional>
#include <mutex>
#include <string>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <thread>
#include <unistd.h>
#include <vector>

static int failures = 0;

static void expect(bool ok, const char *what)
{
	std::printf("%s %s\n", ok ? "ok  " : "FAIL", what);
	if (!ok)
		failures++;
}

static bool waitFor(const std::function<bool()> &done, int milliseconds = 4000)
{
	for (int i = 0; i < milliseconds / 10; i++)
	{
		DiscordQueue_Update();
		if (done())
			return true;
		std::this_thread::sleep_for(std::chrono::milliseconds(10));
	}
	return false;
}

struct FakeDiscord
{
	std::string path;
	int server{-1};
	std::atomic_int client{-1};
	std::atomic_bool running{true};
	std::atomic_int pongs{0};
	std::atomic_int presences{0};
	std::atomic_int handshakes{0};
	std::atomic_bool refuseId{false};
	std::mutex lock;
	std::vector<std::string> received;
	std::thread thread;

	explicit FakeDiscord(const std::string &file) : path(file)
	{
		unlink(path.c_str());
		server = socket(AF_UNIX, SOCK_STREAM, 0);
		sockaddr_un address{};
		address.sun_family = AF_UNIX;
		std::snprintf(address.sun_path, sizeof(address.sun_path), "%s", path.c_str());
		bind(server, (sockaddr *)&address, sizeof(address));
		listen(server, 1);
		thread = std::thread([this]() { serve(); });
	}

	~FakeDiscord()
	{
		running = false;
		drop();
		shutdown(server, SHUT_RDWR);
		close(server);
		thread.join();
		unlink(path.c_str());
	}

	void drop()
	{
		int current = client.exchange(-1);
		if (current >= 0)
		{
			shutdown(current, SHUT_RDWR);
			close(current);
		}
	}

	void sendFrame(uint32_t opcode, const std::string &body, size_t piece = 1 << 20)
	{
		std::string frame(8, '\0');
		uint32_t length = (uint32_t)body.size();
		std::memcpy(&frame[0], &opcode, 4);
		std::memcpy(&frame[4], &length, 4);
		frame += body;
		for (size_t at = 0; at < frame.size(); at += piece)
		{
			const size_t part = frame.size() - at < piece ? frame.size() - at : piece;
			send(client.load(), frame.data() + at, part, MSG_NOSIGNAL);
			if (piece < 1000)
				std::this_thread::sleep_for(std::chrono::milliseconds(3));
		}
	}

	bool has(const std::string &text)
	{
		std::lock_guard<std::mutex> guard(lock);
		for (const auto &message : received)
			if (message.find(text) != std::string::npos)
				return true;
		return false;
	}

	void clear()
	{
		std::lock_guard<std::mutex> guard(lock);
		received.clear();
	}

	static bool readAll(int from, void *data, size_t length)
	{
		size_t done = 0;
		while (done < length)
		{
			ssize_t got = recv(from, (char *)data + done, length - done, 0);
			if (got <= 0)
				return false;
			done += (size_t)got;
		}
		return true;
	}

	void serve()
	{
		while (running)
		{
			int accepted = accept(server, nullptr, nullptr);
			if (accepted < 0)
				return;
			client = accepted;
			for (;;)
			{
				uint32_t header[2];
				if (!readAll(accepted, header, 8))
					break;
				std::string body(header[1], '\0');
				if (header[1] > 0 && !readAll(accepted, &body[0], header[1]))
					break;
				if (header[0] == 4)
				{
					pongs++;
					continue;
				}
				{
					std::lock_guard<std::mutex> guard(lock);
					received.push_back(body);
				}
				if (header[0] == 0)
				{
					handshakes++;
					if (refuseId)
					{
						sendFrame(2, "{\"code\":4000,\"message\":\"Invalid Client ID\"}");
						continue;
					}
					sendFrame(1, "{\"cmd\":\"DISPATCH\",\"evt\":\"READY\",\"data\":{\"v\":1,\"config\":{\"environment\":\"canary\"},\"user\":{\"id\":\"80351110224678912\","
						"\"username\":\"nelly\",\"global_name\":\"Nelly\",\"discriminator\":\"0\",\"avatar\":\"abc\",\"premium_type\":2}}}", 7);
				}
				else if (body.find("SET_ACTIVITY") != std::string::npos)
				{
					presences++;
					const size_t at = body.find("\"nonce\":\"") + 9;
					const std::string nonce = body.substr(at, body.find('"', at) - at);
					if (body.find("refuse me") != std::string::npos)
						sendFrame(1, "{\"cmd\":\"SET_ACTIVITY\",\"evt\":\"ERROR\",\"nonce\":\"" + nonce + "\",\"data\":{\"code\":4000,\"message\":\"child is invalid\"}}");
					else
						sendFrame(1, "{\"cmd\":\"SET_ACTIVITY\",\"evt\":null,\"nonce\":\"" + nonce + "\",\"data\":{}}", 11);
				}
				else
				{
					const size_t at = body.find("\"nonce\":\"") + 9;
					const std::string nonce = body.substr(at, body.find('"', at) - at);
					if (body.find("CURRENT_USER_UPDATE") != std::string::npos)
						sendFrame(1, "{\"cmd\":\"SUBSCRIBE\",\"evt\":\"ERROR\",\"nonce\":\"" + nonce + "\",\"data\":{\"code\":4006,\"message\":\"Not authenticated\"}}");
					else if (body.find("OPEN_OVERLAY_GUILD_INVITE") != std::string::npos)
						sendFrame(1, "{\"cmd\":\"OPEN_OVERLAY_GUILD_INVITE\",\"evt\":null,\"nonce\":\"" + nonce + "\",\"data\":{\"code\":\"multislice\",\"list\":[1,2.5,true,null]}}", 13);
					else if (body.find("GET_GUILDS") != std::string::npos)
						sendFrame(1, "{\"cmd\":\"GET_GUILDS\",\"evt\":\"ERROR\",\"nonce\":\"" + nonce + "\",\"data\":{\"code\":4006,\"message\":\"Not authenticated\"}}");
				}
			}
			int current = accepted;
			if (client.compare_exchange_strong(current, -1))
				close(accepted);
		}
	}
};

static bool nested = false;

static void updatesHandlers(const DiscordUser *user)
{
	(void)user;
	DiscordEventHandlers handlers = {};
	Discord_UpdateHandlers(&handlers);
	nested = true;
}

static void sendPresence(const char *details)
{
	DiscordQueue_UpdatePresence(0, "state", details, 0, 0, "", "", "", "", "", 0, 0, 0, "", "", "", "", "", "", "", false);
}

int main()
{
	char folder[] = "/tmp/hxdiscord-XXXXXX";
	if (mkdtemp(folder) == nullptr)
		return 1;
	const std::string root = folder;
	setenv("XDG_RUNTIME_DIR", root.c_str(), 1);
	setenv("TMPDIR", root.c_str(), 1);
	mkdir((root + "/app").c_str(), 0700);
	mkdir((root + "/app/com.discordapp.Discord").c_str(), 0700);

	DiscordQueue_Initialize("123456", false, "");
	expect(!waitFor([]() { return Discord_IsReady(); }, 700), "stays offline without Discord");
	expect(!DiscordQueue_IsRunning(), "Discord is not running");

	int events[16] = {0};
	std::string lastText;
	std::string lastName;
	int lastCommand = 0;
	int lastCode = 0;
	auto drain = [&]() {
		for (int type = DiscordQueue_Next(); type != 0; type = DiscordQueue_Next())
		{
			events[type]++;
			if (type == 9 || type == 10)
			{
				lastText = DiscordQueue_String(0);
				lastName = DiscordQueue_String(1);
				lastCommand = DiscordQueue_CommandId();
				lastCode = DiscordQueue_ErrorCode();
			}
		}
	};
	expect(DiscordQueue_SendCommand("GET_GUILDS", "{}", "") == 0, "commands wait for a connection");

	{
		FakeDiscord discord(root + "/app/com.discordapp.Discord/discord-ipc-0");
		expect(DiscordQueue_IsRunning(), "finds the Flatpak app");
		DiscordQueue_Reconnect();
		expect(waitFor([&]() { drain(); return events[1] == 1; }), "ready arrives in small pieces");
		expect(DiscordQueue_HasUser() && std::string(DiscordQueue_ConnectedGlobalName()) == "Nelly", "user name");
		expect(DiscordQueue_ConnectedPremiumType() == 2, "user premium type");
		expect(std::string(DiscordQueue_Environment()) == "canary", "environment");
		expect(waitFor([&]() { return discord.has("ACTIVITY_JOIN_REQUEST") && discord.has("\"ACTIVITY_JOIN\"") && discord.has("ACTIVITY_SPECTATE"); }), "subscribes to events");

		std::this_thread::sleep_for(std::chrono::milliseconds(60));
		DiscordQueue_Update();
		drain();
		expect(events[3] == 0, "a refused subscription is not an error of the game");

		const auto asked = std::chrono::steady_clock::now();
		const int invite = DiscordQueue_SendCommand("OPEN_OVERLAY_GUILD_INVITE", "{\"code\":\"multislice\",\"pid\":1}", "");
		expect(invite > 0 && waitFor([&]() { drain(); return events[9] == 1; }), "a command gets its answer");
		expect(std::chrono::steady_clock::now() - asked < std::chrono::milliseconds(300), "the answer doesn't wait for the next idle check");
		expect(lastCommand == invite && lastCode == 0 && lastText == "{\"code\":\"multislice\",\"list\":[1,2.5,true,null]}", "the answer keeps its data");
		expect(discord.has("\"args\":{\"code\":\"multislice\",\"pid\":1}"), "the command keeps its arguments");
		const int guilds = DiscordQueue_SendCommand("GET_GUILDS", "", "");
		expect(waitFor([&]() { drain(); return events[9] == 2; }) && lastCommand == guilds && lastCode == 4006 && lastText == "Not authenticated", "a refused command says why");
		expect(events[3] == 0, "a refused command is not an error of the game");
		expect(DiscordQueue_SendCommand("X", "[1]", "") == 0 && DiscordQueue_SendCommand("X", "{\"a\":", "") == 0 && DiscordQueue_SendCommand("", "{}", "") == 0, "broken arguments are not sent");
		expect(DiscordQueue_SendCommand("X", ("{\"a\":\"" + std::string(20000, 'x') + "\"}").c_str(), "") == 0, "arguments that are too big are not sent");
		const int lost = DiscordQueue_SendCommand("SUBSCRIBE", "{}", "ACTIVITY_INVITE");
		expect(waitFor([&]() { return discord.has("\"evt\":\"ACTIVITY_INVITE\""); }), "a command can carry an event");
		discord.sendFrame(1, "{\"cmd\":\"DISPATCH\",\"evt\":\"ACTIVITY_INVITE\",\"data\":{\"message\":\"oi\"}}");
		expect(waitFor([&]() { drain(); return events[10] == 1; }) && lastName == "ACTIVITY_INVITE" && lastText == "{\"message\":\"oi\"}", "other events arrive with their data");
		discord.sendFrame(1, "{\"cmd\":\"DISPATCH\",\"evt\":\"CURRENT_USER_UPDATE\",\"data\":{\"id\":\"80351110224678912\",\"username\":\"nelly\",\"global_name\":\"Nelly 2\",\"premium_type\":0}}");
		expect(waitFor([&]() { drain(); return events[8] == 1; }) && std::string(DiscordQueue_ConnectedGlobalName()) == "Nelly 2" && DiscordQueue_ConnectedPremiumType() == 0, "a changed name arrives");

		sendPresence("first");
		expect(waitFor([&]() { return DiscordQueue_PresenceAccepted(); }), "presence is accepted");
		expect(!discord.has("\"name\":"), "no name of its own unless asked");
		DiscordQueue_SetActivityName("Ch\xC3\xA1");
		sendPresence("named");
		expect(waitFor([&]() { return discord.has("\"name\":\"Ch\xC3\xA1\""); }), "a name for every presence");
		DiscordQueue_UpdatePresenceEx(0, "state", "own name", 0, 0, "", "", "", "", "", 0, 0, 0, "", "", "", "", "", "", "", false, 0, "", "", "", "", "Chapter Two");
		expect(waitFor([&]() { return discord.has("\"name\":\"Chapter Two\""); }), "a presence with its own name");
		DiscordQueue_SetActivityName("");
		const int sent = discord.presences;
		sendPresence(std::string(20000, 'x').c_str());
		waitFor([]() { return false; }, 700);
		expect(Discord_IsReady() && discord.presences == sent, "a presence that is too big isn't sent in half");
		sendPresence("refuse me");
		expect(!DiscordQueue_PresenceAccepted(), "new presence is not accepted yet");
		expect(waitFor([&]() { drain(); return events[3] == 1; }), "refused presence reports an error");
		expect(!DiscordQueue_PresenceAccepted(), "refused presence is not accepted");

		discord.sendFrame(3, "{\"ping\":1}", 3);
		expect(waitFor([&]() { return discord.pongs == 1; }), "answers a ping in pieces");
		discord.sendFrame(1, "{\"cmd\":\"DISPATCH\",\"evt\":\"BIG\",\"data\":\"" + std::string(100000, 'x') + "\"}");
		discord.sendFrame(1, "not json");
		discord.sendFrame(1, "{\"cmd\":\"DISPATCH\",\"evt\":\"ACTIVITY_JOIN\",\"data\":{\"secret\":\"lobby\"}}", 5);
		expect(waitFor([&]() { drain(); return events[4] == 1; }), "survives a frame that is too big and broken JSON");
		expect(Discord_IsReady(), "still connected");

		const int before = discord.handshakes;
		discord.clear();
		sendPresence("second");
		waitFor([&]() { return DiscordQueue_PresenceAccepted(); });
		discord.drop();
		expect(waitFor([&]() { drain(); return events[2] >= 1; }), "reports the disconnection");
		expect(events[9] == 3 && lastCommand == lost && lastCode == -1, "a command without an answer fails when Discord closes");
		expect(waitFor([&]() { drain(); return discord.handshakes > before && events[1] == 2; }, 8000), "connects again");
		discord.clear();
		discord.drop();
		waitFor([&]() { drain(); return events[2] >= 2; });
		DiscordQueue_Reconnect();
		expect(waitFor([&]() { drain(); return discord.has("\"ACTIVITY_JOIN\"") && discord.has("second"); }, 8000), "subscribes again and sends the presence again");
	}

	expect(waitFor([&]() { drain(); return !Discord_IsReady(); }), "notices that Discord closed");
	expect(!DiscordQueue_IsRunning(), "Discord is gone");
	std::this_thread::sleep_for(std::chrono::seconds(12));
	drain();
	events[1] = 0;
	{
		FakeDiscord discord(root + "/discord-ipc-3");
		expect(waitFor([&]() { drain(); return events[1] == 1; }, 7000), "finds Discord by itself soon after it opens");
	}
	DiscordQueue_Shutdown();
	{
		FakeDiscord discord(root + "/discord-ipc-0");
		DiscordEventHandlers handlers = {};
		handlers.ready = updatesHandlers;
		const auto started = std::chrono::steady_clock::now();
		Discord_Initialize("123456", &handlers, false, nullptr);
		expect(waitFor([]() { return Discord_IsReady(); }) && std::chrono::steady_clock::now() - started < std::chrono::milliseconds(300), "connects without waiting for the next idle check");
		expect(waitFor([]() { return nested; }), "a callback can change the handlers");
		Discord_Shutdown();
	}
	{
		FakeDiscord discord(root + "/discord-ipc-0");
		discord.refuseId = true;
		DiscordQueue_Initialize("1", false, "");
		expect(waitFor([]() { return DiscordQueue_IsRejected(); }), "notices an application id that Discord refuses");
		const int tries = discord.handshakes;
		waitFor([]() { return false; }, 2500);
		expect(discord.handshakes == tries, "doesn't insist with a refused id");
		discord.refuseId = false;
		drain();
		events[1] = 0;
		DiscordQueue_Reconnect();
		expect(waitFor([&]() { drain(); return events[1] == 1; }) && !DiscordQueue_IsRejected(), "tries again when asked");
		discord.drop();
		waitFor([&]() { drain(); return !Discord_IsReady(); });
		expect(waitFor([&]() { drain(); return events[1] == 2; }, 8000) && !DiscordQueue_IsRejected(), "a later disconnection is not a refusal");
	}
	DiscordQueue_Shutdown();
	rmdir((root + "/app/com.discordapp.Discord").c_str());
	rmdir((root + "/app").c_str());
	rmdir(root.c_str());
	std::printf(failures == 0 ? "All passed\n" : "%d failed\n", failures);
	return failures == 0 ? 0 : 1;
}
