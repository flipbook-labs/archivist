--[[
	Builds a `Platform.writeStructured` writer on top of a hierarchical logger
	factory matching Roblox's `LogService:GetLogger` and `Logger` APIs.

	Roblox reclaims a `Logger` once all references to it and its descendants are
	dropped, and calling methods on a reclaimed logger throws. This writer
	caches every root and child logger in a tree for its own lifetime, which
	keeps ancestor references alive and reuses shared parents across sibling
	paths. A flat map keyed by raw record name skips path splitting on repeat
	calls.
]]

local LogLevel = require("@root/core/LogLevel")
local types = require("@root/platform/types")

export type NativeLogger = {
	getLogger: (name: string) -> NativeLogger,
	output: (message: string, context: { [string]: unknown }?) -> (),
	info: (message: string, context: { [string]: unknown }?) -> (),
	warn: (message: string, context: { [string]: unknown }?) -> (),
	err: (message: string, context: { [string]: unknown }?) -> (),
}

export type StructuredWriter = (
	level: types.LogLevel,
	name: string,
	message: string,
	fields: { [string]: unknown }?
) -> boolean

type CacheNode = {
	logger: NativeLogger,
	children: { [string]: CacheNode },
}

-- Used when a record's name has no usable segments after stripping separators
-- and control characters, because `LogService:GetLogger` rejects empty names.
local FALLBACK_LOGGER_NAME = "Archivist"

local function splitPath(name: string): { string }
	local segments: { string } = {}
	for _, rawSegment in string.split(name, "/") do
		-- `LogService:GetLogger` rejects `.` and control characters in segment
		-- names. Replacing `.` keeps filenames like `Sample.storybook` as one
		-- segment instead of splitting them.
		local sanitized = rawSegment:gsub("%.", "_"):gsub("%c", "")
		if sanitized ~= "" then
			table.insert(segments, sanitized)
		end
	end

	if #segments == 0 then
		table.insert(segments, FALLBACK_LOGGER_NAME)
	end

	return segments
end

local function createLogServiceWriter(getRootLogger: (name: string) -> NativeLogger): StructuredWriter
	local roots: { [string]: CacheNode } = {}
	local byRecordName: { [string]: NativeLogger } = {}

	local function resolveLogger(name: string): NativeLogger?
		local cached = byRecordName[name]
		if cached then
			return cached
		end

		local segments = splitPath(name)
		local rootSegment = segments[1]
		local node = roots[rootSegment]
		if not node then
			local isOk, rootLogger = pcall(getRootLogger, rootSegment)
			if not isOk then
				return nil
			end
			node = {
				logger = rootLogger,
				children = {},
			}
			roots[rootSegment] = node
		end

		for index = 2, #segments do
			local segment = segments[index]
			local childNode = node.children[segment]
			if not childNode then
				local isOk, childLogger = pcall(node.logger.getLogger, segment)
				if not isOk then
					return nil
				end
				childNode = {
					logger = childLogger,
					children = {},
				}
				node.children[segment] = childNode
			end
			node = childNode
		end

		byRecordName[name] = node.logger
		return node.logger
	end

	return function(level, name, message, fields)
		local logger = resolveLogger(name)
		if not logger then
			return false
		end

		local context: { [string]: unknown }? = nil
		local renderedMessage = message
		-- Skip empty tables so Roblox does not attach an empty context entry or
		-- run template expansion when there are no fields to show.
		if fields ~= nil and next(fields) ~= nil then
			context = fields
			-- Roblox expands `{key}` placeholders in the message whenever a
			-- context table is passed. Archivist renders messages before this
			-- call, and inspected tables can contain `{` and `}`, so doubling
			-- braces escapes them as literal characters.
			renderedMessage = message:gsub("[{}]", "%0%0")
		end

		-- Roblox `Logger` has four severity methods: `Error`, `Warn`, `Info`,
		-- and `Output`. Both `Trace` and `Debug` map to `Output`.
		local emit = if level == LogLevel.Err
			then logger.err
			elseif level == LogLevel.Warn then logger.warn
			elseif level == LogLevel.Info then logger.info
			else logger.output

		local isOk = pcall(emit, renderedMessage, context)
		return isOk
	end
end

return createLogServiceWriter
