local expect = require("@std/test/assert")
local test = require("@std/test")

local LogLevel = require("@root/core/LogLevel")
local LogMode = require("@root/core/LogMode")
local LogRecord = require("@root/core/LogRecord")
local createConsoleSink = require("@root/sinks/createConsoleSink")
local createDispatcher = require("@root/core/createDispatcher")
local createFakePlatform = require("@root/testing/createFakePlatform")
local createLogger = require("@root/core/createLogger")
local createPrettyFormatter = require("@root/formatters/createPrettyFormatter")
local nameMiddleware = require("@root/formatters/nameMiddleware")

local function makeRecord(overrides: {
	level: LogLevel.LogLevel?,
	name: string?,
	args: LogRecord.PackedArgs?,
	fields: { [string]: unknown }?,
}): LogRecord.LogRecord
	return {
		timestamp = 1750000000,
		level = overrides.level or LogLevel.Info,
		name = overrides.name or "App",
		args = overrides.args or table.pack("hello"),
		fields = overrides.fields,
	}
end

test.suite("ConsoleSink without structured output", function(suite)
	suite:case("batches contiguous records per stream into write and warn calls", function()
		local fake = createFakePlatform()
		local sink = createConsoleSink(fake.platform)

		sink.write({
			makeRecord({ level = LogLevel.Trace, args = table.pack("t") }),
			makeRecord({ level = LogLevel.Debug, args = table.pack("d") }),
			makeRecord({ level = LogLevel.Info, args = table.pack("i") }),
			makeRecord({ level = LogLevel.Warn, args = table.pack("w") }),
			makeRecord({ level = LogLevel.Err, args = table.pack("e") }),
			makeRecord({ level = LogLevel.Info, args = table.pack("after") }),
		})

		expect.eq(fake.written, {
			"[trace] t\n[debug] d\n[info] i",
			"[info] after",
		})
		expect.eq(fake.warned, {
			"[warn] w\n[err] e",
		})
	end)
end)

test.suite("ConsoleSink with structured output", function(suite)
	suite:case("emits each record individually through writeStructured even in a batch", function()
		local fake = createFakePlatform({ isStructured = true })
		local sink = createConsoleSink(fake.platform)

		local fields: { [string]: unknown } = { story = "Button" }
		sink.write({
			makeRecord({
				level = LogLevel.Info,
				name = "Flipbook/Stories",
				args = table.pack("loaded", 3, "stories"),
				fields = fields,
			}),
			makeRecord({
				level = LogLevel.Err,
				name = "Flipbook/Loader",
				args = table.pack("compile failed"),
			}),
		})

		expect.eq(#fake.structured, 2)
		expect.eq(fake.structured[1].level, LogLevel.Info)
		expect.eq(fake.structured[1].name, "Flipbook/Stories")
		expect.eq(fake.structured[1].message, "loaded 3 stories")
		expect.eq(fake.structured[1].fields, fields)
		expect.eq(fake.structured[2].level, LogLevel.Err)
		expect.eq(fake.structured[2].name, "Flipbook/Loader")
		expect.eq(fake.structured[2].message, "compile failed")
		expect.eq(fake.structured[2].fields, nil)
		expect.eq(#fake.written, 0)
		expect.eq(#fake.warned, 0)
	end)

	suite:case("formats default structured messages with args only and tags trace and debug", function()
		local fake = createFakePlatform({ isStructured = true })
		local sink = createConsoleSink(fake.platform)

		sink.write({
			makeRecord({ level = LogLevel.Trace, args = table.pack("enter") }),
			makeRecord({ level = LogLevel.Debug, args = table.pack("cache miss", "key") }),
			makeRecord({ level = LogLevel.Debug, args = { n = 0 } }),
			makeRecord({ level = LogLevel.Info, args = table.pack("ready", nil) }),
			makeRecord({ level = LogLevel.Info, args = { n = 0 } }),
			makeRecord({ level = LogLevel.Warn, args = table.pack("low memory") }),
			makeRecord({ level = LogLevel.Err, args = table.pack("failed"), fields = { code = 500 } }),
		})

		expect.eq(#fake.structured, 7)
		expect.eq(fake.structured[1].message, "[trace] enter")
		expect.eq(fake.structured[2].message, "[debug] cache miss key")
		expect.eq(fake.structured[3].message, "[debug]")
		expect.eq(fake.structured[4].message, "ready nil")
		expect.eq(fake.structured[5].message, "")
		expect.eq(fake.structured[6].message, "low memory")
		expect.eq(fake.structured[7].message, "failed")
		expect.eq(fake.structured[7].fields, { code = 500 })
	end)

	suite:case("honors an explicit formatter while still forwarding fields", function()
		local fake = createFakePlatform({ isStructured = true })
		local formatter = createPrettyFormatter(fake.platform, {
			middleware = { nameMiddleware },
		})
		local sink = createConsoleSink(fake.platform, { formatter = formatter })

		local fields: { [string]: unknown } = { requestId = "abc" }
		sink.write({
			makeRecord({
				level = LogLevel.Warn,
				name = "Flipbook/Http",
				args = table.pack("retrying"),
				fields = fields,
			}),
		})

		expect.eq(#fake.structured, 1)
		expect.eq(fake.structured[1].level, LogLevel.Warn)
		expect.eq(fake.structured[1].name, "Flipbook/Http")
		expect.strContains(fake.structured[1].message, "[Flipbook/Http] [warn] retrying")
		expect.eq(fake.structured[1].fields, fields)
	end)

	suite:case("falls back to write and warn when writeStructured returns false", function()
		local fake = createFakePlatform({ isStructured = true })
		fake.setStructuredHandler(function(_level, name)
			return name ~= "Overflow"
		end)
		local sink = createConsoleSink(fake.platform)

		sink.write({
			makeRecord({ level = LogLevel.Info, name = "Overflow", args = table.pack("info fallback") }),
			makeRecord({ level = LogLevel.Err, name = "Overflow", args = table.pack("err fallback") }),
			makeRecord({ level = LogLevel.Info, name = "Normal", args = table.pack("structured ok") }),
		})

		expect.eq(fake.written, { "[info] info fallback" })
		expect.eq(fake.warned, { "[err] err fallback" })
		expect.eq(#fake.structured, 1)
		expect.eq(fake.structured[1].name, "Normal")
		expect.eq(fake.structured[1].message, "structured ok")
	end)

	suite:case("defers structured emission in prod mode and flushes each record natively", function()
		local fake = createFakePlatform({ isStructured = true })
		local dispatcher = createDispatcher(fake.platform)
		local sink = createConsoleSink(fake.platform)
		local logger = createLogger(fake.platform, dispatcher, "Flipbook", {
			level = LogLevel.Info,
			mode = LogMode.Prod,
			sinks = { sink },
		})

		logger.info("booting")
		logger.child("Http", { status = 503 }).err("request failed")

		expect.eq(#fake.structured, 0)
		expect.eq(fake.runDeferred(), 1)
		expect.eq(#fake.structured, 2)
		expect.eq(fake.structured[1].level, LogLevel.Info)
		expect.eq(fake.structured[1].name, "Flipbook")
		expect.eq(fake.structured[1].message, "booting")
		expect.eq(fake.structured[1].fields, nil)
		expect.eq(fake.structured[2].level, LogLevel.Err)
		expect.eq(fake.structured[2].name, "Flipbook/Http")
		expect.eq(fake.structured[2].message, "request failed")
		expect.eq(fake.structured[2].fields, { status = 503 })
	end)
end)
