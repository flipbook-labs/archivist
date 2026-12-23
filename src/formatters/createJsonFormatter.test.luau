local expect = require("@std/test/assert")
local json = require("@std/json")
local test = require("@std/test")

local LogLevel = require("@root/core/LogLevel")
local createFakePlatform = require("@root/testing/createFakePlatform")
local createJsonFormatter = require("@root/formatters/createJsonFormatter")

type DecodedRecord = {
	timestamp: number?,
	level: string?,
	name: string?,
	message: string?,
	args: { unknown }?,
	fields: { [string]: unknown }?,
	encodeError: boolean?,
}

test.suite("JsonFormatter", function(suite)
	suite:case("emits one parseable JSON object with the record's core fields", function()
		local fake = createFakePlatform()
		local formatter = createJsonFormatter(fake.platform)

		local decoded = json.deserialize(formatter.format({
			timestamp = 1750000000,
			level = LogLevel.Info,
			name = "test",
			args = table.pack("hello"),
		})) :: DecodedRecord

		expect.eq(decoded.timestamp, 1750000000)
		expect.eq(decoded.level, LogLevel.Info)
		expect.eq(decoded.name, "test")
		expect.eq(decoded.message, "hello")
	end)

	suite:case("joins varargs into the message", function()
		local fake = createFakePlatform()
		local formatter = createJsonFormatter(fake.platform)

		local decoded = json.deserialize(formatter.format({
			timestamp = 1750000000,
			level = LogLevel.Info,
			name = "test",
			args = table.pack("loaded", 3, "stories"),
		})) :: DecodedRecord

		expect.eq(decoded.message, "loaded 3 stories")
	end)

	suite:case("carries structured args when any argument is not a string", function()
		local fake = createFakePlatform()
		local formatter = createJsonFormatter(fake.platform)

		local decoded = json.deserialize(formatter.format({
			timestamp = 1750000000,
			level = LogLevel.Info,
			name = "test",
			args = table.pack("status:", { code = 500 }),
		})) :: DecodedRecord

		assert(decoded.args, "expected structured args")
		expect.eq(decoded.args[1], "status:")
		local secondArg = decoded.args[2] :: { code: number }
		expect.eq(secondArg.code, 500)
	end)

	suite:case("omits args when every argument is a plain string", function()
		local fake = createFakePlatform()
		local formatter = createJsonFormatter(fake.platform)

		local decoded = json.deserialize(formatter.format({
			timestamp = 1750000000,
			level = LogLevel.Info,
			name = "test",
			args = table.pack("all", "strings"),
		})) :: DecodedRecord

		expect.eq(decoded.args, nil)
	end)

	suite:case("omits args when structuredArgs is off", function()
		local fake = createFakePlatform()
		local formatter = createJsonFormatter(fake.platform, { structuredArgs = false })

		local decoded = json.deserialize(formatter.format({
			timestamp = 1750000000,
			level = LogLevel.Info,
			name = "test",
			args = table.pack("n:", 42),
		})) :: DecodedRecord

		expect.eq(decoded.args, nil)
		expect.eq(decoded.message, "n: 42")
	end)

	suite:case("carries fields", function()
		local fake = createFakePlatform()
		local formatter = createJsonFormatter(fake.platform)

		local decoded = json.deserialize(formatter.format({
			timestamp = 1750000000,
			level = LogLevel.Info,
			name = "test",
			args = table.pack("hello"),
			fields = { requestId = "abc" },
		})) :: DecodedRecord

		assert(decoded.fields, "expected fields")
		expect.eq(decoded.fields.requestId, "abc")
	end)

	suite:case("falls back to a stringified payload when encoding fails", function()
		local fake = createFakePlatform()
		local formatter = createJsonFormatter(fake.platform)

		-- Functions aren't JSON-encodable, so the first encode attempt throws.
		local decoded = json.deserialize(formatter.format({
			timestamp = 1750000000,
			level = LogLevel.Info,
			name = "test",
			args = table.pack("callback:", print),
		})) :: DecodedRecord

		expect.eq(decoded.encodeError, true)
		expect.eq(decoded.level, LogLevel.Info)
		assert(decoded.message, "expected message")
		expect.strContains(decoded.message, "callback:")
	end)
end)
