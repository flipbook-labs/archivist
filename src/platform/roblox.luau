--[[
	Roblox implementation of the `Platform` seam.

	Uses Roblox services and globals (`LogService`, `HttpService`, `print`,
	`warn`, `task`, `os.time`). The Roblox build swaps this in for
	`platform/init.luau`; see `.lute/build.luau`.
]]

local HttpService = game:GetService("HttpService")
local LogService = game:GetService("LogService")

local createLogServiceWriter = require("@root/platform/createLogServiceWriter")
local types = require("@root/platform/types")

-- `holdForFlush` is called once per batch window but `game:BindToClose` has no
-- unbind, so bind each distinct flush function only once for the session.
local boundFlushes: { [() -> ()]: boolean } = {}

-- The Roblox Output window strips ANSI codes, so styles are identity.
local function identity(text: string): string
	return text
end

local function jsonEncode(value: any): string
	return HttpService:JSONEncode(value)
end

local function wrapLogger(logger: Logger): createLogServiceWriter.NativeLogger
	return {
		getLogger = function(name: string)
			return wrapLogger(logger:GetLogger(name))
		end,
		output = function(message: string, context: { [string]: unknown }?)
			logger:Output(message, context)
		end,
		info = function(message: string, context: { [string]: unknown }?)
			logger:Info(message, context)
		end,
		warn = function(message: string, context: { [string]: unknown }?)
			logger:Warn(message, context)
		end,
		err = function(message: string, context: { [string]: unknown }?)
			logger:Error(message, context)
		end,
	}
end

-- Indexing an absent method on a Roblox Instance throws, so probe with `pcall`.
-- Older Roblox builds without `LogService:GetLogger` leave `writeStructured` nil.
local hasGetLogger, getLoggerMethod = pcall(function()
	return LogService.GetLogger
end)

local writeStructured: createLogServiceWriter.StructuredWriter? = if hasGetLogger
		and type(getLoggerMethod) == "function"
	then createLogServiceWriter(function(name: string)
		return wrapLogger(LogService:GetLogger(name))
	end)
	else nil

local platform: types.Platform = {
	write = function(line)
		print(line)
	end,
	warn = function(line)
		warn(line)
	end,
	now = function()
		return os.time()
	end,
	getEnv = function(_key)
		return nil
	end,
	color = false,
	styles = {
		levels = {
			Trace = identity,
			Debug = identity,
			Info = identity,
			Warn = identity,
			Err = identity,
		},
		dim = identity,
	},
	inspect = function(value)
		if type(value) == "table" then
			local success, encoded = pcall(jsonEncode, value)
			if success then
				return encoded
			end
		end
		return tostring(value)
	end,
	jsonEncode = jsonEncode,
	defer = function(callback)
		task.defer(callback)
	end,
	holdForFlush = function(flush)
		-- Roblox has no process to hold open and nothing to unregister, so this
		-- is best-effort: bind `flush` to DataModel close where available
		-- (`game:BindToClose` is server-only; plugins and clients skip it).
		-- Batches on Roblox flush every defer cycle regardless, so little is
		-- ever pending at shutdown.
		if not boundFlushes[flush] and typeof(game) == "Instance" then
			boundFlushes[flush] = true
			pcall(function()
				game:BindToClose(flush)
			end)
		end

		return function() end
	end,
	writeStructured = writeStructured,
}

return platform
