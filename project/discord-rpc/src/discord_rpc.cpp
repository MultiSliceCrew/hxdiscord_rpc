#include "discord_rpc.hpp"
#include "backoff.hpp"
#include "msg_queue.hpp"
#include "rpc_connection.hpp"
#include "serialization.hpp"

#include <atomic>
#include <chrono>
#include <deque>
#include <mutex>
#include <set>
#include <string>

#if defined(__APPLE__)
#include <TargetConditionals.h>
#endif

#ifdef _MSC_VER
#include <windows.h>
#endif

#ifndef DISCORD_DISABLE_IO_THREAD
#include <condition_variable>
#include <thread>
#endif

constexpr size_t MaxMessageSize{16 * 1024};
constexpr size_t MessageQueueSize{16};
constexpr size_t JoinQueueSize{8};

struct QueuedMessage
{
	size_t length;
	char buffer[MaxMessageSize];

	void Copy(const QueuedMessage &other)
	{
		length = other.length;

		if (length)
			memcpy(buffer, other.buffer, length);
	}
};

struct User
{
	char userId[32];
	char username[344];
	char globalName[344];
	char discriminator[8];
	char avatar[128];
	DiscordPremiumType premiumType;
	bool bot;
};

struct Reply
{
	int id{0};
	bool ok{false};
	int code{0};
	std::string event;
	std::string json;
};

constexpr size_t MaxReplies{128};
constexpr int InvalidClientId{4000};

static RpcConnection *Connection{nullptr};
static DiscordEventHandlers QueuedHandlers{};
static DiscordEventHandlers Handlers{};
static std::atomic_bool WasJustConnected{false};
static std::atomic_bool WasJustDisconnected{false};
static std::atomic_bool GotErrorMessage{false};
static std::atomic_bool WasJoinGame{false};
static std::atomic_bool WasSpectateGame{false};
static std::atomic_bool UpdatePresence{false};
static char JoinGameSecret[256];
static char SpectateGameSecret[256];
static int LastErrorCode{0};
static char LastErrorMessage[256];
static int LastDisconnectErrorCode{0};
static char LastDisconnectErrorMessage[256];
static std::mutex PresenceMutex;
static std::mutex HandlerMutex;
static QueuedMessage QueuedPresence{};
static MsgQueue<QueuedMessage, MessageQueueSize> SendQueue;
static MsgQueue<User, JoinQueueSize> JoinAskQueue;
static User connectedUser;
static std::mutex UserMutex;
static std::atomic_bool WasUserUpdated{false};
static std::mutex SendMutex;
static std::mutex ReplyMutex;
static std::set<int> WaitingCommands;
static std::deque<Reply> Replies;
static std::atomic_int WaitingReplies{0};
static std::atomic_bool Rejected{false};
static std::atomic_bool Greeting{false};
static std::string ActivityName;

// We want to auto connect, and retry on failure, but not as fast as possible.
// This does expoential backoff from 0.5 seconds to 1 minute
static Backoff ReconnectTimeMs(500, 60 * 1000);
static auto NextConnect = std::chrono::system_clock::now();
static int Pid{0};
static std::atomic_int Nonce{1};
static std::atomic_int SentPresence{0};
static std::atomic_int AcceptedPresence{0};
static std::atomic_bool ReconnectNow{false};
static char Environment[32];
static std::mutex EnvironmentMutex;

static const std::chrono::seconds ProbeInterval{4};
static auto NextProbe = std::chrono::system_clock::now();
static bool WasAvailable{false};

#ifndef DISCORD_DISABLE_IO_THREAD
static void Discord_UpdateConnection(void);
class IoThreadHolder
{
private:
	std::atomic_bool keepRunning{true};
	std::atomic_bool finished{false};
	std::mutex waitForIOMutex;
	std::condition_variable waitForIOActivity;
	std::thread ioThread;

public:
	void Start()
	{
		keepRunning.store(true);
		finished.store(false);
		ioThread = std::thread(
		    [&]()
		    {
			    Discord_UpdateConnection();
			    while (keepRunning.load())
			    {
				    std::unique_lock<std::mutex> lock(waitForIOMutex);
				    waitForIOActivity.wait_for(lock, std::chrono::milliseconds(WaitingReplies.load() > 0 || Greeting.load() ? 25 : 500));
				    Discord_UpdateConnection();
			    }
			    finished.store(true);
		    });
	}

	void Notify()
	{
		waitForIOActivity.notify_all();
	}

	void Stop()
	{
		keepRunning.exchange(false);

		Notify();

		if (!ioThread.joinable())
			return;

#ifdef _MSC_VER
		// A Discord that hangs never takes what was written to its pipe, and the game would wait for it to close
		for (int tries = 0; tries < 100 && !finished.load(); ++tries)
		{
			std::this_thread::sleep_for(std::chrono::milliseconds(5));

			if (!finished.load())
				CancelSynchronousIo((HANDLE)ioThread.native_handle());
		}
#endif

		ioThread.join();
	}

	~IoThreadHolder()
	{
		Stop();
	}
};
#else
class IoThreadHolder
{
public:
	void Start() {}
	void Stop() {}
	void Notify() {}
};
#endif

static IoThreadHolder *IoThread{nullptr};

static void ReadUser(User &target, JsonValue *user)
{
	StringCopyOptional(target.userId, GetStrMember(user, "id"));
	StringCopyOptional(target.username, GetStrMember(user, "username"));
	StringCopyOptional(target.globalName, GetStrMember(user, "global_name"));
	StringCopyOptional(target.discriminator, GetStrMember(user, "discriminator"));
	StringCopyOptional(target.avatar, GetStrMember(user, "avatar"));
	target.premiumType = (DiscordPremiumType)GetIntMember(user, "premium_type");
	target.bot = GetBoolMember(user, "bot");
}

static std::string Stringify(JsonDocument &message, const char *name)
{
	auto member = message.FindMember(name);

	if (member == message.MemberEnd() || member->value.IsNull())
		return std::string();

	rapidjson::StringBuffer buffer;
	rapidjson::Writer<rapidjson::StringBuffer> writer(buffer);
	member->value.Accept(writer);
	return std::string(buffer.GetString(), buffer.GetSize());
}

static void PushReply(Reply &&reply)
{
	std::lock_guard<std::mutex> guard(ReplyMutex);

	if (Replies.size() >= MaxReplies)
		Replies.pop_front();

	Replies.push_back(std::move(reply));
}

static bool TakeWaiting(int id)
{
	std::lock_guard<std::mutex> guard(ReplyMutex);

	if (WaitingCommands.erase(id) == 0)
		return false;

	WaitingReplies.store((int)WaitingCommands.size());
	return true;
}

static void DropWaiting(const char *message)
{
	std::set<int> dropped;

	{
		std::lock_guard<std::mutex> guard(ReplyMutex);
		dropped.swap(WaitingCommands);
		WaitingReplies.store(0);
	}

	for (const int id : dropped)
	{
		Reply reply;
		reply.id = id;
		reply.code = -1;
		reply.json = message;
		PushReply(std::move(reply));
	}
}

#ifdef DISCORD_DISABLE_IO_THREAD
void Discord_UpdateConnection(void)
#else
static void Discord_UpdateConnection(void)
#endif
{
	if (!Connection)
		return;

	if (!Connection->IsOpen())
	{
		const auto now = std::chrono::system_clock::now();

		if (Rejected.load() && !ReconnectNow.load())
			return;

		if (now >= NextProbe && now < NextConnect)
		{
			NextProbe = now + ProbeInterval;

			const bool available = BaseConnection::Available();

			if (available && !WasAvailable)
			{
				ReconnectTimeMs.reset();
				NextConnect = now;
			}

			WasAvailable = available;
		}

		if (ReconnectNow.exchange(false))
		{
			Rejected.store(false);
			ReconnectTimeMs.reset();
			NextConnect = now;
		}

		if (now >= NextConnect || Connection->state == RpcConnection::State::SentHandshake)
		{
			NextConnect =
			    std::chrono::system_clock::now() + std::chrono::duration<int64_t, std::milli>{ReconnectTimeMs.nextDelay()};

			Connection->Open();
			Greeting.store(Connection->state == RpcConnection::State::SentHandshake);
		}
	}
	else
	{
		for (;;)
		{
			JsonDocument message;

			if (!Connection->Read(message))
				break;

			const char *evtName = GetStrMember(&message, "evt");
			const char *nonce = GetStrMember(&message, "nonce");

			if (nonce)
			{
				const int id = atoi(nonce);

				if (id < 0)
					continue;

				const bool failed = evtName && strcmp(evtName, "ERROR") == 0;

				if (TakeWaiting(id))
				{
					Reply reply;
					reply.id = id;
					reply.ok = !failed;

					if (failed)
					{
						auto data = GetObjMember(&message, "data");
						reply.code = GetIntMember(data, "code");
						reply.json = GetStrMember(data, "message", "");
					}
					else
						reply.json = Stringify(message, "data");

					PushReply(std::move(reply));
				}
				else if (failed)
				{
					auto data = GetObjMember(&message, "data");
					LastErrorCode = GetIntMember(data, "code");
					StringCopy(LastErrorMessage, GetStrMember(data, "message", ""));
					GotErrorMessage.store(true);
				}
				else if (strcmp(GetStrMember(&message, "cmd", ""), "SET_ACTIVITY") == 0)
					AcceptedPresence.store(id);
			}
			else
			{
				if (evtName == nullptr)
					continue;

				auto data = GetObjMember(&message, "data");

				if (strcmp(evtName, "ACTIVITY_JOIN") == 0)
				{
					auto secret = GetStrMember(data, "secret");

					if (secret)
					{
						StringCopy(JoinGameSecret, secret);

						WasJoinGame.store(true);
					}
				}
				else if (strcmp(evtName, "ACTIVITY_SPECTATE") == 0)
				{
					auto secret = GetStrMember(data, "secret");

					if (secret)
					{
						StringCopy(SpectateGameSecret, secret);

						WasSpectateGame.store(true);
					}
				}
				else if (strcmp(evtName, "ACTIVITY_JOIN_REQUEST") == 0)
				{
					auto user = GetObjMember(data, "user");
					auto joinReq = GetStrMember(user, "id") && GetStrMember(user, "username") ? JoinAskQueue.GetNextAddMessage() : nullptr;

					if (joinReq)
					{
						ReadUser(*joinReq, user);
						JoinAskQueue.CommitAdd();
					}
				}
				else if (strcmp(evtName, "CURRENT_USER_UPDATE") == 0)
				{
					if (GetStrMember(data, "id") && GetStrMember(data, "username"))
					{
						std::lock_guard<std::mutex> guard(UserMutex);
						ReadUser(connectedUser, data);
						WasUserUpdated.store(true);
					}
				}
				else if (strcmp(evtName, "READY") != 0)
				{
					Reply reply;
					reply.event = evtName;
					reply.json = Stringify(message, "data");
					PushReply(std::move(reply));
				}
			}
		}

		if (UpdatePresence.exchange(false))
		{
			QueuedMessage local;

			{
				std::lock_guard<std::mutex> guard(PresenceMutex);

				local.Copy(QueuedPresence);
			}

			if (local.length && !Connection->Write(local.buffer, local.length))
				UpdatePresence.exchange(true);
		}

		while (SendQueue.HavePendingSends())
		{
			auto qmessage = SendQueue.GetNextSendMessage();

			Connection->Write(qmessage->buffer, qmessage->length);

			SendQueue.CommitSend();
		}
	}
}

static void SignalIOActivity()
{
	if (IoThread != nullptr)
		IoThread->Notify();
}

static bool RegisterForEvent(const char *evtName)
{
	std::lock_guard<std::mutex> guard(SendMutex);
	auto qmessage = SendQueue.GetNextAddMessage();

	if (qmessage)
	{
		qmessage->length = JsonWriteSubscribeCommand(qmessage->buffer, sizeof(qmessage->buffer), -(Nonce++), evtName);
		SendQueue.CommitAdd();
		SignalIOActivity();
		return true;
	}

	return false;
}

static bool DeregisterForEvent(const char *evtName)
{
	std::lock_guard<std::mutex> guard(SendMutex);
	auto qmessage = SendQueue.GetNextAddMessage();

	if (qmessage)
	{
		qmessage->length = JsonWriteUnsubscribeCommand(qmessage->buffer, sizeof(qmessage->buffer), -(Nonce++), evtName);
		SendQueue.CommitAdd();
		SignalIOActivity();
		return true;
	}

	return false;
}

bool Discord_IsSupported(void)
{
#if defined(__ANDROID__) || (defined(__APPLE__) && TARGET_OS_IPHONE)
	return false;
#else
	return true;
#endif
}

bool Discord_IsReady(void)
{
	return Connection != nullptr && Connection->IsOpen();
}

void Discord_Initialize(const char *applicationId, DiscordEventHandlers *handlers, bool autoRegister, const char *optionalSteamId)
{
	if (!Discord_IsSupported())
		return;

	if (IoThread == nullptr)
		IoThread = new (std::nothrow) IoThreadHolder();

	if (IoThread == nullptr)
		return;

	if (autoRegister)
	{
		if (optionalSteamId && optionalSteamId[0])
			Discord_RegisterSteamGame(applicationId, optionalSteamId);
		else
			Discord_Register(applicationId, nullptr);
	}

	Pid = GetProcessId();

	{
		std::lock_guard<std::mutex> guard(HandlerMutex);

		if (handlers)
			QueuedHandlers = (*handlers);
		else
			QueuedHandlers = {};

		Handlers = {};
	}

	if (Connection)
		return;

	Connection = RpcConnection::Create(applicationId);

	Connection->onConnect = [](JsonDocument &readyMessage)
	{
		{
			std::lock_guard<std::mutex> guard(HandlerMutex);
			Handlers = {};
		}

		Discord_UpdateHandlers(&QueuedHandlers);

		{
			std::lock_guard<std::mutex> guard(EnvironmentMutex);
			auto config = GetObjMember(GetObjMember(&readyMessage, "data"), "config");
			StringCopyOptional(Environment, GetStrMember(config, "environment"));
		}

		WasAvailable = true;

		UpdatePresence.exchange(true);
		SignalIOActivity();

		auto data = GetObjMember(&readyMessage, "data");
		auto user = GetObjMember(data, "user");

		if (GetStrMember(user, "id") && GetStrMember(user, "username"))
		{
			std::lock_guard<std::mutex> guard(UserMutex);
			ReadUser(connectedUser, user);
		}

		WasJustConnected.exchange(true);
		ReconnectTimeMs.reset();
	};

	Connection->onDisconnect = [](int err, const char *message)
	{
		LastDisconnectErrorCode = err;
		StringCopy(LastDisconnectErrorMessage, message);
		WasJustDisconnected.exchange(true);
		DropWaiting("Disconnected");

		if (err == InvalidClientId)
			Rejected.store(true);

		NextConnect = std::chrono::system_clock::now() + std::chrono::duration<int64_t, std::milli>{ReconnectTimeMs.nextDelay()};
	};

	IoThread->Start();
}

void Discord_Shutdown(void)
{
	if (!Connection)
		return;

	if (IoThread != nullptr)
	{
		IoThread->Stop();
		delete IoThread;
		IoThread = nullptr;
	}

	Connection->onConnect = nullptr;
	Connection->onDisconnect = nullptr;

	{
		std::lock_guard<std::mutex> guard(HandlerMutex);
		Handlers = {};
	}

	{
		std::lock_guard<std::mutex> guard(ReplyMutex);
		WaitingCommands.clear();
		Replies.clear();
		WaitingReplies.store(0);
	}

	Rejected.store(false);
	Greeting.store(false);
	WasUserUpdated.store(false);
	SentPresence.store(0);
	AcceptedPresence.store(0);
	WasAvailable = false;
	NextConnect = std::chrono::system_clock::now();
	ReconnectTimeMs.reset();

	QueuedPresence.length = 0;
	UpdatePresence.exchange(false);

	RpcConnection::Destroy(Connection);
}

void Discord_UpdatePresence(const DiscordRichPresence *presence)
{
	{
		std::lock_guard<std::mutex> guard(PresenceMutex);
		const int nonce = Nonce++;
		SentPresence.store(nonce);

		if (presence != nullptr && !(presence->name && presence->name[0]) && !ActivityName.empty())
		{
			DiscordRichPresence named = *presence;
			named.name = ActivityName.c_str();
			QueuedPresence.length = JsonWriteRichPresenceObj(QueuedPresence.buffer, sizeof(QueuedPresence.buffer), nonce, Pid, &named);
		}
		else
			QueuedPresence.length = JsonWriteRichPresenceObj(QueuedPresence.buffer, sizeof(QueuedPresence.buffer), nonce, Pid, presence);

		UpdatePresence.exchange(true);
	}

	SignalIOActivity();
}

void Discord_ClearPresence(void)
{
	Discord_UpdatePresence(nullptr);
}

void Discord_SetActivityName(const char *name)
{
	std::lock_guard<std::mutex> guard(PresenceMutex);
	ActivityName = name != nullptr ? name : "";
}

void Discord_Respond(const char *userId, DiscordActivityJoinRequestReply reply)
{
	if (!Connection || !Connection->IsOpen())
		return;

	std::lock_guard<std::mutex> guard(SendMutex);
	auto qmessage = SendQueue.GetNextAddMessage();

	if (qmessage)
	{
		qmessage->length = JsonWriteJoinReply(qmessage->buffer, sizeof(qmessage->buffer), userId, reply, Nonce++);
		SendQueue.CommitAdd();
		SignalIOActivity();
	}
}

int Discord_SendCommand(const char *command, const char *arguments, const char *event)
{
	if (!Connection || !Connection->IsOpen())
		return 0;

	static char buffer[MaxMessageSize];

	std::lock_guard<std::mutex> guard(SendMutex);
	const int id = Nonce++;
	const size_t length = JsonWriteCommand(buffer, sizeof(buffer), id, command, arguments, event);

	if (length == 0)
		return 0;

	auto qmessage = SendQueue.GetNextAddMessage();

	if (!qmessage)
		return 0;

	{
		std::lock_guard<std::mutex> replies(ReplyMutex);
		WaitingCommands.insert(id);
		WaitingReplies.store((int)WaitingCommands.size());
	}

	memcpy(qmessage->buffer, buffer, length);
	qmessage->length = length;
	SendQueue.CommitAdd();
	SignalIOActivity();
	return id;
}

bool Discord_IsRejected(void)
{
	return Rejected.load();
}

static void CallWithUser(void (*callback)(const DiscordUser *), const User &source)
{
	const DiscordUser user{source.userId, source.username, source.globalName, source.discriminator, source.avatar, source.premiumType, source.bot};
	callback(&user);
}

// A callback may change the handlers, so none is called while they are locked
static DiscordEventHandlers CurrentHandlers()
{
	std::lock_guard<std::mutex> guard(HandlerMutex);
	return Handlers;
}

static User CurrentUser()
{
	std::lock_guard<std::mutex> guard(UserMutex);
	return connectedUser;
}

void Discord_RunCallbacks(void)
{
	if (!Connection)
		return;

	const bool wasDisconnected = WasJustDisconnected.exchange(false);
	const bool isConnected = Connection->IsOpen();

	auto disconnected = []()
	{
		if (auto callback = CurrentHandlers().disconnected)
			callback(LastDisconnectErrorCode, LastDisconnectErrorMessage);
	};

	if (isConnected && wasDisconnected)
		disconnected();

	if (WasJustConnected.exchange(false))
	{
		if (auto callback = CurrentHandlers().ready)
			CallWithUser(callback, CurrentUser());
	}

	if (WasUserUpdated.exchange(false))
	{
		if (auto callback = CurrentHandlers().userUpdated)
			CallWithUser(callback, CurrentUser());
	}

	std::deque<Reply> replies;

	{
		std::lock_guard<std::mutex> guard(ReplyMutex);
		replies.swap(Replies);
	}

	for (const Reply &reply : replies)
	{
		const DiscordEventHandlers handlers = CurrentHandlers();

		if (reply.id > 0)
		{
			if (handlers.commandReply)
				handlers.commandReply(reply.id, reply.ok, reply.code, reply.json.c_str());
		}
		else if (handlers.dispatched)
			handlers.dispatched(reply.event.c_str(), reply.json.c_str());
	}

	if (GotErrorMessage.exchange(false))
	{
		if (auto callback = CurrentHandlers().errored)
			callback(LastErrorCode, LastErrorMessage);
	}

	if (WasJoinGame.exchange(false))
	{
		if (auto callback = CurrentHandlers().joinGame)
			callback(JoinGameSecret);
	}

	if (WasSpectateGame.exchange(false))
	{
		if (auto callback = CurrentHandlers().spectateGame)
			callback(SpectateGameSecret);
	}

	while (JoinAskQueue.HavePendingSends())
	{
		if (auto callback = CurrentHandlers().joinRequest)
			CallWithUser(callback, *JoinAskQueue.GetNextSendMessage());

		JoinAskQueue.CommitSend();
	}

	if (!isConnected && wasDisconnected)
		disconnected();
}

void Discord_UpdateHandlers(DiscordEventHandlers *newHandlers)
{
	if (newHandlers)
	{
		std::lock_guard<std::mutex> guard(HandlerMutex);

		if (!Handlers.joinGame && newHandlers->joinGame)
			RegisterForEvent("ACTIVITY_JOIN");
		else if (Handlers.joinGame && !newHandlers->joinGame)
			DeregisterForEvent("ACTIVITY_JOIN");

		if (!Handlers.spectateGame && newHandlers->spectateGame)
			RegisterForEvent("ACTIVITY_SPECTATE");
		else if (Handlers.spectateGame && !newHandlers->spectateGame)
			DeregisterForEvent("ACTIVITY_SPECTATE");

		if (!Handlers.joinRequest && newHandlers->joinRequest)
			RegisterForEvent("ACTIVITY_JOIN_REQUEST");
		else if (Handlers.joinRequest && !newHandlers->joinRequest)
			DeregisterForEvent("ACTIVITY_JOIN_REQUEST");

		if (!Handlers.userUpdated && newHandlers->userUpdated)
			RegisterForEvent("CURRENT_USER_UPDATE");
		else if (Handlers.userUpdated && !newHandlers->userUpdated)
			DeregisterForEvent("CURRENT_USER_UPDATE");

		Handlers = *newHandlers;
	}
	else
	{
		std::lock_guard<std::mutex> guard(HandlerMutex);

		Handlers = {};
	}
}

bool Discord_IsRunning(void)
{
	return Discord_IsReady() || BaseConnection::Available();
}

void Discord_Reconnect(void)
{
	ReconnectNow.store(true);
	SignalIOActivity();
}

bool Discord_PresenceAccepted(void)
{
	return SentPresence.load() != 0 && SentPresence.load() == AcceptedPresence.load();
}

int Discord_Environment(char *buffer, int size)
{
	std::lock_guard<std::mutex> guard(EnvironmentMutex);
	const int length = (int)strlen(Environment);
	if (buffer != nullptr && size > 0)
	{
		const int copied = length < size ? length : size - 1;
		memcpy(buffer, Environment, copied);
		buffer[copied] = '\0';
	}
	return length;
}

bool Discord_UsesSocialSdk(void)
{
	return false;
}

bool Discord_IsAuthorized(void)
{
	return true;
}

int Discord_AccessToken(char *buffer, int size)
{
	if (buffer != nullptr && size > 0)
		buffer[0] = '\0';
	return 0;
}

void Discord_Authorize(void) {}

void Discord_SignOut(void) {}

void Discord_SetAutoAuthorize(bool enabled)
{
	(void)enabled;
}

void Discord_SetStoragePath(const char *path)
{
	(void)path;
}
