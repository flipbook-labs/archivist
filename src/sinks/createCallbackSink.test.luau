local expect = require("@std/test/assert")
local test = require("@std/test")

local LogLevel = require("@root/core/LogLevel")
local LogRecord = require("@root/core/LogRecord")
local createCallbackSink = require("@root/sinks/createCallbackSink")

test.suite("CallbackSink", function(suite)
	suite:case("invokes the callback once per record, even for batches", function()
		local received: { unknown } = {}
		local sink = createCallbackSink(function(record)
			table.insert(received, record.args[1])
		end)

		sink.write({
			{
				timestamp = 0,
				level = LogLevel.Info,
				name = "test",
				args = table.pack("one"),
			},
			{
				timestamp = 0,
				level = LogLevel.Info,
				name = "test",
				args = table.pack("two"),
			},
			{
				timestamp = 0,
				level = LogLevel.Info,
				name = "test",
				args = table.pack("three"),
			},
		})

		expect.eq(#received, 3)
		expect.eq(received[1], "one")
		expect.eq(received[3], "three")
	end)

	suite:case("hands over the raw record, not a formatted string", function()
		local captured: LogRecord.LogRecord? = nil
		local sink = createCallbackSink(function(record)
			captured = record
		end)

		sink.write({
			{
				timestamp = 0,
				level = LogLevel.Info,
				name = "test",
				args = table.pack("raw"),
			},
		})

		assert(captured ~= nil, "callback should have captured a record")
		expect.eq(captured.level, LogLevel.Info)
		expect.eq(captured.name, "test")
		expect.eq(captured.args.n, 1)
	end)
end)
