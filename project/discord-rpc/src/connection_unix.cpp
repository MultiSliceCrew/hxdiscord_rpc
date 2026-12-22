#include "connection.hpp"

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdio.h>
#include <string.h>
#include <string>
#include <sys/socket.h>
#include <sys/types.h>
#include <sys/un.h>
#include <unistd.h>
#include <vector>

int GetProcessId()
{
	return getpid();
}

struct BaseConnectionUnix : public BaseConnection
{
	int sock{-1};
};

static BaseConnectionUnix Connection;

static void AddUnique(std::vector<std::string> &paths, const std::string &path)
{
	if (path.empty())
		return;

	for (const auto &known : paths)
		if (known == path)
			return;

	paths.push_back(path);
}

static std::vector<std::string> GetSocketFolders()
{
	std::vector<std::string> roots;

	for (const char *name : {"XDG_RUNTIME_DIR", "TMPDIR", "TMP", "TEMP"})
	{
		const char *value = getenv(name);

		if (value && value[0])
		{
			std::string path = value;

			while (path.size() > 1 && path.back() == '/')
				path.pop_back();

			AddUnique(roots, path);
		}
	}

	AddUnique(roots, "/run/user/" + std::to_string(getuid()));
	AddUnique(roots, "/tmp");

	std::vector<std::string> folders;

	for (const auto &root : roots)
	{
		AddUnique(folders, root);
#ifndef __APPLE__
		for (const char *package : {"app/com.discordapp.Discord",
					    "app/com.discordapp.DiscordCanary",
					    "app/com.discordapp.DiscordPTB",
					    "app/dev.vencord.Vesktop",
					    ".flatpak/com.discordapp.Discord/xdg-run",
					    ".flatpak/dev.vencord.Vesktop/xdg-run",
					    "snap.discord",
					    "snap.discord-canary",
					    "snap.discord-ptb"})
			AddUnique(folders, root + "/" + package);
#endif
	}

	return folders;
}

static bool FillAddress(sockaddr_un &address, const std::string &folder, int number)
{
	address.sun_family = AF_UNIX;

	int length = snprintf(address.sun_path, sizeof(address.sun_path), "%s/discord-ipc-%d", folder.c_str(), number);

	return length > 0 && (size_t)length < sizeof(address.sun_path);
}

bool BaseConnection::Available()
{
	for (const auto &folder : GetSocketFolders())
	{
		for (int number = 0; number < 10; ++number)
		{
			sockaddr_un address{};

			if (FillAddress(address, folder, number) && access(address.sun_path, R_OK | W_OK) == 0)
				return true;
		}
	}

	return false;
}

BaseConnection *BaseConnection::Create()
{
	return &Connection;
}

void BaseConnection::Destroy(BaseConnection *&c)
{
	auto self = reinterpret_cast<BaseConnectionUnix *>(c);
	self->Close();
	c = nullptr;
}

static int CreateSocket()
{
#ifdef SOCK_CLOEXEC
	int sock = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
#else
	int sock = socket(AF_UNIX, SOCK_STREAM, 0);
#endif

	if (sock == -1)
		return -1;

#ifndef SOCK_CLOEXEC
	fcntl(sock, F_SETFD, FD_CLOEXEC);
#endif

	fcntl(sock, F_SETFL, O_NONBLOCK);

#ifdef SO_NOSIGPIPE
	int optval = 1;

	setsockopt(sock, SOL_SOCKET, SO_NOSIGPIPE, &optval, sizeof(optval));
#endif

	return sock;
}

bool BaseConnection::Open()
{
	auto self = reinterpret_cast<BaseConnectionUnix *>(this);

	for (const auto &folder : GetSocketFolders())
	{
		for (int number = 0; number < 10; ++number)
		{
			sockaddr_un address{};

			if (!FillAddress(address, folder, number) || access(address.sun_path, F_OK) != 0)
				continue;

			self->sock = CreateSocket();

			if (self->sock == -1)
				return false;

			if (connect(self->sock, (const sockaddr *)&address, sizeof(address)) == 0)
			{
				self->isOpen = true;
				return true;
			}

			self->Close();
		}
	}

	return false;
}

bool BaseConnection::Close()
{
	auto self = reinterpret_cast<BaseConnectionUnix *>(this);

	if (self->sock == -1)
		return false;

	close(self->sock);

	self->sock = -1;
	self->isOpen = false;

	return true;
}

bool BaseConnection::Write(const void *data, size_t length)
{
	auto self = reinterpret_cast<BaseConnectionUnix *>(this);

	if (self->sock == -1)
		return false;

#ifdef MSG_NOSIGNAL
	const int flags = MSG_NOSIGNAL;
#else
	const int flags = 0;
#endif

	const char *bytes = (const char *)data;
	size_t sent = 0;

	while (sent < length)
	{
		ssize_t part = send(self->sock, bytes + sent, length - sent, flags);

		if (part > 0)
		{
			sent += (size_t)part;
			continue;
		}

		if (part < 0 && errno == EINTR)
			continue;

		if (part < 0 && (errno == EAGAIN || errno == EWOULDBLOCK))
		{
			pollfd waiting{self->sock, POLLOUT, 0};

			if (poll(&waiting, 1, 1000) > 0)
				continue;
		}

		Close();
		return false;
	}

	return true;
}

size_t BaseConnection::ReadSome(void *data, size_t length)
{
	auto self = reinterpret_cast<BaseConnectionUnix *>(this);

	if (self->sock == -1 || length == 0)
		return 0;

	for (;;)
	{
		ssize_t got = recv(self->sock, data, length, 0);

		if (got > 0)
			return (size_t)got;

		if (got < 0 && errno == EINTR)
			continue;

		if (got < 0 && (errno == EAGAIN || errno == EWOULDBLOCK))
			return 0;

		Close();
		return 0;
	}
}
