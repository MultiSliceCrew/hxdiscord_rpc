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
			}
			int current = accepted;
			if (client.compare_exchange_strong(current, -1))
				close(accepted);
		}
	}
};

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

	int events[8] = {0};
	auto drain = [&]() {
		for (int type = DiscordQueue_Next(); type != 0; type = DiscordQueue_Next())
			events[type]++;
	};

	{
		FakeDiscord discord(root + "/app/com.discordapp.Discord/discord-ipc-0");
		expect(DiscordQueue_IsRunning(), "finds the Flatpak app");
		DiscordQueue_Reconnect();
		expect(waitFor([&]() { drain(); return events[1] == 1; }), "ready arrives in small pieces");
		expect(DiscordQueue_HasUser() && std::string(DiscordQueue_ConnectedGlobalName()) == "Nelly", "user name");
		expect(DiscordQueue_ConnectedPremiumType() == 2, "user premium type");
		expect(std::string(DiscordQueue_Environment()) == "canary", "environment");
		expect(waitFor([&]() { return discord.has("ACTIVITY_JOIN_REQUEST") && discord.has("\"ACTIVITY_JOIN\"") && discord.has("ACTIVITY_SPECTATE"); }), "subscribes to events");

		sendPresence("first");
		expect(waitFor([&]() { return DiscordQueue_PresenceAccepted(); }), "presence is accepted");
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
	rmdir((root + "/app/com.discordapp.Discord").c_str());
	rmdir((root + "/app").c_str());
	rmdir(root.c_str());
	std::printf(failures == 0 ? "All passed\n" : "%d failed\n", failures);
	return failures == 0 ? 0 : 1;
}
