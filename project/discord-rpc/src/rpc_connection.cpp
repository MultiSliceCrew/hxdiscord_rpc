#include "rpc_connection.hpp"
#include "discord_rpc.hpp"
#include "serialization.hpp"

static RpcConnection Instance;

RpcConnection *RpcConnection::Create(const char *applicationId)
{
	Instance.connection = BaseConnection::Create();
	StringCopy(Instance.appId, applicationId);
	return &Instance;
}

void RpcConnection::Destroy(RpcConnection *&c)
{
	c->Close();
	BaseConnection::Destroy(c->connection);
	c = nullptr;
}

void RpcConnection::Open()
{
	if (state == State::Connected || (state == State::Disconnected && !connection->Open()))
		return;

	if (state == State::SentHandshake)
	{
		JsonDocument message;

		if (Read(message))
		{
			auto cmd = GetStrMember(&message, "cmd");
			auto evt = GetStrMember(&message, "evt");

			if (cmd && evt && !strcmp(cmd, "DISPATCH") && !strcmp(evt, "READY"))
			{
				state = State::Connected;
				lastErrorCode = (int)ErrorCode::PipeClosed;
				StringCopy(lastErrorMessage, "Pipe closed");

				if (onConnect)
					onConnect(message);
			}
		}
	}
	else
	{
		sendFrame.opcode = Opcode::Handshake;
		sendFrame.length =
		    (uint32_t)JsonWriteHandshakeObj(sendFrame.message, sizeof(sendFrame.message), DISCORD_RPC_VERSION, appId);

		if (connection->Write(&sendFrame, sizeof(MessageFrameHeader) + sendFrame.length))
			state = State::SentHandshake;
		else
			Close();
	}
}

void RpcConnection::Close()
{
	if (onDisconnect && (state == State::Connected || state == State::SentHandshake))
		onDisconnect(lastErrorCode, lastErrorMessage);

	connection->Close();

	state = State::Disconnected;
	readBytes = 0;
	skipBytes = 0;
}

bool RpcConnection::Write(const void *data, size_t length)
{
	if (length > sizeof(sendFrame.message))
		return true;

	sendFrame.opcode = Opcode::Frame;
	memcpy(sendFrame.message, data, length);
	sendFrame.length = (uint32_t)length;

	if (!connection->Write(&sendFrame, sizeof(MessageFrameHeader) + length))
	{
		Close();
		return false;
	}

	return true;
}

void RpcConnection::Fail(ErrorCode code, const char *message)
{
	lastErrorCode = (int)code;
	StringCopy(lastErrorMessage, message);
	Close();
}

bool RpcConnection::ReadFrame()
{
	for (;;)
	{
		while (skipBytes > 0)
		{
			size_t got = connection->ReadSome(readFrame.message, skipBytes < sizeof(readFrame.message) ? skipBytes : sizeof(readFrame.message));

			if (got == 0)
				return false;

			skipBytes -= got;
		}

		size_t wanted = sizeof(MessageFrameHeader);

		if (readBytes >= wanted)
		{
			if (readFrame.length >= sizeof(readFrame.message))
			{
				skipBytes = readFrame.length;
				readBytes = 0;
				continue;
			}

			wanted += readFrame.length;
		}

		if (readBytes >= sizeof(MessageFrameHeader) && readBytes == wanted)
		{
			readFrame.message[readFrame.length] = 0;
			readBytes = 0;
			return true;
		}

		size_t got = connection->ReadSome((char *)&readFrame + readBytes, wanted - readBytes);

		if (got == 0)
			return false;

		readBytes += got;
	}
}

bool RpcConnection::Read(JsonDocument &message)
{
	if (state != State::Connected && state != State::SentHandshake)
		return false;

	for (;;)
	{
		if (!ReadFrame())
		{
			if (!connection->isOpen)
				Fail(ErrorCode::PipeClosed, "Pipe closed");

			return false;
		}

		switch (readFrame.opcode)
		{
		case Opcode::Close:
			message.ParseInsitu(readFrame.message);

			if (message.HasParseError() || !message.IsObject())
				Fail(ErrorCode::PipeClosed, "Closed by Discord");
			else
				Fail((ErrorCode)GetIntMember(&message, "code"), GetStrMember(&message, "message", ""));

			return false;
		case Opcode::Frame:
			message.ParseInsitu(readFrame.message);

			if (message.HasParseError() || !message.IsObject())
				break;

			return true;
		case Opcode::Ping:
			readFrame.opcode = Opcode::Pong;

			if (!connection->Write(&readFrame, sizeof(MessageFrameHeader) + readFrame.length))
				Fail(ErrorCode::PipeClosed, "Pipe closed");

			break;
		case Opcode::Pong:
			break;
		case Opcode::Handshake:
		default:
			Fail(ErrorCode::ReadCorrupt, "Bad ipc frame");
			return false;
		}
	}
}
