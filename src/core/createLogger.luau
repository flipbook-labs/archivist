--[[
	The logger: builds a `LogRecord` per call, filters it by level, and hands it
	to the dispatcher.

	Dot-style, varargs API, consistent with FlipbookBatteries' createLogger:

		logger.info("loaded", count, "stories")

	Loggers are plain tables of closures (no metatables), so methods can be
	destructured freely: `local info = logger.info`.
]]

local LogLevel = require("@root/core/LogLevel")
local LogMode = require("@root/core/LogMode")
local LogRecord = require("@root/core/LogRecord")
local Sink = require("@root/core/Sink")
local createDispatcher = require("@root/core/createDispatcher")
local types = require("@root/platform/types")

type LogLevelT = types.LogLevel
type LogModeT = LogMode.LogMode
type SinkT = Sink.Sink

export type Logger = {
	trace: (...unknown) -> (),
	debug: (...unknown) -> (),
	info: (...unknown) -> (),
	warn: (...unknown) -> (),
	err: (...unknown) -> (),

	getLevel: () -> LogLevelT,
	setLevel: (level: LogLevelT) -> (),
	getMode: () -> LogModeT,
	setMode: (mode: LogModeT) -> (),
	addSink: (sink: SinkT) -> (),
	removeSink: (sink: SinkT) -> (),

	-- Derives a logger that shares this logger's sinks, level, and mode at
	-- creation time. `name` is appended as "parent/name"; `fields` are merged
	-- over the parent's fields and attached to every record.
	child: (name: string?, fields: { [string]: unknown }?) -> Logger,

	-- Drains prod-mode batched records to the sinks, then flushes each sink's
	-- own buffer (a TransportSink holding fewer than batchSize records). Call
	-- before shutdown so partial buffers are not dropped.
	flush: () -> (),
}

export type LoggerConfig = {
	level: LogLevelT,
	mode: LogModeT,
	sinks: { SinkT },
	fields: { [string]: unknown }?,
}

local function createLogger(
	platform: types.Platform,
	dispatcher: createDispatcher.Dispatcher,
	name: string,
	config: LoggerConfig
): Logger
	local currentLevel = config.level
	local currentMode = config.mode
	-- Copied so `addSink`/`removeSink` never mutate a caller's (or parent's) table.
	local sinks = table.clone(config.sinks)

	local function emit(recordLevel: LogLevelT, ...: unknown)
		if not LogLevel.shouldLog(currentLevel, recordLevel) then
			return
		end

		local record: LogRecord.LogRecord = {
			timestamp = platform.now(),
			level = recordLevel,
			name = name,
			args = table.pack(...),
			fields = config.fields,
		}

		dispatcher.dispatch(sinks, record, currentMode)
	end

	local logger: Logger = {
		trace = function(...)
			emit(LogLevel.Trace, ...)
		end,
		debug = function(...)
			emit(LogLevel.Debug, ...)
		end,
		info = function(...)
			emit(LogLevel.Info, ...)
		end,
		warn = function(...)
			emit(LogLevel.Warn, ...)
		end,
		err = function(...)
			emit(LogLevel.Err, ...)
		end,

		getLevel = function()
			return currentLevel
		end,
		setLevel = function(newLevel)
			currentLevel = newLevel
		end,
		getMode = function()
			return currentMode
		end,
		setMode = function(newMode)
			currentMode = newMode
		end,
		addSink = function(sink)
			table.insert(sinks, sink)
		end,
		removeSink = function(sink)
			local index = table.find(sinks, sink)
			if index then
				table.remove(sinks, index)
			end
		end,

		child = function(childName, childFields)
			local mergedFields = config.fields
			if childFields then
				mergedFields = if config.fields then table.clone(config.fields) else {}
				for key, value in childFields do
					mergedFields[key] = value
				end
			end

			return createLogger(platform, dispatcher, if childName then `{name}/{childName}` else name, {
				level = currentLevel,
				mode = currentMode,
				sinks = sinks,
				fields = mergedFields,
			})
		end,

		flush = function()
			dispatcher.flush()
			for _, sink in sinks do
				if sink.flush then
					sink.flush()
				end
			end
		end,
	}

	return logger
end

return createLogger
