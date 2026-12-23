--[[
	Writes records to the runtime's console: stdout on Lute, or the Output
	window and Developer Console on Roblox.

	When the platform provides `writeStructured`, each record is emitted
	individually with its logger path, native severity, and structured `fields`.
	Without a custom formatter, the message contains only the inspected
	arguments, plus a `[trace]` or `[debug]` prefix because both levels map to
	Roblox's `Logger:Output` (`Enum.MessageType.MessageOutput`). Records refused
	by `writeStructured` fall back to `platform.write` or `platform.warn`.

	On platforms without `writeStructured`, `trace`/`debug`/`info` go through
	`platform.write` and `warn`/`err` go through `platform.warn`. Because each
	`print` or `warn` call is expensive, batched records are joined into one
	platform call per contiguous run on the same stream.
]]

local Formatter = require("@root/core/Formatter")
local LogLevel = require("@root/core/LogLevel")
local LogRecord = require("@root/core/LogRecord")
local Sink = require("@root/core/Sink")
local createPrettyFormatter = require("@root/formatters/createPrettyFormatter")
local types = require("@root/platform/types")

export type ConsoleSinkOptions = {
	-- Overrides default message rendering. Without `writeStructured`, this
	-- defaults to a PrettyFormatter. With `writeStructured`, omitting it
	-- renders arguments only (with `[trace]` or `[debug]` prefixes) so native
	-- severity, logger path, and fields are not duplicated.
	formatter: Formatter.Formatter?,
}

local function isWarnStream(record: LogRecord.LogRecord): boolean
	return record.level == LogLevel.Warn or record.level == LogLevel.Err
end

local function formatStructuredMessage(platform: types.Platform, record: LogRecord.LogRecord): string
	local parts: { string } = {}
	if record.level == LogLevel.Trace or record.level == LogLevel.Debug then
		table.insert(parts, `[{record.level:lower()}]`)
	end
	for index = 1, record.args.n do
		table.insert(parts, platform.inspect(record.args[index]))
	end
	return table.concat(parts, " ")
end

local function createConsoleSink(platform: types.Platform, options: ConsoleSinkOptions?): Sink.Sink
	local customFormatter = if options then options.formatter else nil
	local fallbackFormatter = if customFormatter then customFormatter else createPrettyFormatter(platform)

	local function write(records: { LogRecord.LogRecord })
		local writeStructured = platform.writeStructured
		if writeStructured then
			local explicitFormatter = customFormatter
			for _, record in records do
				local message = if explicitFormatter
					then explicitFormatter.format(record)
					else formatStructuredMessage(platform, record)

				local isWritten = writeStructured(record.level, record.name, message, record.fields)
				if not isWritten then
					local line = fallbackFormatter.format(record)
					if isWarnStream(record) then
						platform.warn(line)
					else
						platform.write(line)
					end
				end
			end
			return
		end

		local runLines: { string } = {}
		local runIsWarn: boolean? = nil

		local function flushRun()
			if #runLines == 0 then
				return
			end
			local text = table.concat(runLines, "\n")
			if runIsWarn then
				platform.warn(text)
			else
				platform.write(text)
			end
			table.clear(runLines)
		end

		for _, record in records do
			local wantsWarn = isWarnStream(record)
			if runIsWarn ~= nil and wantsWarn ~= runIsWarn then
				flushRun()
			end
			runIsWarn = wantsWarn
			table.insert(runLines, fallbackFormatter.format(record))
		end

		flushRun()
	end

	return {
		write = write,
	}
end

return createConsoleSink
