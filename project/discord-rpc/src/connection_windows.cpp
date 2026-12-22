#include "connection.hpp"

#include <windows.h>

int GetProcessId()
{
	return (int)GetCurrentProcessId();
}

struct BaseConnectionWin : public BaseConnection
{
	HANDLE pipe{INVALID_HANDLE_VALUE};
};

static BaseConnectionWin Connection;

BaseConnection *BaseConnection::Create()
{
	return &Connection;
}

void BaseConnection::Destroy(BaseConnection *&c)
{
	auto self = reinterpret_cast<BaseConnectionWin *>(c);
	self->Close();
	c = nullptr;
}

bool BaseConnection::Open()
{
	wchar_t pipeName[]{L"\\\\?\\pipe\\discord-ipc-0"};
	const size_t pipeDigit = sizeof(pipeName) / sizeof(wchar_t) - 2;
	pipeName[pipeDigit] = L'0';

	auto self = reinterpret_cast<BaseConnectionWin *>(this);

	for (;;)
	{
		self->pipe = CreateFileW(pipeName, GENERIC_READ | GENERIC_WRITE, 0, nullptr, OPEN_EXISTING, 0, nullptr);

		if (self->pipe != INVALID_HANDLE_VALUE)
		{
			self->isOpen = true;
			return true;
		}

		auto lastError = GetLastError();

		if (lastError == ERROR_FILE_NOT_FOUND)
		{
			if (pipeName[pipeDigit] < L'9')
			{
				pipeName[pipeDigit]++;
				continue;
			}
		}
		else if (lastError == ERROR_PIPE_BUSY)
		{
			if (!WaitNamedPipeW(pipeName, 10000))
				return false;

			continue;
		}

		return false;
	}
}

bool BaseConnection::Close()
{
	auto self = reinterpret_cast<BaseConnectionWin *>(this);

	if (self->pipe == INVALID_HANDLE_VALUE)
		return false;

	CloseHandle(self->pipe);

	self->pipe = INVALID_HANDLE_VALUE;
	self->isOpen = false;

	return true;
}

bool BaseConnection::Write(const void *data, size_t length)
{
	auto self = reinterpret_cast<BaseConnectionWin *>(this);

	if (!self || self->pipe == INVALID_HANDLE_VALUE)
		return false;

	const char *bytes = (const char *)data;
	size_t sent = 0;

	while (sent < length)
	{
		DWORD part = 0;

		if (WriteFile(self->pipe, bytes + sent, (DWORD)(length - sent), &part, nullptr) != TRUE || part == 0)
		{
			Close();
			return false;
		}

		sent += part;
	}

	return true;
}

size_t BaseConnection::ReadSome(void *data, size_t length)
{
	auto self = reinterpret_cast<BaseConnectionWin *>(this);

	if (!self || self->pipe == INVALID_HANDLE_VALUE || length == 0)
		return 0;

	DWORD available = 0;

	if (!PeekNamedPipe(self->pipe, nullptr, 0, nullptr, &available, nullptr))
	{
		Close();
		return 0;
	}

	if (available == 0)
		return 0;

	DWORD wanted = available < length ? available : (DWORD)length;
	DWORD got = 0;

	if (ReadFile(self->pipe, data, wanted, &got, nullptr) != TRUE)
	{
		Close();
		return 0;
	}

	return got;
}

bool BaseConnection::Available()
{
	wchar_t pipeName[]{L"\\\\?\\pipe\\discord-ipc-0"};
	const size_t pipeDigit = sizeof(pipeName) / sizeof(wchar_t) - 2;

	for (wchar_t digit = L'0'; digit <= L'9'; digit++)
	{
		pipeName[pipeDigit] = digit;

		if (WaitNamedPipeW(pipeName, 1) || GetLastError() == ERROR_SEM_TIMEOUT)
			return true;
	}

	return false;
}
