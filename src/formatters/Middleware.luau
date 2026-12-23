local LogRecord = require("@root/core/LogRecord")
local types = require("@root/platform/types")

export type FormatContext = {
	record: LogRecord.LogRecord,
	platform: types.Platform,
	color: boolean,
	style: (styler: types.Styler) -> types.Styler,
}

export type Middleware = (line: string, context: FormatContext) -> string

return {}
