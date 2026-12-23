local expect = require("@std/test/assert")
local test = require("@std/test")

local LogLevel = require("@root/core/LogLevel")
local createLogServiceWriter = require("@root/platform/createLogServiceWriter")

type EmitCall = {
	path: string,
	method: string,
	message: string,
	context: { [string]: unknown }?,
}

type FakeLogServiceOptions = {
	failOnGetLogger: ((fullPath: string) -> boolean)?,
	failOnEmit: ((fullPath: string, method: string) -> boolean)?,
}

local function createFakeLogService(options: FakeLogServiceOptions?)
	local emitted: { EmitCall } = {}
	local getLoggerCalls: { string } = {}

	local function validateSegment(segment: string)
		if segment == "" then
			error("logger name must be non-empty")
		end
		if segment:find(".", 1, true) then
			error("logger name must not contain '.'")
		end
		if segment:find("%c") then
			error("logger name must not contain control characters")
		end
	end

	local function makeLogger(fullPath: string): createLogServiceWriter.NativeLogger
		local function emit(method: string, message: string, context: { [string]: unknown }?)
			if options and options.failOnEmit and options.failOnEmit(fullPath, method) then
				error(`simulated emit failure on {fullPath}`)
			end
			table.insert(emitted, {
				path = fullPath,
				method = method,
				message = message,
				context = context,
			})
		end

		return {
			getLogger = function(segment: string)
				validateSegment(segment)
				local childPath = `{fullPath}.{segment}`
				table.insert(getLoggerCalls, childPath)
				if options and options.failOnGetLogger and options.failOnGetLogger(childPath) then
					error(`simulated logger limit on {childPath}`)
				end
				return makeLogger(childPath)
			end,
			output = function(message, context)
				emit("Output", message, context)
			end,
			info = function(message, context)
				emit("Info", message, context)
			end,
			warn = function(message, context)
				emit("Warn", message, context)
			end,
			err = function(message, context)
				emit("Error", message, context)
			end,
		}
	end

	local function getRootLogger(segment: string): createLogServiceWriter.NativeLogger
		validateSegment(segment)
		table.insert(getLoggerCalls, segment)
		if options and options.failOnGetLogger and options.failOnGetLogger(segment) then
			error(`simulated logger limit on {segment}`)
		end
		return makeLogger(segment)
	end

	return {
		getRootLogger = getRootLogger,
		emitted = emitted,
		getLoggerCalls = getLoggerCalls,
	}
end

test.suite("createLogServiceWriter", function(suite)
	suite:case("maps every log level to its native Logger method", function()
		local fake = createFakeLogService()
		local writeStructured = createLogServiceWriter(fake.getRootLogger)

		expect.eq(writeStructured(LogLevel.Trace, "App", "trace msg", nil), true)
		expect.eq(writeStructured(LogLevel.Debug, "App", "debug msg", nil), true)
		expect.eq(writeStructured(LogLevel.Info, "App", "info msg", nil), true)
		expect.eq(writeStructured(LogLevel.Warn, "App", "warn msg", nil), true)
		expect.eq(writeStructured(LogLevel.Err, "App", "err msg", nil), true)

		expect.eq(#fake.emitted, 5)
		expect.eq(fake.emitted[1].method, "Output")
		expect.eq(fake.emitted[1].message, "trace msg")
		expect.eq(fake.emitted[2].method, "Output")
		expect.eq(fake.emitted[2].message, "debug msg")
		expect.eq(fake.emitted[3].method, "Info")
		expect.eq(fake.emitted[3].message, "info msg")
		expect.eq(fake.emitted[4].method, "Warn")
		expect.eq(fake.emitted[4].message, "warn msg")
		expect.eq(fake.emitted[5].method, "Error")
		expect.eq(fake.emitted[5].message, "err msg")
	end)

	suite:case("derives hierarchical child loggers from slash-separated names", function()
		local fake = createFakeLogService()
		local writeStructured = createLogServiceWriter(fake.getRootLogger)

		local isOk = writeStructured(LogLevel.Info, "Flipbook/Http/Client", "request sent", nil)

		expect.eq(isOk, true)
		expect.eq(fake.getLoggerCalls, {
			"Flipbook",
			"Flipbook.Http",
			"Flipbook.Http.Client",
		})
		expect.eq(#fake.emitted, 1)
		expect.eq(fake.emitted[1].path, "Flipbook.Http.Client")
	end)

	suite:case("caches loggers and reuses ancestor nodes across calls", function()
		local fake = createFakeLogService()
		local writeStructured = createLogServiceWriter(fake.getRootLogger)

		writeStructured(LogLevel.Info, "Flipbook/Http/Client", "first", nil)
		writeStructured(LogLevel.Info, "Flipbook/Http/Client", "second", nil)
		writeStructured(LogLevel.Info, "Flipbook/Http/Retry", "third", nil)

		expect.eq(fake.getLoggerCalls, {
			"Flipbook",
			"Flipbook.Http",
			"Flipbook.Http.Client",
			"Flipbook.Http.Retry",
		})
		expect.eq(#fake.emitted, 3)
		expect.eq(fake.emitted[3].path, "Flipbook.Http.Retry")
	end)

	suite:case("forwards non-empty fields as context and omits nil or empty tables", function()
		local fake = createFakeLogService()
		local writeStructured = createLogServiceWriter(fake.getRootLogger)

		local fields: { [string]: unknown } = {
			count = 3,
			source = "plugin",
		}
		writeStructured(LogLevel.Info, "App", "with fields", fields)
		writeStructured(LogLevel.Info, "App", "with nil", nil)
		writeStructured(LogLevel.Info, "App", "with empty", {})

		expect.eq(fake.emitted[1].context, fields)
		expect.eq(fake.emitted[2].context, nil)
		expect.eq(fake.emitted[3].context, nil)
	end)

	suite:case("escapes braces in messages only when context is passed", function()
		local fake = createFakeLogService()
		local writeStructured = createLogServiceWriter(fake.getRootLogger)

		writeStructured(LogLevel.Info, "App", 'body {"id":1}', { id = 1 })
		writeStructured(LogLevel.Info, "App", 'body {"id":1}', nil)
		writeStructured(LogLevel.Info, "App", 'body {"id":1}', {})

		expect.eq(fake.emitted[1].message, 'body {{"id":1}}')
		expect.eq(fake.emitted[2].message, 'body {"id":1}')
		expect.eq(fake.emitted[3].message, 'body {"id":1}')
	end)

	suite:case("sanitizes dots, control characters, and empty segments in logger names", function()
		local fake = createFakeLogService()
		local writeStructured = createLogServiceWriter(fake.getRootLogger)

		expect.eq(writeStructured(LogLevel.Info, "Flipbook/Sample.storybook", "a", nil), true)
		expect.eq(writeStructured(LogLevel.Info, "a\nb/\tc", "b", nil), true)
		expect.eq(writeStructured(LogLevel.Info, "/Flipbook//Logs/", "c", nil), true)
		expect.eq(writeStructured(LogLevel.Info, "", "d", nil), true)
		expect.eq(writeStructured(LogLevel.Info, "///", "e", nil), true)

		expect.eq(fake.emitted[1].path, "Flipbook.Sample_storybook")
		expect.eq(fake.emitted[2].path, "ab.c")
		expect.eq(fake.emitted[3].path, "Flipbook.Logs")
		expect.eq(fake.emitted[4].path, "Archivist")
		expect.eq(fake.emitted[5].path, "Archivist")
	end)

	suite:case("returns false without throwing when GetLogger errors", function()
		local fake = createFakeLogService({
			failOnGetLogger = function(fullPath)
				return fullPath == "Flipbook.Blocked"
			end,
		})
		local writeStructured = createLogServiceWriter(fake.getRootLogger)

		local isFailed = writeStructured(LogLevel.Err, "Flipbook/Blocked", "dropped", nil)
		local isAllowed = writeStructured(LogLevel.Info, "Flipbook/Allowed", "kept", nil)

		expect.eq(isFailed, false)
		expect.eq(isAllowed, true)
		expect.eq(#fake.emitted, 1)
		expect.eq(fake.emitted[1].path, "Flipbook.Allowed")
	end)

	suite:case("returns false without throwing when a logger method errors", function()
		local fake = createFakeLogService({
			failOnEmit = function(fullPath, method)
				return fullPath == "Broken" and method == "Info"
			end,
		})
		local writeStructured = createLogServiceWriter(fake.getRootLogger)

		local isFailed = writeStructured(LogLevel.Info, "Broken", "nope", nil)
		local isAllowed = writeStructured(LogLevel.Warn, "Broken", "still works", nil)

		expect.eq(isFailed, false)
		expect.eq(isAllowed, true)
		expect.eq(#fake.emitted, 1)
		expect.eq(fake.emitted[1].method, "Warn")
	end)
end)
