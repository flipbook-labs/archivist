--[[
	Log levels and their severity ordering.

	Ordering (ascending severity): trace < debug < info < warn < err.
	A record is emitted when its severity is >= the logger's minimum level.
]]

export type LogLevel = "Trace" | "Debug" | "Info" | "Warn" | "Err"

local LEVELS = table.freeze({
	Trace = "Trace" :: "Trace",
	Debug = "Debug" :: "Debug",
	Info = "Info" :: "Info",
	Warn = "Warn" :: "Warn",
	Err = "Err" :: "Err",
})

local LogLevel = {
	Trace = LEVELS.Trace,
	Debug = LEVELS.Debug,
	Info = LEVELS.Info,
	Warn = LEVELS.Warn,
	Err = LEVELS.Err,
}

local ORDER: { [LogLevel]: number } = {
	[LogLevel.Trace] = 1,
	[LogLevel.Debug] = 2,
	[LogLevel.Info] = 3,
	[LogLevel.Warn] = 4,
	[LogLevel.Err] = 5,
}

LogLevel.ORDER = ORDER

-- Returns true when `level` should be emitted under the given `minimum`.
function LogLevel.shouldLog(minimum: LogLevel, level: LogLevel): boolean
	return ORDER[level] >= ORDER[minimum]
end

-- Coerces an arbitrary string (e.g. from LOG_LEVEL) to a LogLevel, or nil. The
-- match is case-insensitive so `LOG_LEVEL=info` resolves to `Info`.
function LogLevel.coerce(raw: string?): LogLevel?
	if not raw then
		return nil
	end
	local lowered = raw:lower()
	for level in ORDER do
		if level:lower() == lowered then
			return level
		end
	end
	-- Accept a couple of common aliases.
	if lowered == "error" then
		return LogLevel.Err
	elseif lowered == "warning" then
		return LogLevel.Warn
	end
	return nil
end

return LogLevel
